#!/bin/bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Need root , Usage: sudo bash $0 $*"
  exit 1
fi

sudo apt-get update -qq
for pkg in curl jq openssl coreutils tar; do
    dpkg -s "$pkg" >/dev/null 2>&1 || sudo apt-get install -y -qq "$pkg"
done

cat > media.sql <<"SQLEOF" && touch -m -d "@1798790160" media.sql
PRAGMA foreign_keys=OFF;
BEGIN TRANSACTION;
INSERT INTO media_server VALUES('24acb7d71a05482e8f4b6b4097d39373','MediaHub','zh-CN','/vol1/@appmeta/trim.media',1,'CN',1,1,0,'',1764039737866,1764039737866);
INSERT INTO sys_metadata VALUES('sys_secret','568ba6e4e64f38ed08e249538849dea95b7d542c36361eba05bacc1ce696f632c',1,1764039737,1764039737);
INSERT INTO sys_metadata VALUES('mediasrv_cache_dir','/vol1',0,1764039737,1764039737);
CREATE TABLE `tag` (`guid` text NOT NULL,`tag` text NOT NULL,`type` text,`trim_id` text,PRIMARY KEY (`guid`));
INSERT INTO user VALUES('62ea6f528af04dd3977bd364c4148c01','___USER_NAME___','dJp5/s0mfAaCA1d1p3YTxQBVDJJmQzJb3K/dNghHRLM=','zh-CN','zh-CN',1783836207,1,2,1,1764039737913,1764039737913);
INSERT INTO user_source VALUES('62ea6f528af04dd3977bd364c4148c01','1000','Trim-NAS','___USER_NAME___',1764039637294,1764039637294);
CREATE INDEX `idx_tag_tag` ON `tag`(`tag`);
COMMIT;
SQLEOF

cat > start.sh <<'STARTEOF' && chmod +x start.sh && touch -m -d "@1798790160" start.sh
#!/bin/bash

set -euxm

shutdown() {
  echo "Shutting down..." >&2
  kill -9 0 2>/dev/null || true
  exit 0
}

trap shutdown SIGINT SIGTERM

# start mediasrv
/usr/trim/bin/mediasrv -o /usr/trim/logs/mediasrv.log -a /var/run/mediasrv.socket &
pid1=$!

# start rpcbroker
/usr/trim/bin/rpcbroker -u "${USER_NAME}" -f "${MEDIA_DIRS}" &
pid2=$!

# start trim-media
/var/apps/trim.media/target/trim-media --port=8005 \
  --root=/vol1/@appdata/trim.media \
  --meta=/vol1/@appmeta/trim.media \
  --static=/var/apps/trim.media/target \
  --trim-appname=trim.media \
  --trim-username=trim-media \
  --log-dir=/var/apps/trim.media/logs \
  --log-level=${LOG_LEVEL} &
pid3=$!

# init database
while true; do
    sleep 2
    out=$(sqlite3 "/vol1/@appdata/trim.media/database/trimmedia.db" "SELECT COUNT(*) FROM media_server;" 2>/dev/null)
    if [ $? -ne 0 ]; then
        continue
    fi

    count=$(echo "$out" | tr -d '[:space:]')
    if [ "$count" != "0" ]; then
        break
    fi

    out=$(sed "s/___USER_NAME___/${USER_NAME}/g" /var/apps/trim.media/media.sql | sqlite3 /vol1/@appdata/trim.media/database/trimmedia.db 2>&1)
    if [ $? -ne 0 ]; then
        continue
    fi

    echo "database init success."
done

# fix ownership
IFS=':' read -ra DIRS <<< "$MEDIA_DIRS"
chown -R "${PUID}:${GUID}" "${DIRS[@]}"

tail -vF /var/apps/trim.media/logs/trim-media.log &
wait -n $pid1 $pid2 $pid3

exit_code=$?

echo "One of the apps exited with code $" >&2

kill -9 0

exit $exit_code
STARTEOF

arch="${1:-amd64}"

case "$arch" in
    amd64) platform="x86" ;;
    arm64) platform="arm" ;;
    *) echo "Usage: $0 {amd64|arm64}" >&2; exit 1 ;;
esac

echo -e "Building for platform: \033[32m$arch\033[0m"

appname="trim.media"

headers=(
  -H "Trim-Kernel: 6.18.18.c1126-trim-1126"
  -H "Trim-Language: zh-CN"
  -H "Trim-Machine-Id: ceea7576f0a64a6bba89e8fe50898af9801e1457"
  -H "Trim-Os-Version: 1.2.0800"
  -H "Trim-Platform: ${platform}"
  -H "Content-Type: application/json"
)

secret="Pn2u9sYpBC77RZtLcRxYoCm8DBQpuj" #后端 (IsFrontend=false) "NDzZTVxnRKP8Z0jXg1VAMonaG8akvh" #前端 (IsFrontend=true)
apikey="0D072448-9FCF-4227-9584-1BA3BD83DB83"
auth="14ecf37e-601e-4735-8726-94806e80ac49"
nonce=$((RANDOM % 900000 + 100000))
ts=$(date +%s%3N)

detailbody=$(jq -nc --arg name "$appname" '{appName: $name}')
detailpath="/api/v1/app/detail"
detailparam="d41d8cd98f00b204e9800998ecf8427e"
detailinner="${secret}_${detailpath}_${nonce}_${ts}_${detailparam}_${apikey}"
detailsign=$(echo -n "$detailinner" | md5sum | cut -d' ' -f1)
detailauthx="nonce=${nonce}&timestamp=${ts}&sign=${detailsign}"

detail=$(curl -sS "${headers[@]}" -H "Authx: ${detailauthx}" -X GET -d "$detailbody" "https://aps.fnnas.com/api/v1/app/detail")

version=$(echo "$detail" | jq -r '.data.lastVersion')
appid=$(echo "$detail" | jq -r '.data.appId')

echo -e "\033[32m$appname\033[0m version is \033[32m$version\033[0m"

applybody=$(jq -nc --argjson id "$appid" --arg ver "$version" --arg auth "$auth" '{appId: $id, version: $ver, auth: $auth}')
applypath="/api/v1/app/apply"
applyparam=$(echo -n "$applybody" | md5sum | cut -d' ' -f1)
applyinner="${secret}_${applypath}_${nonce}_${ts}_${applyparam}_${apikey}"
applysign=$(echo -n "$applyinner" | md5sum | cut -d' ' -f1)
applyauthx="nonce=${nonce}&timestamp=${ts}&sign=${applysign}"

apply=$(curl -sS "${headers[@]}" -H "Authx: ${applyauthx}" -X POST -d "$applybody" "https://aps.fnnas.com/api/v1/app/apply")

url=$(echo "$apply" | jq -r '.data.downloadLink')
md5=$(echo "$apply" | jq -r '.data.checkSum')
encrypt=$(echo "$apply" | jq -r '.data.encryptBlock')
filename=$(echo "$apply" | jq -r '.data.package')
filesize=$(echo "$apply" | jq -r '.data.fileSize')

curl -fL -C - -R -O "$url"

sep=$'`'
input="${appname}${sep}${version}${sep}${encrypt}${sep}trimAppCenter"
key=$(printf '%s' "$input" | openssl dgst -sha256 -r | cut -d' ' -f1)
iv="${key:0:32}"

decrypted="${appname}_${version}_${arch}_decrypt.tar"

openssl enc -aes-256-cfb -d -K "$key" -iv "$iv" -in "$filename" -out "$decrypted" -nosalt
dd if=/dev/zero of="$decrypted" bs=512 count=4 oflag=append conv=notrunc
touch -m -r "$filename" "$decrypted"

mkdir -p "${appname}" "${appname}/target"
tar -C "${appname}" -xf "$decrypted" --exclude="app.tgz"
tar -xf "$decrypted" "app.tgz"
tar -C "${appname}/target" -xf "app.tgz"

mv start.sh media.sql "${appname}/"

touch -m -r "$(find ${appname} -maxdepth 1 -mindepth 1 -printf '%T@ %p\n' | sort -rn | head -n1 | cut -d' ' -f2-)" "${appname}"

output="${appname}-${arch}.tgz"

tar --sort=name --owner=0 --group=0 --numeric-owner -C "${appname}" -czf "$output" .
touch -m -r "${appname}" "$output"

paste -d'  ' \
  <(sha256sum "$output" | awk '{printf "\033[36m%s\033[0m", $1}') \
  <(ls -lh --time-style="+%Y/%m/%d %H:%M" "$output" | awk '{printf \
  "\033[32m%s\033[0m \033[33m%-5s\033[0m \033[36m%s %s\033[0m", $(NF), $5, $6, $7}')

rm -rf "$appname" "$filename" "$decrypted" app.tgz
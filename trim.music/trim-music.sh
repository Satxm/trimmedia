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

cat > music.sql <<"SQLEOF" && touch -m -d "@1798790160" music.sql
BEGIN TRANSACTION;
INSERT OR IGNORE INTO app_state VALUES(1,'initialized','true',NULL,'2026-12-22 16:57:35.000000000+08:00','2026-12-22 16:57:35.000000000+08:00');
INSERT OR IGNORE INTO app_state VALUES(2,'server_guid','24acb7d71a05482e8f4b6b4097d39373',NULL,'2026-12-22 16:57:35.000000000+08:00','2026-12-22 16:57:35.000000000+08:00');
INSERT OR IGNORE INTO app_state VALUES(3,'server_name','MediaHub',NULL,'2026-12-22 16:57:35.000000000+08:00','2026-12-22 16:57:35.000000000+08:00');
INSERT OR IGNORE INTO app_state VALUES(4,'server_lang','zh-CN',NULL,'2026-12-22 16:57:35.000000000+08:00','2026-12-22 16:57:35.000000000+08:00');
INSERT OR IGNORE INTO user VALUES(1,'2baf267bad3f44a492c8952bb952df20','___USER_NAME___','___USER_NAME___','$2a$12$nuHQwx0Vv0Ju0WPtDaVm5uMliEwKL1mVUzH2Y5GXv52.S3b9NDuFe','admin','oauth','active','2026-12-22 16:57:35.000000000+08:00','2026-12-22 16:57:35.000000000+08:00','all','2026-12-22 16:57:35.000000000+08:00');
INSERT OR IGNORE INTO user_oauth VALUES(1,1,0,'trim-nas','1000','___USER_NAME___','2026-12-22 16:57:35.000000000+08:00','2026-12-22 16:57:35.000000000+08:00');
INSERT OR IGNORE INTO user_token VALUES(1,1,'7a7e0cc86329443897ddb1d7e590bb06','f8c016a8e1d8454db00e77669c9cd7d2','2030-01-01 00:00:00',1,'2026-12-22 16:57:35.000000000+08:00','2026-12-22 16:57:35.000000000+08:00');
INSERT OR IGNORE INTO app_hook VALUES(1,'app_version','v5','2026-12-22 16:57:35.000000000+08:00','2026-12-22 16:57:35.000000000+08:00');
COMMIT;
SQLEOF

cat > httpproxy.go <<"GOEOF"
package main

import (
  "context"
  "errors"
  "flag"
  "log"
  "net"
  "net/http"
  "net/http/httputil"
  "os"
  "os/signal"
  "strings"
  "syscall"
  "time"
)

const socket   = "/var/run/trim_music.socket"

var port string

func init() {
  flag.StringVar(&port, "p", "8007", "listening addres")
  flag.Parse()
}

func main() {
  ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
  defer stop()

  proxy := &httputil.ReverseProxy{
    Transport: &http.Transport{
      DialContext: func(c context.Context, _, _ string) (net.Conn, error) {
        var d net.Dialer
        return d.DialContext(c, "unix", socket)
      },
    },
    Rewrite: func(r *httputil.ProxyRequest) {
      r.Out.URL.Scheme = "http"
      r.Out.URL.Host = "trim.music"
      ip, _, _ := net.SplitHostPort(r.In.RemoteAddr)
      if strings.TrimSpace(ip) == "" {
        ip = r.In.RemoteAddr
      }
      r.Out.Header.Set("X-Real-IP", ip)
      r.Out.Header.Set("X-Forwarded-For", ip)
    },
  }

  srv := &http.Server{
    Addr:              ":" + port,
    Handler:           proxy,
    ReadHeaderTimeout: 30 * time.Second,
  }

  go func() {
    <-ctx.Done()
    shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
    defer cancel()
    _ = srv.Shutdown(shutdownCtx)
  }()

  log.Printf("http proxy listening on :%s -> unix://%s\n", port, socket)
  if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
    log.Printf("http proxy serve error: %v", err)
  }
}
GOEOF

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

# export env
export INFRA_LOGGER_PATH=/var/apps/trim.music/logs
export TRIM_API_TOKEN=reserved

# start trim-music
/var/apps/trim.music/target/trim-music &
pid3=$!

# init database
while true; do
    sleep 2
    out=$(sqlite3 "/var/apps/trim.music/var/db/music.db" "SELECT COUNT(*) FROM app_state;" 2>/dev/null)
    if [ $? -ne 0 ]; then
        continue
    fi

    count=$(echo "$out" | tr -d '[:space:]')
    if [ "$count" != "0" ]; then
        break
    fi

    out=$(sed "s/___USER_NAME___/${USER_NAME}/g" /var/apps/trim.music/music.sql | sqlite3 /var/apps/trim.music/var/db/music.db 2>&1)
    if [ $? -ne 0 ]; then
        continue
    fi

    echo "database init success."
done

# start http server
/var/apps/trim.music/httpproxy &
pid4=$!

# fix ownership
IFS=':' read -ra DIRS <<< "$MEDIA_DIRS"
chown -R "${PUID}:${GUID}" "${DIRS[@]}"

tail -vF /var/apps/trim.music/logs/info.log &
wait -n $pid1 $pid2 $pid3 $pid4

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

appname="trim.music"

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

MIN_GO_VER="1.27.1"
SYS_GO_VER=$(go version 2>/dev/null | grep -oP 'go\K[0-9]+\.[0-9]+(\.[0-9]+)?' || echo "")

if [ -n "$SYS_GO_VER" ] && [ "$(printf '%s\n%s' "$SYS_GO_VER" "$MIN_GO_VER" | sort -V | head -n1)" = "$MIN_GO_VER" ]; then
    :
else
    curl -sS -O "https://dl.google.com/go/go${MIN_GO_VER}.linux-amd64.tar.gz"
    tar -xf "go${MIN_GO_VER}.linux-amd64.tar.gz"
    export PATH=$PWD/go/bin:$PATH
fi
go env -w GOPROXY=https://goproxy.cn,direct
go env -w GOSUMDB=sum.golang.org
go mod init httpproxy
go get golang.org/x/sys@v0.48.0
CGO_ENABLED=0 GOOS=linux GOARCH="${arch}" go build -trimpath -ldflags="-s -w -buildid=" -o "${appname}/httpproxy" httpproxy.go

touch -m -d "@1798790160" "${appname}/httpproxy"

barch=$(file -b "${appname}/httpproxy" | grep -oP '(x86-64|aarch64)' | head -1)

case "$arch" in
  amd64) expect="x86-64" ;;
  arm64) expect="aarch64" ;;
esac

if [ "$barch" != "$expect" ]; then
  echo "Architecture mismatch: expected $expect, but got $barch" >&2
  exit 1
fi

echo -e "buildid executable \033[32m$barch\033[0m bin file"

mv start.sh music.sql "${appname}/"

touch -m -r "$(find ${appname} -maxdepth 1 -mindepth 1 -printf '%T@ %p\n' | sort -rn | head -n1 | cut -d' ' -f2-)" "${appname}"

output="${appname}-${arch}.tgz"

tar --sort=name --owner=0 --group=0 --numeric-owner -C "${appname}" -czf "$output" .
touch -m -r "${appname}" "$output"

paste -d'  ' \
  <(sha256sum "$output" | awk '{printf "\033[36m%s\033[0m", $1}') \
  <(ls -lh --time-style="+%Y/%m/%d %H:%M" "$output" | awk '{printf \
  "\033[32m%s\033[0m \033[33m%-5s\033[0m \033[36m%s %s\033[0m", $(NF), $5, $6, $7}')

rm -rf "$appname" "$filename" "$decrypted" app.tgz go* httpproxy.go
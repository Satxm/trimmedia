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

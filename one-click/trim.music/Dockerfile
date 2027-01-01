FROM --platform=$BUILDPLATFORM debian:bookworm AS builder

ARG TARGETARCH
ARG BUILDARCH

RUN cat > fakebroker.go <<'GOEOF'
package main

import (
  "bytes"
  "context"
  "encoding/binary"
  "encoding/json"
  "flag"
  "fmt"
  "io"
  "log"
  "net"
  "net/http"
  "os"
  "os/signal"
  "path"
  "path/filepath"
  "strings"
  "syscall"

  "golang.org/x/sys/unix"
)

const (
  appCenterAddr  = "/run/com.trim.app.center.sock"
  brokerAddr     = "/run/trim_app_cgi/rpcbroker"
  socketPath     = "/var/run/trim_open_gateway_apiscope.socket"
  defaultToken   = "reserved"
  magicNumber    = "CPRT" // magic number for rpc protocol
  headerSize     = 80
  payloadLenPos  = 18
  payloadLenSize = 2
)

type (
  Service struct {
    Id    string `json:"id"`
    Name  string `json:"name"`
    IP    string `json:"ip"`
    Uds   string `json:"uds"`
    Type  int    `json:"type"`
    Token string `json:"token"`
  }

  Request struct {
    Header []byte `json:"-"`
    Data   struct {
      Uid      uint32   `json:"uid"`
      Pid      uint32   `json:"pid"`
      Req      string   `json:"req"`
      ReqId    string   `json:"reqid"`
      AppName  string   `json:"appName"`
      UserName string   `json:"user"`
      Services []string `json:"services,omitempty"`
    } `json:"data"`
  }

  BaseResp struct {
    Data   any    `json:"data,omitempty"`
    ReqId  string `json:"reqid"`
    Result string `json:"result"`
    Rev    string `json:"rev"`
    Req    string `json:"req,omitempty"`
  }

  Response struct {
    Data BaseResp `json:"data"`
  }

  AppAuthorizedDir struct {
    Type     int    `json:"storageType"`
    Path     string `json:"path"`
    UserName string `json:"uname"`
  }

  AuthPath struct {
    Editable bool   `json:"isEditable"`
    Perm     int    `json:"perm"`
    Status   int    `json:"status"`
    Path     string `json:"path"`
  }
)

var (
  username          string
  logPath           string
  folders           string
  authPathResp      []byte
  appAuthorizedDirs []AppAuthorizedDir
  marshaledUserId   = json.RawMessage(`{"uid": 1000}`)

  services = []Service{
    {Id: "com.trim.main", Name: "TRIM Service", Uds: brokerAddr, Token: defaultToken, Type: 1},
    {Id: "com.trim.sysinfo", Name: "System Info Provider Service", Uds: brokerAddr, Token: defaultToken},
    {Id: "com.trim.filestor", Name: "File Storage Service", Uds: brokerAddr, Token: defaultToken},
    {Id: "com.trim.extdev", Name: "TRIM External Device Manger Service", Uds: brokerAddr, Token: defaultToken},
    {Id: "com.trim.usersrv", Name: "User Service", Uds: brokerAddr, Token: defaultToken},
    {Id: "com.trim.imagesrv", Name: "Imagesrv Service", Uds: brokerAddr, Token: defaultToken},
    {Id: "com.trim.network", Name: "Network Service", Uds: brokerAddr, Token: defaultToken},
  }
)

func init() {
  flag.StringVar(&username, "u", "admin", "user name")
  flag.StringVar(&logPath, "p", "/var/log/rpcbroker.log", "log file path")
  flag.StringVar(&folders, "f", "/vol1/1000/media:", "media folders")
  flag.Parse()

  splited := strings.Split(folders, ":")
  appAuthorizedDirs = make([]AppAuthorizedDir, 0, len(splited))
  authPaths := make([]AuthPath, 0, len(splited))

  for _, v := range splited {
    if strings.TrimSpace(v) == "" {
      continue
    }
    appAuthorizedDirs = append(appAuthorizedDirs, AppAuthorizedDir{Path: v, Type: 3, UserName: username})
    authPaths = append(authPaths, AuthPath{Path: v, Perm: 6, Editable: true})
  }
  authPathResp, _ = json.Marshal(map[string]any{"code": 0, "msg": "", "data": map[string][]AuthPath{"list": authPaths}})
}

func getLatestVolsInfo() json.RawMessage {
  var availableSize uint64 = 137438953472 // 默认兜底值 (128 GB)

  splited := strings.Split(folders, ":")
  for _, v := range splited {
    if strings.TrimSpace(v) == "" {
      continue
    }
    size, err := getAvailableSpace(v)
    if err == nil {
      availableSize = size
      break
    }
  }

  return json.RawMessage(fmt.Sprintf(
    `{"vols":[{"index":1,"state":0,"sysname":"dm-0","uuid":"trim_00000000_1111_2222_3333_444444444444-0","size":%d,"used":0,"voltype":61267}],"count":1}`,
    availableSize,
  ))
}

func getAvailableSpace(pathStr string) (uint64, error) {
  absPath, err := filepath.Abs(pathStr)
  if err != nil {
    return 0, fmt.Errorf("failed to get absolute path: %w", err)
  }
  absPath, err = filepath.EvalSymlinks(absPath)
  if err != nil {
    return 0, fmt.Errorf("failed to resolve symbolic link: %w", err)
  }
  var stat unix.Statfs_t
  if err := unix.Statfs(absPath, &stat); err != nil {
    return 0, fmt.Errorf("statfs call failed: %w", err)
  }
  return stat.Bavail * uint64(stat.Bsize), nil
}

func NewResp(req *Request, data any) BaseResp {
  return BaseResp{ReqId: req.Data.ReqId, Req: req.Data.Req, Data: data, Result: "succ", Rev: "0.1"}
}

func NewErrorResp(req *Request) BaseResp {
  return BaseResp{ReqId: req.Data.ReqId, Req: req.Data.Req, Result: "fail", Rev: "0.1"}
}

func readHeader(conn net.Conn) ([]byte, error) {
  header := make([]byte, headerSize)
  if _, err := io.ReadFull(conn, header); err != nil {
    return nil, err
  }
  if !bytes.Equal(header[:4], []byte(magicNumber)) {
    return nil, fmt.Errorf("invalid magic number: %x", header[:4])
  }
  return header, nil
}

func parseRequest(conn net.Conn) (*Request, error) {
  header, err := readHeader(conn)
  if err != nil {
    return nil, err
  }

  plLen := getPayloadLength(header)
  payload, err := readPayload(conn, plLen)
  if err != nil {
    return nil, fmt.Errorf("read payload failed (header=%x): %w", header, err)
  }

  var req Request
  if err := json.Unmarshal(payload, &req); err != nil {
    return nil, fmt.Errorf("unmarshal payload failed: %w (payload=%s)", err, payload)
  }

  req.Header = header
  return &req, nil
}

func getPayloadLength(header []byte) uint16 {
  return binary.LittleEndian.Uint16(header[payloadLenPos : payloadLenPos+payloadLenSize])
}

func readPayload(conn net.Conn, length uint16) ([]byte, error) {
  if length == 0 {
    return nil, fmt.Errorf("payload len is zero")
  }
  payload := make([]byte, length)
  _, err := io.ReadFull(conn, payload)
  return payload, err
}

func writeResponse(conn net.Conn, header []byte, payload []byte) error {
  length := uint16(len(payload))
  binary.LittleEndian.PutUint16(header[payloadLenPos:payloadLenPos+payloadLenSize], length)
  _, err := conn.Write(append(header, payload...))
  return err
}

func processRequest(req *Request) BaseResp {
  switch req.Data.Req {
  case "com.trim.rpcbroker.apply":
    return NewResp(req, services)

  case "com.trim.usersrv.getUserId", "com.trim.sysinfo.getUserId":
    return NewResp(req, marshaledUserId)

  case "com.trim.filestor.getAppAuthorizedDir":
    return NewResp(req, appAuthorizedDirs)

  case "com.trim.sysinfo.getAllVolsInfo":
    return NewResp(req, getLatestVolsInfo())

  default:
    log.Println("unknown req:", req.Data.Req)
    return NewErrorResp(req)
  }
}

func handleConnection(conn net.Conn) {
  defer conn.Close()
  addr := conn.RemoteAddr()

  log.Printf("client %s connected\n", addr)

  for {
    req, err := parseRequest(conn)
    if err != nil {
      log.Printf("read request error from %s: %v\n", addr, err)
      return
    }

    resp := processRequest(req)

    data, _ := json.Marshal(Response{Data: resp})
    log.Println("response:", string(data))
    if err := writeResponse(conn, req.Header, data); err != nil {
      log.Printf("write resp error: %v\n", err)
      return
    }
  }
}

func gateway_apiscope() {
  paths := []string{}
  for _, p := range strings.Split(folders, ":") {
    if strings.TrimSpace(p) != "" {
      paths = append(paths, p)
    }
  }
  respObj := map[string]any{
    "code": 0, "msg": "",
    "data": map[string]any{"paths": paths},
  }
  respBody, _ := json.Marshal(respObj)

  os.Remove(socketPath)
  l, err := net.Listen("unix", socketPath)
  if err != nil {
    log.Fatalf("listen %s: %v", socketPath, err)
  }
  log.Printf("apiscope listening on %s, paths=%v", socketPath, paths)

  mux := http.NewServeMux()
  mux.HandleFunc("/api/v1/trimapp", func(w http.ResponseWriter, r *http.Request) {
    body, _ := io.ReadAll(io.LimitReader(r.Body, 1<<20))
    var req struct {
      ReqID string `json:"reqId"`
      Req   string `json:"req"`
    }
    _ = json.Unmarshal(body, &req)
    w.Header().Set("Content-Type", "application/json")
    if req.Req != "trim.file.getSharedAccessibleFolders" {
      w.Write([]byte(`{"reqId":"` + req.ReqID + `","code":200001,"msg":"unsupported req","data":null}`))
      return
    }
    out := map[string]any{"reqId": req.ReqID, "code": 0, "msg": ""}
    var data map[string]any
    _ = json.Unmarshal(respBody, &data)
    out["data"] = data["data"]
    b, _ := json.Marshal(out)
    w.Write(b)
  })
  log.Fatal(http.Serve(l, mux))
}

func main() {
  log.SetFlags(log.LstdFlags | log.Lshortfile)
  if logPath != "" {
    if f, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0666); err == nil {
      defer f.Close()
      log.SetOutput(f)
    }
  }

  ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
  defer stop()

  // start auth http server
  os.RemoveAll(appCenterAddr)
  al, err := net.Listen("unix", appCenterAddr)
  if err != nil {
    log.Fatalf("listen app center %s failed: %v", appCenterAddr, err)
  }
  defer al.Close()

  go func() {
    log.Println("app center serve:", http.Serve(al, nil))
  }()

  http.HandleFunc("/rpc/v1/sysconfig/app/auth-path", func(w http.ResponseWriter, r *http.Request) {
    w.Header().Set("Content-Type", "application/json")
    w.Write(authPathResp)
  })

  go gateway_apiscope()

  // start rpc broker
  os.Remove(brokerAddr)
  os.MkdirAll(path.Dir(brokerAddr), 0755)

  listener, err := net.Listen("unix", brokerAddr)
  if err != nil {
    log.Fatalf("listen rpc broker %s failed: %v", brokerAddr, err)
  }
  defer listener.Close()

  log.Printf("rpc broker listening on %s\n", brokerAddr)

  go func() {
    <-ctx.Done()
    log.Println("shutdown signal received, closing listeners")
    listener.Close()
    al.Close()
  }()

  for {
    conn, err := listener.Accept()
    if err != nil {
      if ctx.Err() != nil {
        log.Println("rpc broker stopped")
        return
      }
      log.Printf("accept error: %v\n", err)
      continue
    }
    go handleConnection(conn)
  }
}
GOEOF

RUN cat > music.sql <<"SQLEOF" && touch -m -d "@1798790160" music.sql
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

RUN cat > httpproxy.go <<"GOEOF"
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

RUN cat > start.sh <<'STARTEOF' && chmod +x start.sh && touch -m -d "@1798790160" start.sh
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

RUN apt update && apt install -y curl jq gawk openssl binutils xz-utils

RUN cat > mediasrv.sh <<'EOF' && chmod +x mediasrv.sh && /bin/bash mediasrv.sh
#!/bin/bash
set -eux

case "${TARGETARCH}" in
    amd64) platform="x86" ;;
    arm64) platform="arm" ;;
esac

data=$(curl -sS "https://apiv2-liveupdate.fnnas.com/?platform=${platform}" | head -c -256 | jq -r '.packages[] | select(.packageName=="trim")')
dlkey=$(echo "$data" | jq -r '.dlkey')
url=$(echo "$data" | jq -r '.url')
filename=$(basename "$url")

secret=$(printf '%s' "$dlkey" | base64 -d 2>/dev/null | od -An -v -tx1 | tr -s ' ' '\n' | sed '/^$/d' | gawk '{for(i=1;i<=NF;i++) printf "%c", xor(strtonum("0x"$i), 94)}')
path=$(sed -E 's#^[^/]*//[^/]*([^?]*)?.*$#\1#' <<< "$url")
t=$(date +%s)

sign=$(printf '%s' "${secret}${path}${t}" | md5sum | awk '{print $1}')
url="${url}?sign=${sign}&t=${t}"

curl -fL -C - -R -O "$url"

ar x "$filename"
mkdir -p mediasrv mediasrv/etc

tar -C mediasrv -xf data.tar.xz \
 --strip-components=3 \
 ./usr/trim/bin/mediasrv \
 ./usr/trim/lib/mediasrv \
 ./usr/trim/lib/libhwinfo.so \
 ./usr/trim/lib/libhwinfo.so.0 \
 ./usr/trim/lib/libhwinfo.so.0.8 \
 ./usr/trim/lib/libigputop.so \
 ./usr/trim/lib/libigputop.so.0 \
 ./usr/trim/lib/libigputop.so.0.7 \
 ./usr/trim/lib/libnebula.so \
 ./usr/trim/lib/libppjson.so \
 $(if [ "$TARGETARCH" = "amd64" ]; then echo "./usr/local/lib/libzmq.so.5"; fi) \
 $(if [ "$TARGETARCH" = "amd64" ]; then echo "./usr/local/lib/libzmq.so.5.2.6"; fi)

curl -O "https://dl.google.com/go/go1.27.1.linux-${BUILDARCH}.tar.gz"
tar -xf "go1.27.1.linux-${BUILDARCH}.tar.gz"
export PATH=$PWD/go/bin:$PATH
go env -w GOPROXY=https://goproxy.cn,direct
go env -w GOSUMDB=sum.golang.org
go mod init fakebroker
go get golang.org/x/sys@v0.48.0
CGO_ENABLED=0 GOOS=linux GOARCH="${TARGETARCH}" go build -trimpath -ldflags="-s -w -buildid=" -o mediasrv/bin/rpcbroker fakebroker.go

touch -m -d "@1798790160" mediasrv/bin/rpcbroker

find mediasrv -type d | while read dir; do
  newest=$(find "$dir" -maxdepth 1 -type f -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n1 | cut -d' ' -f2-)
  [ -n "$newest" ] && touch -m -r "$newest" "$dir"
done

touch -m -r "$(find mediasrv -type f -printf '%T@ %p\n' | sort -rn | head -n1 | cut -d' ' -f2-)" mediasrv/etc
touch -m -r "$(find mediasrv -type f -printf '%T@ %p\n' | sort -rn | head -n1 | cut -d' ' -f2-)" mediasrv

rm -rf go*
EOF

RUN cat > trim-media.sh <<'EOF' && chmod +x trim-media.sh && /bin/bash trim-media.sh
#!/bin/bash
set -eux

case "${TARGETARCH}" in
    amd64) platform="x86" ;;
    arm64) platform="arm" ;;
esac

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

decrypted="${appname}_${version}_${TARGETARCH}_decrypt.tar"

openssl enc -aes-256-cfb -d -K "$key" -iv "$iv" -in "$filename" -out "$decrypted" -nosalt
dd if=/dev/zero of="$decrypted" bs=512 count=4 oflag=append conv=notrunc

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
CGO_ENABLED=0 GOOS=linux GOARCH="$TARGETARCH" go build -trimpath -ldflags="-s -w -buildid=" -o "${appname}/httpproxy" httpproxy.go

touch -m -d "@1798790160" "${appname}/httpproxy"

mv start.sh music.sql "${appname}/"

touch -m -r "$(find ${appname} -maxdepth 1 -mindepth 1 -printf '%T@ %p\n' | sort -rn | head -n1 | cut -d' ' -f2-)" "${appname}"

rm -rf go*
EOF

# ====== end of builder ======

# ======  final stage   ======
FROM debian:bookworm

ARG TARGETARCH

ENV LD_LIBRARY_PATH=/usr/trim/lib:/usr/trim/lib/mediasrv/lib \
    LOG_LEVEL=info \
    MEDIA_DIRS=/vol1/1000/music \
    USER_NAME=admin \
    PUID=1000 \
    GUID=1000

RUN apt update && \
    apt install -y --no-install-recommends \
        ca-certificates clinfo openssl sqlite3 ffmpeg \
        libaacs0 libass9 libbdplus0 libbluray2 libdrm2 libegl1 \
        libegl1 libgles2 libjemalloc2 libmp3lame0 libopenmpt0 \
        libopus0 libpci3 libsoxr0 libtcmalloc-minimal4 libtheora0 \
        libva2 libva-drm2 libvorbisenc2 libvpx7 libwebp7 libwebpmux3 \
        libx264-164 libx265-199 libzmq5 libzvbi0 mesa-opencl-icd \
        mesa-va-drivers ocl-icd-libopencl1 va-driver-all \
        $(if [ "$TARGETARCH" = "amd64" ]; then echo "intel-opencl-icd"; fi) && \
    apt clean && \
    rm -rf /var/lib/apt/lists/*

COPY --from=builder /mediasrv /usr/trim
COPY --from=builder /trim.music /var/apps/trim.music

VOLUME ["/vol1/1000/music", "/var/apps/trim.music/var", "/var/apps/trim.music/meta"]

WORKDIR /var/apps/trim.music

EXPOSE 8007

ENTRYPOINT ["/var/apps/trim.music/start.sh"]

CMD []

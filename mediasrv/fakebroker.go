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

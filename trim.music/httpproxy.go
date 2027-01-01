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

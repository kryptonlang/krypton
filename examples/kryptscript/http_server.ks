#!/usr/bin/env kr
// http_server.ks — Phase 3 HTTP server (k:server_native, BSD sockets).
// Usage: ./examples/kryptscript/http_server.ks [port]     (default 18766)
//   GET  /json        -> {"ok":true}
//   POST /echo        -> request body echoed back
//   anything else     -> "method=.. path=.. q=<query y>"
// Runs until killed (Ctrl-C / SIGTERM).
import "k:server_native"

just run {
    let port = argCount() > 0 ? arg(0) : "18766"
    let srv = serverListen(port)
    if srv < 0 { printErr("http_server: listen failed on port " + port)  exit(1) }
    print("listening on " + port)
    while "1" == "1" {
        let cl = serverAccept(srv)
        if cl >= 0 {
            let req = serverRead(cl)
            let path = reqPath(req)
            if path == "/json" {
                serveJson(cl, "{\"ok\":true}")
            } else if path == "/echo" && reqMethod(req) == "POST" {
                serveText(cl, reqBody(req))
            } else {
                serveText(cl, "method=" + reqMethod(req) + " path=" + path + " q=" + queryValue(req, "y"))
            }
        }
    }
}

#!/usr/bin/env kr
// phase2_network.ks — Phase 2 network/data with k:script (curl-backed).
// Usage: ./examples/kryptscript/phase2_network.ks <base-url>
//   <base-url> must serve GET /hello.txt, GET /json, POST /echo
//   (tests/test_script_http.sh starts a local server with exactly that).
import "k:script"

just run {
    if argCount() == 0 { scDie("usage: phase2_network.ks <base-url>") }
    let base = arg(0)

    print("get=" + _scChompTest(scHttpGet(base + "/hello.txt")))
    print("status=" + scHttpStatus(base + "/hello.txt"))
    print("status404=" + scHttpStatus(base + "/missing"))

    let posted = scHttpPostJson(base + "/echo", "{\"a\":1}")
    print("post echo=" + posted)

    let j = scJsonParse(scHttpGetWithHeaders(base + "/json", "X-Test: yes"))
    print("json ok=" + scJsonGet(j, "ok") + " n=" + scJsonGet(j, "n"))

    print("uuid=" + scUuid())
    print("b64=" + scBase64Encode("hello") + " dec=" + scBase64Decode("aGVsbG8="))
    print("url=" + scUrlEncode("a b&c") + " dec=" + scUrlDecode("a%20b%26c"))
    print("sha256=" + scSha256Text("hello"))
    print("phase2-ok")
}

func _scChompTest(s) {
    let t = s
    while len(t) > 0 && substring(t, len(t) - 1, len(t)) == "\n" { t = substring(t, 0, len(t) - 1) }
    emit t
}

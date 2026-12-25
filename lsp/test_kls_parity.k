// lsp/test_kls_parity.k — LSP parity regression coverage.
//
// Verifies the Windows ARM64 parity fixes in the self-hosted language server
// modules: entry recognition accepts `excite`, `main`, and `just run`, and
// completion advertises the current keyword/builtin surface (including
// `environ` and the full `buf*` family). Runs as a normal Krypton program.

import "lex.k"
import "validate.k"
import "symbols.k"
import "complete.k"
import "k:json_emit"

func tokensPart(r) {
    let sep = lxSep()
    let i = 0
    while i < len(r) {
        if r[i] == sep { emit substring(r, 0, i) }
        i += 1
    }
    emit r
}

func check(name, ok) {
    if ok == 1 {
        print("[PASS] " + name)
    } else {
        print("[FAIL] " + name)
        exit("1")
    }
}

func hasLabel(completed, label) {
    if contains(completed, "\"label\":\"" + label + "\"") { emit 1 }
    emit 0
}

just run {
    let src = "func helper() { emit 1 }\n\nfunc main() { emit 2 }\n\nfunc excite() { emit 3 }\n\nexcite {\n    print(\"excite\")\n}\n\nmain {\n    print(\"main\")\n}\n\njust run {\n    print(\"just\")\n}\n"
    let toks = tokensPart(lspTokenize(src))
    let diag = validateTokens(toks)
    check("balanced source has no diagnostics", len(diag) == 0)

    let syms = documentSymbolJson(toks)
    check("helper is a function symbol", contains(syms, "\"name\":\"helper\",\"kind\":12"))
    check("func main remains a function symbol", contains(syms, "\"name\":\"main\",\"kind\":12"))
    check("func excite remains a function symbol", contains(syms, "\"name\":\"excite\",\"kind\":12"))
    check("excite entry symbol", contains(syms, "\"name\":\"excite\",\"kind\":6"))
    check("main entry symbol", contains(syms, "\"name\":\"main\",\"kind\":6"))
    check("just run entry symbol", contains(syms, "\"name\":\"just run\",\"kind\":6"))

    let namedToks = tokensPart(lspTokenize("excite startup {\n    print(\"named\")\n}\n"))
    let namedSyms = documentSymbolJson(namedToks)
    check("named excite entry symbol", contains(namedSyms, "\"name\":\"excite startup\",\"kind\":6"))

    let comp = completionJson(toks)
    check("keyword excite", hasLabel(comp, "excite") == 1)
    check("keyword callback", hasLabel(comp, "callback") == 1)
    check("keyword go", hasLabel(comp, "go") == 1)
    check("keyword jxt", hasLabel(comp, "jxt") == 1)
    check("keyword process", hasLabel(comp, "process") == 1)
    check("builtin environ", hasLabel(comp, "environ") == 1)
    check("builtin setEnviron", hasLabel(comp, "setEnviron") == 1)
    check("builtin bufGetWordAt", hasLabel(comp, "bufGetWordAt") == 1)
    check("builtin bufSetWordAt", hasLabel(comp, "bufSetWordAt") == 1)
    check("builtin bufGetDwordAt", hasLabel(comp, "bufGetDwordAt") == 1)
    check("builtin bufSetDwordAt", hasLabel(comp, "bufSetDwordAt") == 1)
    check("builtin bufGetQwordAt", hasLabel(comp, "bufGetQwordAt") == 1)
    check("builtin bufSetQwordAt", hasLabel(comp, "bufSetQwordAt") == 1)
    check("builtin bufGetWordAtBE", hasLabel(comp, "bufGetWordAtBE") == 1)
    check("builtin bufGetDwordAtBE", hasLabel(comp, "bufGetDwordAtBE") == 1)
    check("builtin bufGetQwordAtBE", hasLabel(comp, "bufGetQwordAtBE") == 1)
    check("builtin callPtr", hasLabel(comp, "callPtr") == 1)
    check("builtin sockConnect", hasLabel(comp, "sockConnect") == 1)
    check("builtin readProc", hasLabel(comp, "readProc") == 1)
    check("buffer function helper", hasLabel(comp, "helper") == 1)

    print("LSP_KLS_PARITY_PASS")
}

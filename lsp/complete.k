// lsp/complete.k — Completion list builder.
//
// Returns a JSON array of CompletionItem for the open document.
// Sources, in order:
//   1. Krypton keywords         (CompletionItemKind.Keyword = 14)
//   2. Native builtins          (CompletionItemKind.Function = 3)
//   3. Functions in this buffer (CompletionItemKind.Function = 3)
//
// Position-insensitive for now — we return the same set regardless of
// where the cursor is. Refining for context (e.g. only show types
// after `:` ) is session-3 work.

module complete

func cpKindKeyword()  { emit "14" }
func cpKindFunction() { emit "3" }
func cpKindModule()   { emit "9" }

func cpItem(label, kind, detail) {
    emit jeObj3("label",  jeStr(label),
                "kind",   jeRaw(kind),
                "detail", jeStr(detail))
}

// Hand-curated keyword list. Mirrors lex.k's lxIsKW plus the `excite`
// entry token — keep in sync. Pipe-separated for cheap iteration.
func cpKeywords() {
    emit "func|fn|let|const|if|else|while|for|in|do|loop|until|break|continue|match|emit|return|try|catch|throw|module|import|export|struct|class|type|objk|protocol|object|require|method|conforms|callback|jxt|excite|just|go|true|false|null|quantum|qpute|process|measure|prepare"
}

// Hand-curated builtins. Mirrors compiler/compile.k's builtin table plus
// the legacy/IR helper names retained below. Pipe-separated.
func cpBuiltins() {
    emit "print|kp|printErr|readLine|input|readFile|writeFile|arg|argCount|len|count|substring|charAt|indexOf|contains|startsWith|endsWith|replace|trim|lstrip|rstrip|center|toLower|toUpper|padLeft|padRight|charCode|fromCharCode|format|strReverse|isAlpha|isDigit|isSpace|toInt|parseInt|abs|min|max|pow|sqrt|sign|clamp|bin|floor|ceil|round|split|length|first|last|head|tail|append|join|reverse|sort|unique|fill|zip|slice|listIndexOf|every|some|countOf|sumList|maxList|minList|range|words|lines|keys|values|hasKey|structNew|getField|setField|hasField|structFields|random|timestamp|environ|setEnviron|exit|assert|type|isTruthy|toStr|throw|mapDel|exec|shellRun|fadd|fsub|fmul|fdiv|fsqrt|ffloor|fceil|fround|fformat|flt|fgt|feq|intToFloat|floatToInt|sbNew|sbAppend|sbToString|bufNew|bufStr|bufGetDword|bufSetDword|bufGetWord|bufGetQword|bufGetDwordAt|bufGetQwordAt|bufSetByte|bufGetByte|bufSetDwordAt|bufSetQwordAt|bufGetWordAt|bufSetWordAt|bufGetWordAtBE|bufGetDwordAtBE|bufGetQwordAtBE|handleOut|handleGet|handleInt|toHandle|ptrDeref|ptrIndex|callPtr|callDll1|getLine|lineCount|envNew|envSet|envGet|makeResult|getResultTag|getResultVal|getResultEnv|getResultPos|gcAllocated|gcAllocCount|gcShadowCount|gcShadowPop|gcShadowPush|gcWalkAllocs|gcLiveCount|gcMark|gcSweep|gcFreelistCount|rdtsc|pause|mfence|lfence|sfence|gcLimit|gcSetLimit|gcSetThreshold|gcCollect|gcReset|gcCheckpoint|gcRestore|gcSlabCount|gcSlabBytes|sockMake|sockBind|sockListen|sockAccept|sockRecv|sockSend|sockClose|sockRecvStr|sockConnect|fdRead|fdReadN|fdWrite|fdClose|fdSetNonblock|ioctl|sleepUs|ptyMaster|ptySlaveName|ptyForkExec|ptySetSize|procAlive|waitChild|unixConnect|memfdCreate|mmapShared|sockSendFd|sockRecvFd|readProc|repeat|hex|isAlphaNum|tokenize|tokAt|tokVal|tokType|pairVal|pairPos|pairNew|splitBy|mapGet|mapSet|remove|bitOr|bitAnd|bitXor|bitNot|shl|shr|str"
}

// Append all `WORD` segments from a pipe-list `|w1|w2|w3|` (no leading
// or trailing pipe) as cpItems with the given kind+detail.
func cpAppendPipeList(parts, list, kind, detail) {
    let n = len(list)
    let i = 0
    let start = 0
    while i <= n {
        if i == n || list[i] == "|" {
            if i > start {
                let word = substring(list, start, i)
                let frag = cpItem(word, kind, detail)
                if parts == "" { parts = frag }
                else           { parts = parts + "\t" + frag }
            }
            start = i + 1
        }
        i += 1
    }
    emit parts
}

// Pull function names from the buffer's tokens (anywhere — even nested).
// Returns a TAB-separated CompletionItem list.
func cpBufferFuncs(toks) {
    let parts = ""
    let nLines = lineCount(toks)
    let i = 0
    while i < nLines {
        let row = getLine(toks, i)
        if len(row) > 0 {
            let typ = lxType(row)
            let val = lxVal(row)
            if typ == "KW" && (val == "func" || val == "fn" || val == "callback") {
                if i + 1 < nLines {
                    let nxt = getLine(toks, i + 1)
                    if lxType(nxt) == "ID" {
                        let name = lxVal(nxt)
                        let frag = cpItem(name, cpKindFunction(), "user function")
                        if parts == "" { parts = frag }
                        else           { parts = parts + "\t" + frag }
                    }
                }
            }
        }
        i += 1
    }
    emit parts
}

// Build the full completion array for an open document.
func completionJson(toks) {
    let parts = ""
    parts = cpAppendPipeList(parts, cpKeywords(), cpKindKeyword(),  "keyword")
    parts = cpAppendPipeList(parts, cpBuiltins(), cpKindFunction(), "builtin")
    let bufFuncs = cpBufferFuncs(toks)
    if bufFuncs != "" {
        if parts == "" { parts = bufFuncs }
        else           { parts = parts + "\t" + bufFuncs }
    }
    // Wrap in CompletionList (LSP allows either array or CompletionList).
    let items = jeArrFrom(parts)
    emit jeObj2("isIncomplete", jeRaw("false"), "items", items)
}

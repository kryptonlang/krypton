// compiler/kryptos_aarch64/kash.k — KASH: the Kryptos terminal interpreter.
//
// Scripts are NOT compiled: KryptScript/KASH typed in the terminal runs
// interpreted, like normal scripts (sh/POSIX wording). This file is the
// first low-level phase: concise syntax, close to the kernel syscalls.
//
// Syntax (concise, to the point):
//   data.filter(&.active).map(&.name)     dot linking, &.field shorthand
//   echo hello & upper & print            & is the pipe (not |)
//   ls, cd, pwd, cat, echo, env, export   sh/POSIX-style aliases
//
// KUDO (sandbox-aware from the start): default-deny capabilities.
// File access goes through the syscall seam (sysRead/sysWrite/sysExec);
// /etc/shadow and /etc/gshadow are always denied, reads and writes fail
// closed. Writes are allowed only inside the session directory or TMPDIR.
//
// Kernel seam: KASH_KERNEL=linux (default, today) or thompson (later,
// same API, fail-closed stub until it exists — never claimed present).

import "k:script"

let KWD = ""
let KASH_KERNEL = "linux"
let LASTRC = 0
let VARS = ""
let RS = ""
let US = ""

func kUp(s) {
    let out = ""
    let i = 0
    while i < len(s) {
        let c = charCode(s[i])
        if c >= 97 && c <= 122 { out = out + fromCharCode(c - 32) }
        if c < 97 || c > 122 { out = out + s[i] }
        i = i + 1
    }
    emit out
}

func kLow(s) {
    let out = ""
    let i = 0
    while i < len(s) {
        let c = charCode(s[i])
        if c >= 65 && c <= 90 { out = out + fromCharCode(c + 32) }
        if c < 65 || c > 90 { out = out + s[i] }
        i = i + 1
    }
    emit out
}


func kStarts(s, pref) {
    let r = "0"
    if len(pref) <= len(s) {
        if substring(s, 0, len(pref)) == pref { r = "1" }
    }
    emit r
}

func kEnds(s, suf) {
    let r = "0"
    if len(suf) <= len(s) {
        if substring(s, len(s) - len(suf), len(s)) == suf { r = "1" }
    }
    emit r
}

func kFirstWord(s) {
    let t = trim(s)
    let i = 0
    while i < len(t) && t[i] != " " && t[i] != "\t" { i = i + 1 }
    emit substring(t, 0, i)
}

func kRest(s) {
    let t = trim(s)
    let i = 0
    while i < len(t) && t[i] != " " && t[i] != "\t" { i = i + 1 }
    emit trim(substring(t, i, len(t)))
}

func kWords(s) {
    // whitespace-split into RS-joined words (no quote handling needed here)
    let out = ""
    let cur = ""
    let i = 0
    let t = trim(s)
    while i < len(t) {
        if t[i] == " " || t[i] == "\t" {
            if cur != "" { out = out + cur + RS  cur = "" }
        }
        if t[i] != " " && t[i] != "\t" { cur = cur + t[i] }
        i = i + 1
    }
    if cur != "" { out = out + cur }
    emit out
}

func kWordAt(words, idx) {
    // words are RS-joined; 0-based
    let i = 0
    let n = 0
    let start = 0
    while i <= len(words) {
        if i == len(words) || words[i] == RS {
            if n == idx { emit substring(words, start, i) }
            n = n + 1
            start = i + 1
        }
        i = i + 1
    }
    emit ""
}

func kWordCount(words) {
    let n = 0
    if words != "" { n = 1 }
    let i = 0
    while i < len(words) {
        if words[i] == RS { n = n + 1 }
        i = i + 1
    }
    emit n + ""
}

// ── KUDO policy + syscall seam ──────────────────────────────────────────────

func kudoAbs(p) {
    let path = trim(p)
    if kStarts(path, "/") == "0" {
        if kStarts(path, "./") == "1" { path = substring(path, 2, len(path)) }
        path = KWD + "/" + path
    }
    // normalize ./ and ../ segments
    let parts = ""
    let cur = ""
    let i = 0
    let full = path + "/"
    while i < len(full) {
        if full[i] == "/" {
            if cur == ".." {
                let j = len(parts)
                while j > 0 && parts[j - 1] != "/" { j = j - 1 }
                if j > 0 { parts = substring(parts, 0, j - 1) }
            }
            if cur != "" && cur != "." && cur != ".." { parts = parts + "/" + cur }
            cur = ""
        }
        if full[i] != "/" { cur = cur + full[i] }
        i = i + 1
    }
    if parts == "" { parts = "/" }
    emit parts
}

func kudoDenied(abs) {
    // always-denied sensitive paths (fail closed, for every caller)
    if abs == "/etc/shadow" { emit "1" }
    if abs == "/etc/gshadow" { emit "1" }
    if kEnds(abs, "/etc/shadow") == "1" { emit "1" }
    if kEnds(abs, "/etc/gshadow") == "1" { emit "1" }
    if indexOf(abs, "/.ssh/id_") >= 0 { emit "1" }
    emit "0"
}

func kudoWriteOk(abs) {
    if kudoDenied(abs) == "1" { emit "0" }
    if abs == KWD { emit "0" }
    if kStarts(abs, KWD + "/") == "1" { emit "1" }
    if kStarts(abs, scTmpDir() + "/") == "1" { emit "1" }
    emit "0"
}

func sysKernelOk() {
    if KASH_KERNEL == "thompson" {
        printErr("kash: Thompson kernel seam not implemented yet (fail-closed)\n")
        emit "0"
    }
    emit "1"
}

func sysRead(p) {
    let abs = kudoAbs(p)
    if kudoDenied(abs) == "1" {
        printErr("kash: KUDO denied read: " + abs + "\n")
        LASTRC = 1
        emit ""
    }
    if sysKernelOk() == "0" { LASTRC = 1  emit "" }
    emit scReadText(abs)
}

func sysWrite(p, text) {
    let abs = kudoAbs(p)
    if kudoWriteOk(abs) == "0" {
        printErr("kash: KUDO denied write: " + abs + "\n")
        LASTRC = 1
        emit "0"
    }
    if sysKernelOk() == "0" { LASTRC = 1  emit "0" }
    scWriteText(abs, text)
    emit "1"
}

func envPrefix() {
    let out = ""
    let rec = VARS + RS
    let i = 0
    let start = 0
    while i < len(rec) {
        if rec[i] == RS {
            let line = substring(rec, start, i)
            let sep = indexOf(line, US)
            if sep > 0 {
                let nm = substring(line, 0, sep)
                if kStarts(nm, "__env_") == "1" {
                    out = out + "export " + substring(nm, 6, len(nm)) + "=" + _scQ(substring(line, sep + 1, len(line))) + "; "
                }
            }
            start = i + 1
        }
        i = i + 1
    }
    emit out
}

func sysExec(cmd) {
    // Seam: Linux today via the host shell; Kryptos native = execve syscall.
    if sysKernelOk() == "0" { LASTRC = 1  emit "" }
    emit scRun(envPrefix() + cmd)
}

// ── variables (RS-separated name US value records) ──────────────────────────

func varGet(name) {
    let rec = VARS + RS
    let i = 0
    let start = 0
    while i <= len(rec) {
        if i == len(rec) || rec[i] == RS {
            let line = substring(rec, start, i)
            let sep = indexOf(line, US)
            if sep > 0 && substring(line, 0, sep) == name { emit substring(line, sep + 1, len(line)) }
            start = i + 1
        }
        i = i + 1
    }
    emit ""
}

func varHas(name) {
    emit varGet(name) != "" ? "1" : (indexOf(VARS, name + US) >= 0 ? "1" : "0")
}

func varSet(name, value) {
    // replace existing record if present
    let out = ""
    let rec = VARS
    let i = 0
    let start = 0
    while i <= len(rec) {
        if i == len(rec) || rec[i] == RS {
            let line = substring(rec, start, i)
            let sep = indexOf(line, US)
            if !(sep > 0 && substring(line, 0, sep) == name) {
                if line != "" { out = out + line + RS }
            }
            start = i + 1
        }
        i = i + 1
    }
    VARS = out + name + US + value
    emit ""
}

// ── JSON list helpers (elements are RS-joined JSON texts) ───────────────────

func jsonElems(arr) {
    let out = ""
    let depth = 0
    let inStr = "0"
    let esc = "0"
    let cur = ""
    let i = 1
    let end = len(arr) - 1
    while i < end {
        let ch = arr[i]
        let isSep = (inStr == "0" && ch == "," && depth == 0) ? "1" : "0"
        if isSep == "1" {
            out = out + trim(cur) + RS
            cur = ""
        }
        if isSep == "0" {
            if esc == "1" { esc = "0" }
            if esc == "0" && ch == "\\" && inStr == "1" { esc = "1" }
            if esc == "0" && ch == "\"" { inStr = inStr == "1" ? "0" : "1" }
            if inStr == "0" {
                if ch == "{" || ch == "[" { depth = depth + 1 }
                if ch == "}" || ch == "]" { depth = depth - 1 }
            }
            cur = cur + ch
        }
        i = i + 1
    }
    if trim(cur) != "" { out = out + trim(cur) }
    if out != "" {
        if out[len(out) - 1] == RS { out = substring(out, 0, len(out) - 1) }
    }
    emit out
}

func elemField(elem, field) {
    let m = scJsonParse(elem)
    let t = scJsonType(m, field)
    emit scJsonGet(m, field) + US + t
}

func fieldVal(pair) { emit substring(pair, 0, indexOf(pair, US)) }
func fieldType(pair) { emit substring(pair, indexOf(pair, US) + 1, len(pair)) }

func truthy(v) {
    if v == "" { emit "0" }
    if v == "0" { emit "0" }
    if v == "false" { emit "0" }
    if v == "null" { emit "0" }
    emit "1"
}

func parseFieldArg(arg) {
    // &.field | &.field==value | &.field!=value  →  field US op+$ US value
    let a = trim(arg)
    if kStarts(a, "&.") == "1" { a = substring(a, 2, len(a)) }
    let eq = indexOf(a, "==")
    if eq >= 0 { emit substring(a, 0, eq) + US + "==" + US + trimUnquote(substring(a, eq + 2, len(a))) }
    let ne = indexOf(a, "!=")
    if ne >= 0 { emit substring(a, 0, ne) + US + "!=" + US + trimUnquote(substring(a, ne + 2, len(a))) }
    emit a + US + "" + US + ""
}

func trimUnquote(s) {
    let t = trim(s)
    if len(t) >= 2 && t[0] == "\"" && t[len(t) - 1] == "\"" { t = substring(t, 1, len(t) - 1) }
    emit t
}

func applyMethod(listJson, method, arg) {
    let elems = jsonElems(listJson)
    let n = toInt(kWordCount2(elems))
    if method == "count" { emit n + "" }
    if method == "join" {
        let sep = trimUnquote(arg)
        let out = ""
        let i = 0
        while i < n {
            let e = kWordAt2(elems, i)
            let v = e
            if kStarts(trim(e), "\"") == "1" { v = trimUnquote(e) }
            if kStarts(trim(e), "{") == "1" { v = e }
            if i > 0 { out = out + sep }
            out = out + v
            i = i + 1
        }
        emit out
    }
    if method == "head" || method == "tail" {
        let cnt = toInt(trimUnquote(arg))
        if cnt <= 0 { cnt = 1 }
        if cnt > n { cnt = n }
        let out = "["
        let i = 0
        while i < cnt {
            let idx = method == "head" ? i : n - cnt + i
            if i > 0 { out = out + "," }
            out = out + kWordAt2(elems, idx)
            i = i + 1
        }
        emit out + "]"
    }
    if method == "first" {
        if n == 0 { emit "" }
        emit kWordAt2(elems, 0)
    }
    if method == "last" {
        if n == 0 { emit "" }
        emit kWordAt2(elems, n - 1)
    }
    if method == "filter" {
        let spec = parseFieldArg(arg)
        let f = fieldVal(spec)
        let rest = substring(spec, indexOf(spec, US) + 1, len(spec))
        let op = substring(rest, 0, indexOf(rest, US))
        let want = substring(rest, indexOf(rest, US) + 1, len(rest))
        let out = "["
        let kept = 0
        let i = 0
        while i < n {
            let e = kWordAt2(elems, i)
            let v = fieldVal(elemField(e, f))
            let keep = "0"
            if op == "==" { keep = v == want ? "1" : "0" }
            if op == "!=" { keep = v != want ? "1" : "0" }
            if op == "" { keep = truthy(v) }
            if keep == "1" {
                if kept > 0 { out = out + "," }
                out = out + e
                kept = kept + 1
            }
            i = i + 1
        }
        emit out + "]"
    }
    if method == "map" {
        let spec = parseFieldArg(arg)
        let f = fieldVal(spec)
        let out = "["
        let i = 0
        while i < n {
            let pair = elemField(kWordAt2(elems, i), f)
            let v = fieldVal(pair)
            let t = fieldType(pair)
            if i > 0 { out = out + "," }
            if t == "s" { out = out + scJsonStr(v) }
            if t == "n" || t == "b" { out = out + v }
            if t != "s" && t != "n" && t != "b" { out = out + "null" }
            i = i + 1
        }
        emit out + "]"
    }
    printErr("kash: unknown method: ." + method + "\n")
    emit listJson
}

// RS-joined list access (elements must not contain RS/newlines)
func kWordCount2(list) {
    let n = 0
    if list != "" { n = 1 }
    let i = 0
    while i < len(list) {
        if list[i] == RS { n = n + 1 }
        i = i + 1
    }
    emit n + ""
}

func kWordAt2(list, idx) {
    let i = 0
    let n = 0
    let start = 0
    while i <= len(list) {
        if i == len(list) || list[i] == RS {
            if n == idx { emit substring(list, start, i) }
            n = n + 1
            start = i + 1
        }
        i = i + 1
    }
    emit ""
}

func matchClose(s, openIdx) {
    let depth = 0
    let inStr = "0"
    let esc = "0"
    let i = openIdx
    while i < len(s) {
        let ch = s[i]
        if esc == "1" { esc = "0" }
        if esc == "0" && ch == "\\" && inStr == "1" { esc = "1" }
        if esc == "0" && ch == "\"" { inStr = inStr == "1" ? "0" : "1" }
        if inStr == "0" {
            if ch == "[" || ch == "(" || ch == "{" { depth = depth + 1 }
            if ch == "]" || ch == ")" || ch == "}" {
                depth = depth - 1
                if depth == 0 { emit i + "" }
            }
        }
        i = i + 1
    }
    emit "-1"
}

// ── expression evaluation: literals, vars, dot chains ───────────────────────

func evalChain(expr) {
    let e = trim(expr)
    let base = ""
    let rest = ""
    if kStarts(e, "[") == "1" {
        let close = toInt(matchClose(e, 0))
        if close < 0 { printErr("kash: unbalanced [\n")  LASTRC = 1  emit "" }
        base = substring(e, 0, close + 1)
        rest = substring(e, close + 1, len(e))
    } else if kStarts(e, "\"") == "1" {
        let close = -1
        let escQ = "0"
        let qi = 1
        while qi < len(e) && close < 0 {
            if escQ == "1" { escQ = "0" }
            if escQ == "0" && e[qi] == "\\" { escQ = "1" }
            if escQ == "0" && e[qi] == "\"" { close = qi }
            qi = qi + 1
        }
        if close < 0 { printErr("kash: unbalanced quote\n")  LASTRC = 1  emit "" }
        base = trimUnquote(substring(e, 0, close + 1))
        rest = substring(e, close + 1, len(e))
    } else {
        // variable or bare word/number, up to first '.'
        let dot = indexOf(e, ".")
        let name = dot >= 0 ? substring(e, 0, dot) : e
        rest = dot >= 0 ? substring(e, dot, len(e)) : ""
        if varHas(trim(name)) == "1" { base = varGet(trim(name)) }
        if varHas(trim(name)) == "0" { base = trim(name) }
    }
    while kStarts(rest, ".") == "1" {
        let body = substring(rest, 1, len(rest))
        let par = indexOf(body, "(")
        if par < 0 { printErr("kash: expected ( after ." + body + "\n")  LASTRC = 1  emit base }
        let method = substring(body, 0, par)
        let close = toInt(matchClose(body, par))
        if close < 0 { printErr("kash: unbalanced (\n")  LASTRC = 1  emit base }
        let arg = substring(body, par + 1, close)
        let after = substring(body, close + 1, len(body))
        let wasList = kStarts(base, "[")
        if wasList == "1" { base = applyMethod(base, method, arg) }
        if wasList == "0" {
            if method == "count" { base = len(base) + "" }
            if method == "count" { emit base }
            printErr("kash: ." + method + " needs a list\n")
            LASTRC = 1
        }
        rest = after
    }
    emit base
}

// ── sh/POSIX aliases ────────────────────────────────────────────────────────

func isCommand(w) {
    let cmds = "pwd cd ls cat echo env export mkdir cp mv rm touch which whoami date head tail wc sleep true false exit"
    emit indexOf(" " + cmds + " ", " " + w + " ") >= 0 ? "1" : "0"
}

func evalCommand(line) {
    let w = kFirstWord(line)
    let rest = kRest(line)
    let words = kWords(rest)
    let a1 = kWordAt(words, 0)
    let a2 = kWordAt(words, 1)
    LASTRC = 0
    if w == "pwd" { emit KWD }
    if w == "cd" {
        let target = a1 == "" ? scHome() : a1
        let abs = kudoAbs(target)
        if scIsDir(abs) == "0" { printErr("kash: cd: no such directory: " + target + "\n")  LASTRC = 1  emit "" }
        KWD = abs
        emit ""
    }
    if w == "ls" {
        let dir = a1 == "" ? KWD : kudoAbs(a1)
        emit sysExec("ls -1 " + _scQ(dir) + " 2>/dev/null")
    }
    if w == "cat" {
        if a1 == "" { printErr("usage: cat FILE\n")  LASTRC = 1  emit "" }
        emit sysRead(a1)
    }
    if w == "echo" { emit trimUnquote(rest) }
    if w == "env" { emit sysExec("env") }
    if w == "export" {
        let eq = indexOf(a1, "=")
        if eq <= 0 { printErr("usage: export K=V\n")  LASTRC = 1  emit "" }
        setEnviron(substring(a1, 0, eq), substring(a1, eq + 1, len(a1)))
        varSet("__env_" + substring(a1, 0, eq), substring(a1, eq + 1, len(a1)))
        emit ""
    }
    if w == "mkdir" {
        if kudoWriteOk(kudoAbs(a1)) == "0" { printErr("kash: KUDO denied write: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        scMkdirp(kudoAbs(a1))
        emit ""
    }
    if w == "touch" {
        if kudoWriteOk(kudoAbs(a1)) == "0" { printErr("kash: KUDO denied write: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        scTouch(kudoAbs(a1))
        emit ""
    }
    if w == "cp" {
        if kudoDenied(kudoAbs(a1)) == "1" { printErr("kash: KUDO denied read: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        if kudoWriteOk(kudoAbs(a2)) == "0" { printErr("kash: KUDO denied write: " + kudoAbs(a2) + "\n")  LASTRC = 1  emit "" }
        emit scCopy(kudoAbs(a1), kudoAbs(a2)) == "1" ? "" : "cp failed"
    }
    if w == "mv" {
        if kudoDenied(kudoAbs(a1)) == "1" { printErr("kash: KUDO denied read: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        if kudoWriteOk(kudoAbs(a2)) == "0" { printErr("kash: KUDO denied write: " + kudoAbs(a2) + "\n")  LASTRC = 1  emit "" }
        emit scMove(kudoAbs(a1), kudoAbs(a2)) == "1" ? "" : "mv failed"
    }
    if w == "rm" {
        let target = a1
        let rec = "0"
        if a1 == "-r" || a1 == "-rf" { rec = "1"  target = a2 }
        if kudoWriteOk(kudoAbs(target)) == "0" { printErr("kash: KUDO denied write: " + kudoAbs(target) + "\n")  LASTRC = 1  emit "" }
        if rec == "1" { scRemove(kudoAbs(target)) }
        if rec == "0" { scRemoveFile(kudoAbs(target)) }
        emit ""
    }
    if w == "which" { emit scWhich(a1) }
    if w == "whoami" { emit trim(sysExec("id -un")) }
    if w == "date" { emit trim(sysExec("date")) }
    if w == "head" || w == "tail" {
        let nn = "10"
        let file = a1
        if toInt(kWordCount(words)) >= 3 { nn = a2  file = kWordAt(words, 2) }
        if kudoDenied(kudoAbs(file)) == "1" { printErr("kash: KUDO denied read: " + kudoAbs(file) + "\n")  LASTRC = 1  emit "" }
        emit sysExec(w + " -n " + nn + " " + _scQ(kudoAbs(file)))
    }
    if w == "wc" {
        if kudoDenied(kudoAbs(a1)) == "1" { printErr("kash: KUDO denied read: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        emit sysExec("wc -l " + _scQ(kudoAbs(a1)))
    }
    if w == "sleep" { scSleepMs(toInt(a1) * 1000)  emit "" }
    if w == "true" { emit "" }
    if w == "false" { LASTRC = 1  emit "" }
    if w == "exit" { emit "KASH_EXIT_SENTINEL" }
    printErr("kash: unknown command: " + w + "\n")
    LASTRC = 127
    emit ""
}

// ── & pipe ──────────────────────────────────────────────────────────────────

func splitPipe(line) {
    // split on top-level " & " → stages joined by "\n"
    let out = ""
    let depth = 0
    let inStr = "0"
    let esc = "0"
    let cur = ""
    let i = 0
    while i < len(line) {
        let ch = line[i]
        let isSep = "0"
        if inStr == "0" && depth == 0 && i + 2 < len(line) {
            if substring(line, i, i + 3) == " & " { isSep = "1" }
        }
        if isSep == "1" {
            out = out + trim(cur) + "\n"
            cur = ""
            i = i + 3
        }
        if isSep == "0" {
            if esc == "1" { esc = "0" }
            if esc == "0" && ch == "\\" && inStr == "1" { esc = "1" }
            if esc == "0" && ch == "\"" { inStr = inStr == "1" ? "0" : "1" }
            if inStr == "0" {
                if ch == "[" || ch == "(" || ch == "{" { depth = depth + 1 }
                if ch == "]" || ch == ")" || ch == "}" { depth = depth - 1 }
            }
            cur = cur + ch
            i = i + 1
        }
    }
    out = out + trim(cur)
    emit out
}

func pipeStage(value, stage) {
    let st = trim(stage)
    if st == "print" { print(value)  emit "KASH_PRINTED_SENTINEL" }
    if st == "upper" { emit kUp(value) }
    if st == "lower" { emit kLow(value) }
    if st == "trim" { emit trim(value) }
    if st == "count" { emit lineCount(value) + "" }
    if kStarts(st, "grep:") == "1" {
        let pat = substring(st, 5, len(st))
        let out = ""
        let n = lineCount(value)
        let i = 0
        while i < n {
            let ln = getLine(value, i)
            if indexOf(ln, pat) >= 0 { out = out + ln + "\n" }
            i = i + 1
        }
        emit out
    }
    if kStarts(st, "head:") == "1" {
        let cnt = toInt(substring(st, 5, len(st)))
        let out = ""
        let i = 0
        while i < cnt && i < lineCount(value) { out = out + getLine(value, i) + "\n"  i = i + 1 }
        emit out
    }
    if kStarts(st, "tail:") == "1" {
        let cnt = toInt(substring(st, 5, len(st)))
        let n = lineCount(value)
        let out = ""
        let i = n - cnt
        if i < 0 { i = 0 }
        while i < n { out = out + getLine(value, i) + "\n"  i = i + 1 }
        emit out
    }
    // unknown stage: treat as command name applied to value via stdin-less exec is out of scope
    printErr("kash: unknown pipe stage: " + st + "\n")
    LASTRC = 1
    emit value
}

// ── line evaluation ─────────────────────────────────────────────────────────

func evalLine(raw) {
    let line = trim(raw)
    if line == "" { emit "0" }
    if kStarts(line, "#") == "1" { emit "0" }
    if line == "exit" { emit "1" }

    // let NAME = expr   |   NAME = expr
    let work = line
    if kStarts(work, "let ") == "1" { work = trim(substring(work, 4, len(work))) }
    let eq = indexOf(work, "=")
    if eq > 0 {
        let name = trim(substring(work, 0, eq))
        let rhs = trim(substring(work, eq + 1, len(work)))
        let nameOk = "1"
        if len(name) == 0 { nameOk = "0" }
        let nc = 0
        while nc < len(name) {
            let c = charCode(name[nc])
            if !((c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 95) { nameOk = "0" }
            nc = nc + 1
        }
        if len(name) > 0 {
            let c0 = charCode(name[0])
            if !((c0 >= 65 && c0 <= 90) || (c0 >= 97 && c0 <= 122) || c0 == 95) { nameOk = "0" }
        }
        if nameOk == "1" && isCommand(name) == "0" && kStarts(work, "export ") == "0" {
            varSet(name, evalChain(rhs))
            emit "0"
        }
    }

    // & pipeline?
    let stages = splitPipe(line)
    if lineCount(stages) > 1 {
        let first = getLine(stages, 0)
        let value = isCommand(kFirstWord(first)) == "1" ? evalCommand(first) : evalChain(first)
        if kStarts(value, "KASH_EXIT_SENTINEL") == "1" { emit "1" }
        let printed = "0"
        let i = 1
        while i < lineCount(stages) {
            let r = pipeStage(value, getLine(stages, i))
            if kStarts(r, "KASH_PRINTED_SENTINEL") == "1" { printed = "1"  value = "" }
            if kStarts(r, "KASH_PRINTED_SENTINEL") == "0" { value = r }
            i = i + 1
        }
        if printed == "0" { print(value) }
        emit "0"
    }

    if isCommand(kFirstWord(line)) == "1" {
        let out = evalCommand(line)
        if kStarts(out, "KASH_EXIT_SENTINEL") == "1" { emit "1" }
        if out != "" { print(out) }
        emit "0"
    }

    print(evalChain(line))
    emit "0"
}

just run {
    RS = fromCharCode(30)
    US = fromCharCode(31)
    KWD = scCwd()
    KASH_KERNEL = scEnvOr("KASH_KERNEL", "linux")
    if argCount() >= 1 && arg(0) == "-c" {
        if argCount() >= 2 { evalLine(arg(1)) }
    }
    if argCount() >= 1 && arg(0) != "-c" {
        let text = scReadText(arg(0))
        let n = lineCount(text)
        let i = 0
        let stop = "0"
        while i < n && stop == "0" {
            if evalLine(getLine(text, i)) == "1" { stop = "1" }
            i = i + 1
        }
    }
    if argCount() == 0 {
        let stop = "0"
        while stop == "0" {
            printErr("kash> ")
            let ln = readLine()
            if ln == "" { stop = "1" }
            if ln != "" { stop = evalLine(ln) }
        }
    }
    emit ""
}

// compiler/kryptos_aarch64/kash.k — KASH: the Kryptos terminal interpreter.
//
// Scripts are NOT compiled: KryptScript/KASH typed in the terminal runs
// interpreted, like normal scripts (sh/POSIX wording). This file is the
// first low-level phase: concise syntax, close to the kernel syscalls.
//
// Syntax (concise, to the point):
//   data.filter(&.active).map(&.name)     dot linking, &.field shorthand
//   echo hello & upper & print            & is the pipe (not |)
//   bg cmd / spawn cmd                    real parallel execution (OS jobs)
//   chan c; send c msg; recv c            file-backed channel (cross-process)
//   incr x / cas x a b / aincr x n        atomics (session-local / locked file)
//   ls, cd, pwd, cat, echo, env, export   sh/POSIX-style aliases
//
// KUDO (sandbox-aware from the start): default-deny capabilities.
// File access goes through the syscall seam (sysRead/sysWrite/sysExec);
// /etc/shadow and /etc/gshadow are always denied, reads and writes fail
// closed. Writes are allowed only inside the session directory or TMPDIR.
//
// Aligned with Thompson-Kernel kernel-lang/kash.k (spec skeleton):
//   aliases ll/l/h/j/gc (kash_expand_alias), CAP_READ gate per dot-chain
//   step (kash_dot_chain), CAP_EXEC gate on pipe/exec (kash_pipe/
//   kash_execve). Caps are session strings in KASH_CAPS (default
//   "read,write,exec"); every denial writes an audit record (see below).
// Kernel seam: KASH_KERNEL=linux (default, today) or thompson (later,
// same API, fail-closed stub until it exists — never claimed present).

import "k:script"

let KWD = ""
let KASH_KERNEL = "linux"
let LASTRC = 0
let VARS = ""
let CURSRC = ""
let CURPOS = 0
let CURELEM = ""
let CURDONE = "1"
let JOBN = 0
let TASKN = 0
let QEMPTY = "1"
let KASH_CAPS = "read,write,exec"
let HISTORY = ""
let CACHE_SRC = ""
let CACHE_ELEMS = ""
let ELEMS_N = 0
let ARRSRC = ""
let ARRPOS = 0
let ARRDEPTH = 0
let ARRINSTR = "0"
let ARRESC = "0"
let ARELEM_OK = "0"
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

func kudoAuditDeny(op, path) {
    // Audit record: one line appended to $TMPDIR/kash-kudo-audit.log per
    // denial. Fail-closed means the operation is refused AND recorded.
    let rec = scNowEpoch() + " kudo-deny op=" + op + " path=" + path + " caps=" + KASH_CAPS + "\n"
    let f = scTmpDir() + "/kash-kudo-audit.log"
    scWriteText(f, scReadTextOr(f, "") + rec)
    printErr("kash: audit " + rec)
    emit ""
}

func kudoCapOk(cap) {
    emit indexOf("," + KASH_CAPS + ",", "," + cap + ",") >= 0 ? "1" : "0"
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
    if kudoCapOk("read") == "0" {
        kudoAuditDeny("read-cap", abs)
        printErr("kash: KUDO denied read (missing CAP_READ): " + abs + "\n")
        LASTRC = 1
        emit ""
    }
    if kudoDenied(abs) == "1" {
        kudoAuditDeny("read", abs)
        printErr("kash: KUDO denied read: " + abs + "\n")
        LASTRC = 1
        emit ""
    }
    if sysKernelOk() == "0" { LASTRC = 1  emit "" }
    emit scReadText(abs)
}

func sysWrite(p, text) {
    let abs = kudoAbs(p)
    if kudoCapOk("write") == "0" {
        kudoAuditDeny("write-cap", abs)
        printErr("kash: KUDO denied write (missing CAP_WRITE): " + abs + "\n")
        LASTRC = 1
        emit "0"
    }
    if kudoWriteOk(abs) == "0" {
        kudoAuditDeny("write", abs)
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
    if kudoCapOk("exec") == "0" {
        kudoAuditDeny("exec-cap", kFirstWord(cmd))
        printErr("kash: KUDO denied exec (missing CAP_EXEC)\n")
        LASTRC = 1
        emit ""
    }
    if sysKernelOk() == "0" { LASTRC = 1  emit "" }
    emit scRun(envPrefix() + cmd)
}

// ── variables (RS-separated name US value records) ──────────────────────────

func varSpan(name) {
    // Locate record "name US value" in VARS (RS-separated records).
    // Returns "start:vstart:vend" (value spans vstart..vend) or "-1:-1:-1".
    // Uses indexOf (host-speed search) instead of per-char scans.
    let rest = VARS
    let base = 0
    let done = "0"
    let result = "-1:-1:-1"
    while done == "0" {
        let q = indexOf(rest, name + US)
        if q < 0 { done = "1" }
        if q >= 0 {
            let abs = base + q
            let atStart = "0"
            if abs == 0 { atStart = "1" }
            if abs > 0 {
                if VARS[abs - 1] == RS { atStart = "1" }
            }
            if atStart == "1" {
                let vstart = q + len(name) + 1
                let eol = indexOf(substring(rest, vstart, len(rest)), RS)
                let vend = eol < 0 ? base + len(rest) : base + vstart + eol
                result = abs + ":" + (base + vstart) + ":" + vend
                done = "1"
            }
            if atStart == "0" {
                base = base + q + 1
                rest = substring(VARS, base, len(VARS))
                if base >= len(VARS) { done = "1" }
            }
        }
    }
    emit result
}

func spanField(sp, idx) {
    let c1 = indexOf(sp, ":")
    let f0 = substring(sp, 0, c1)
    if idx == 0 { emit f0 }
    let rest = substring(sp, c1 + 1, len(sp))
    let c2 = indexOf(rest, ":")
    if idx == 1 { emit substring(rest, 0, c2) }
    emit substring(rest, c2 + 1, len(rest))
}

func varGet(name) {
    let sp = varSpan(name)
    if kStarts(sp, "-1:") == "1" { emit "" }
    emit substring(VARS, toInt(spanField(sp, 1)), toInt(spanField(sp, 2)))
}

func varHas(name) {
    emit kStarts(varSpan(name), "-1:") == "1" ? "0" : "1"
}

func varSet(name, value) {
    let sp = varSpan(name)
    if kStarts(sp, "-1:") == "1" {
        if VARS == "" { VARS = name + US + value }
        if VARS != "" { VARS = VARS + RS + name + US + value }
        emit ""
    }
    let start = toInt(spanField(sp, 0))
    let vend = toInt(spanField(sp, 2))
    VARS = substring(VARS, 0, start) + name + US + value + substring(VARS, vend, len(VARS))
    emit ""
}

// ── JSON list helpers (elements are RS-joined JSON texts) ───────────────────

func arrReset(arr) {
    // Streaming cursor over a JSON array text: elements are produced
    // one at a time by arrNext() with no intermediate joined string,
    // so method passes are O(n) in array size (no quadratic building).
    ARRSRC = arr
    ARRPOS = 1
    ARRDEPTH = 0
    ARRINSTR = "0"
    ARRESC = "0"
    ARELEM_OK = "0"
    CURELEM = ""
    CURDONE = len(arr) <= 2 ? "1" : "0"
    emit ""
}

func arrNext() {
    if CURDONE == "1" { emit "" }
    let end = len(ARRSRC) - 1
    let start = ARRPOS
    let i = ARRPOS
    let stop = -1
    while i < end && stop < 0 {
        let ch = ARRSRC[i]
        let wasEsc = ARRESC
        if ARRESC == "1" { ARRESC = "0" }
        if wasEsc == "0" && ch == "\\" && ARRINSTR == "1" { ARRESC = "1" }
        if wasEsc == "0" && ch == "\"" { ARRINSTR = ARRINSTR == "1" ? "0" : "1" }
        if ARRINSTR == "0" {
            if ch == "{" || ch == "[" { ARRDEPTH = ARRDEPTH + 1 }
            if ch == "}" || ch == "]" { ARRDEPTH = ARRDEPTH - 1 }
            if ch == "," && ARRDEPTH == 0 { stop = i }
        }
        i = i + 1
    }
    let elemEnd = stop < 0 ? end : stop
    CURELEM = trim(substring(ARRSRC, start, elemEnd))
    ARELEM_OK = CURELEM == "" ? "0" : "1"
    if stop < 0 {
        CURDONE = "1"
        ARRPOS = end
    }
    if stop >= 0 { ARRPOS = stop + 1 }
    emit CURELEM
}

func elemFieldSlow(elem, field) {
    let m = scJsonParse(elem)
    let t = scJsonType(m, field)
    emit scJsonGet(m, field) + US + t
}

// Fast top-level field extraction: indexOf the quoted key, then scan the
// value token. Falls back to the full JSON parse for nested values.
func elemField(elem, field) {
    let key = "\"" + field + "\""
    let at = indexOf(elem, key)
    if at < 0 { emit "" + US + "" }
    let i = at + len(key)
    while i < len(elem) && (elem[i] == " " || elem[i] == ":") { i = i + 1 }
    if i >= len(elem) { emit "" + US + "" }
    let c = elem[i]
    if c == "\"" {
        let out = ""
        let j = i + 1
        let esc = "0"
        let doneS = "0"
        while j < len(elem) && doneS == "0" {
            let ch2 = elem[j]
            let handled = "0"
            if esc == "1" {
                if ch2 == "n" { out = out + "\n" }
                if ch2 != "n" { out = out + ch2 }
                esc = "0"
                handled = "1"
            }
            if handled == "0" {
                if ch2 == "\\" { esc = "1" }
                if ch2 == "\"" { doneS = "1" }
                if ch2 != "\\" && ch2 != "\"" { out = out + ch2 }
            }
            j = j + 1
        }
        emit out + US + "s"
    }
    if c == "{" || c == "[" { emit elemFieldSlow(elem, field) }
    if kStarts(substring(elem, i, len(elem)), "true") == "1" { emit "true" + US + "b" }
    if kStarts(substring(elem, i, len(elem)), "false") == "1" { emit "false" + US + "b" }
    if kStarts(substring(elem, i, len(elem)), "null") == "1" { emit "null" + US + "z" }
    let num = ""
    let j2 = i
    while j2 < len(elem) && elem[j2] != "," && elem[j2] != "}" && elem[j2] != "]" && elem[j2] != " " {
        num = num + elem[j2]
        j2 = j2 + 1
    }
    if num != "" { emit num + US + "n" }
    emit elemFieldSlow(elem, field)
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

func elemsReset(src) {
    CURSRC = src
    CURPOS = 0
    CURELEM = ""
    CURDONE = len(src) == 0 ? "1" : "0"
    emit ""
}

func elemsNext() {
    if CURDONE == "1" { emit "" }
    let j = CURPOS
    while j < len(CURSRC) && CURSRC[j] != RS { j = j + 1 }
    CURELEM = substring(CURSRC, CURPOS, j)
    if j >= len(CURSRC) { CURDONE = "1" }
    CURPOS = j + 1
    emit CURELEM
}

func applyMethod(listJson, method, arg) {
    if method == "count" {
        arrReset(listJson)
        let n = 0
        while CURDONE == "0" {
            arrNext()
            if ARELEM_OK == "1" { n = n + 1 }
        }
        emit n + ""
    }
    if method == "join" {
        let sep = trimUnquote(arg)
        let out = ""
        let first = "1"
        arrReset(listJson)
        while CURDONE == "0" {
            arrNext()
            if ARELEM_OK == "1" {
                let e = CURELEM
                let v = e
                if kStarts(trim(e), "\"") == "1" { v = trimUnquote(e) }
                if kStarts(trim(e), "{") == "1" { v = e }
                if first == "0" { out = out + sep }
                first = "0"
                out = out + v
            }
        }
        emit out
    }
    if method == "head" || method == "tail" {
        let cnt = toInt(trimUnquote(arg))
        if cnt <= 0 { cnt = 1 }
        arrReset(listJson)
        let total = 0
        while CURDONE == "0" {
            arrNext()
            if ARELEM_OK == "1" { total = total + 1 }
        }
        if cnt > total { cnt = total }
        let skip = method == "tail" ? total - cnt : 0
        arrReset(listJson)
        let out = "["
        let first = "1"
        let idx = 0
        while CURDONE == "0" {
            arrNext()
            if ARELEM_OK == "1" {
                if idx >= skip {
                    if first == "0" { out = out + "," }
                    first = "0"
                    out = out + CURELEM
                }
                idx = idx + 1
            }
        }
        emit out + "]"
    }
    if method == "first" {
        arrReset(listJson)
        if CURDONE == "1" { emit "" }
        arrNext()
        emit ARELEM_OK == "1" ? CURELEM : ""
    }
    if method == "last" {
        arrReset(listJson)
        let last = ""
        while CURDONE == "0" {
            arrNext()
            if ARELEM_OK == "1" { last = CURELEM }
        }
        emit last
    }
    if method == "filter" {
        let spec = parseFieldArg(arg)
        let f = fieldVal(spec)
        let rest = substring(spec, indexOf(spec, US) + 1, len(spec))
        let op = substring(rest, 0, indexOf(rest, US))
        let want = substring(rest, indexOf(rest, US) + 1, len(rest))
        let out = "["
        let kept = 0
        arrReset(listJson)
        while CURDONE == "0" {
            arrNext()
            if ARELEM_OK == "1" {
                let e = CURELEM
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
            }
        }
        emit out + "]"
    }
    if method == "map" {
        let spec = parseFieldArg(arg)
        let f = fieldVal(spec)
        let out = "["
        let first = "1"
        arrReset(listJson)
        while CURDONE == "0" {
            arrNext()
            if ARELEM_OK == "1" {
                let pair = elemField(CURELEM, f)
                let v = fieldVal(pair)
                let t2 = fieldType(pair)
                if first == "0" { out = out + "," }
                first = "0"
                if t2 == "s" { out = out + scJsonStr(v) }
                if t2 == "n" || t2 == "b" { out = out + v }
                if t2 != "s" && t2 != "n" && t2 != "b" { out = out + "null" }
            }
        }
        emit out + "]"
    }
    printErr("kash: unknown method: ." + method + "\n")
    emit listJson
}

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
        let wasEsc = esc
        if esc == "1" { esc = "0" }
        if wasEsc == "0" && ch == "\\" && inStr == "1" { esc = "1" }
        if wasEsc == "0" && ch == "\"" { inStr = inStr == "1" ? "0" : "1" }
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
        if kudoCapOk("read") == "0" {
            kudoAuditDeny("dotchain", "method:." + method)
            printErr("kash: KUDO denied dot-chain (missing CAP_READ)\n")
            LASTRC = 1
            emit ""
        }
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
    let cmds = "pwd cd ls cat echo env export mkdir cp mv rm touch which whoami date head tail wc sleep true false exit bg poll wait chan send recv incr decr cas aincr spawn yield join tasks ll l gc j h waitall pool trysend tryrecv waitms awaitchan"
    emit indexOf(" " + cmds + " ", " " + w + " ") >= 0 ? "1" : "0"
}

// Queues are US-joined (US cannot appear in VARS record splitting,
// which is RS-based; values may contain US after the first separator).
func qPop(varName) {
    let q = varGet(varName)
    if q == "" { QEMPTY = "1"  emit "" }
    QEMPTY = "0"
    let at = indexOf(q, US)
    if at < 0 { varSet(varName, "")  emit q }
    varSet(varName, substring(q, at + 1, len(q)))
    emit substring(q, 0, at)
}

func qRemove(varName, item) {
    let out = ""
    let q = varGet(varName)
    let first = "1"
    let i = 0
    let start = 0
    while i <= len(q) {
        if i == len(q) || q[i] == US {
            let it = substring(q, start, i)
            if it != "" && it != item {
                if first == "0" { out = out + US }
                first = "0"
                out = out + it
            }
            start = i + 1
        }
        i = i + 1
    }
    varSet(varName, out)
    emit ""
}

func qCount(q) {
    if q == "" { emit "0" }
    let n = 1
    let i = 0
    while i < len(q) {
        if q[i] == US { n = n + 1 }
        i = i + 1
    }
    emit n + ""
}



func bgLaunch(rest) {
    // KUDO lexical fail-closed scan: denied paths anywhere in the command
    // text abort the launch before any process/thread starts.
    if kudoCapOk("exec") == "0" {
        kudoAuditDeny("exec-cap", kFirstWord(rest))
        printErr("kash: KUDO denied exec (missing CAP_EXEC)\n")
        LASTRC = 1
        emit ""
    }
    if indexOf(rest, "/etc/shadow") >= 0 { kudoAuditDeny("read", "/etc/shadow")  printErr("kash: KUDO denied read: /etc/shadow\n")  LASTRC = 1  emit "" }
    if indexOf(rest, "/etc/gshadow") >= 0 { kudoAuditDeny("read", "/etc/gshadow")  printErr("kash: KUDO denied read: /etc/gshadow\n")  LASTRC = 1  emit "" }
    if indexOf(rest, "/.ssh/id_") >= 0 { kudoAuditDeny("read", "private-key")  printErr("kash: KUDO denied read: private key\n")  LASTRC = 1  emit "" }
    if sysKernelOk() == "0" { LASTRC = 1  emit "" }
    emit scAsyncStart("cd " + _scQ(KWD) + " && " + rest)
}

func chanDirFail(name) {
    // returns "1" if the channel/atomic name is unsafe (path escape)
    emit indexOf(name, "/") >= 0 ? "1" : "0"
}

func chanDir(name) {
    emit scTmpDir() + "/kash-chan-" + name
}


func shellOnce(cmd) {
    // Run a one-shot locked shell operation; retry while the mkdir lock
    // is held by a peer (empty output == lock busy exit). Returns trimmed
    // stdout, or "" after 40 tries.
    let tries = 0
    let out = ""
    while tries < 40 && out == "" {
        out = trim(scRun(cmd))
        if out == "" { scRun("sleep 0.01") }
        tries = tries + 1
    }
    emit out
}

func taskDrainOldest() {
    let id = qPop("__tasks")
    if QEMPTY == "1" { emit "" }
    let jd = varGet("__taskjob" + id)
    varSet("__taskjob" + id, "")
    if jd == "" { emit "" }
    let act = toInt(varGet("__poolactive"))
    if act > 0 { varSet("__poolactive", act - 1 + "") }
    let r = scAsyncWait(jd)
    LASTRC = toInt(getField(r, "rc"))
    emit trim(getField(r, "out"))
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
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", substring(a1, 0, eq))  printErr("kash: KUDO denied write (missing CAP_WRITE): export " + substring(a1, 0, eq) + "\n")  LASTRC = 1  emit "" }
        setEnviron(substring(a1, 0, eq), substring(a1, eq + 1, len(a1)))
        varSet("__env_" + substring(a1, 0, eq), substring(a1, eq + 1, len(a1)))
        emit ""
    }
    if w == "mkdir" {
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", kudoAbs(a1))  printErr("kash: KUDO denied write (missing CAP_WRITE): " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        if kudoWriteOk(kudoAbs(a1)) == "0" { kudoAuditDeny("write", kudoAbs(a1))  printErr("kash: KUDO denied write: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        scMkdirp(kudoAbs(a1))
        emit ""
    }
    if w == "touch" {
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", kudoAbs(a1))  printErr("kash: KUDO denied write (missing CAP_WRITE): " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        if kudoWriteOk(kudoAbs(a1)) == "0" { kudoAuditDeny("write", kudoAbs(a1))  printErr("kash: KUDO denied write: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        scTouch(kudoAbs(a1))
        emit ""
    }
    if w == "cp" {
        if kudoCapOk("read") == "0" { kudoAuditDeny("read-cap", kudoAbs(a1))  printErr("kash: KUDO denied read (missing CAP_READ): " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", kudoAbs(a2))  printErr("kash: KUDO denied write (missing CAP_WRITE): " + kudoAbs(a2) + "\n")  LASTRC = 1  emit "" }
        if kudoDenied(kudoAbs(a1)) == "1" { kudoAuditDeny("read", kudoAbs(a1))  printErr("kash: KUDO denied read: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        if kudoWriteOk(kudoAbs(a2)) == "0" { kudoAuditDeny("write", kudoAbs(a2))  printErr("kash: KUDO denied write: " + kudoAbs(a2) + "\n")  LASTRC = 1  emit "" }
        emit scCopy(kudoAbs(a1), kudoAbs(a2)) == "1" ? "" : "cp failed"
    }
    if w == "mv" {
        if kudoCapOk("read") == "0" { kudoAuditDeny("read-cap", kudoAbs(a1))  printErr("kash: KUDO denied read (missing CAP_READ): " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", kudoAbs(a2))  printErr("kash: KUDO denied write (missing CAP_WRITE): " + kudoAbs(a2) + "\n")  LASTRC = 1  emit "" }
        if kudoDenied(kudoAbs(a1)) == "1" { kudoAuditDeny("read", kudoAbs(a1))  printErr("kash: KUDO denied read: " + kudoAbs(a1) + "\n")  LASTRC = 1  emit "" }
        if kudoWriteOk(kudoAbs(a2)) == "0" { kudoAuditDeny("write", kudoAbs(a2))  printErr("kash: KUDO denied write: " + kudoAbs(a2) + "\n")  LASTRC = 1  emit "" }
        emit scMove(kudoAbs(a1), kudoAbs(a2)) == "1" ? "" : "mv failed"
    }
    if w == "rm" {
        let target = a1
        let rec = "0"
        if a1 == "-r" || a1 == "-rf" { rec = "1"  target = a2 }
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", kudoAbs(target))  printErr("kash: KUDO denied write (missing CAP_WRITE): " + kudoAbs(target) + "\n")  LASTRC = 1  emit "" }
        if kudoWriteOk(kudoAbs(target)) == "0" { kudoAuditDeny("write", kudoAbs(target))  printErr("kash: KUDO denied write: " + kudoAbs(target) + "\n")  LASTRC = 1  emit "" }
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
    if w == "sleep" { emit sysExec("sleep " + toInt(a1)) }
    if w == "true" { emit "" }
    if w == "false" { LASTRC = 1  emit "" }
    if w == "bg" {
        let jd = bgLaunch(rest)
        if jd == "" { emit "" }
        JOBN = JOBN + 1
        varSet("__job" + JOBN, jd)
        emit JOBN + ""
    }
    if w == "waitms" {
        // Timed wait on a bg job: polls completion in 50ms slices until
        // the deadline; returns job output, or "timeout" (rc=0) when the
        // deadline passes first — the job keeps running (no wake lost).
        if kudoCapOk("exec") == "0" { kudoAuditDeny("exec-cap", a1)  printErr("kash: KUDO denied exec (missing CAP_EXEC)\n")  LASTRC = 1  emit "" }
        let jd = varGet("__job" + a1)
        if jd == "" { printErr("kash: waitms: unknown job " + a1 + "\n")  LASTRC = 1  emit "" }
        let left = toInt(a2)
        while left > 0 && scAsyncDone(jd) == "0" {
            sysExec("sleep 0.05")
            left = left - 50
        }
        if scAsyncDone(jd) == "1" {
            let r = scAsyncResult(jd)
            LASTRC = toInt(getField(r, "rc"))
            emit trim(getField(r, "out"))
        }
        emit "timeout"
    }
    if w == "awaitchan" {
        // Async readiness wait on a channel: poll tryrecv every 50ms up
        // to the deadline; prints the message, or "timeout" (rc=0) when
        // the deadline passes with the channel still empty (nothing
        // consumed). Mirrors aWaitReadable semantics in the ELF runtime.
        if kudoCapOk("read") == "0" { kudoAuditDeny("read-cap", a1)  printErr("kash: KUDO denied read (missing CAP_READ): " + a1 + "\n")  LASTRC = 1  emit "" }
        let left = toInt(a2)
        let got = ""
        while left > 0 && got == "" {
            got = evalCommand("tryrecv " + a1)
            if got == "" {
                scRun("sleep 0.05")
                left = left - 50
            }
        }
        if got != "" { emit got }
        emit "timeout"
    }
    if w == "poll" {
        let jd = varGet("__job" + a1)
        if jd == "" { printErr("kash: poll: unknown job " + a1 + "\n")  LASTRC = 1  emit "" }
        let r = scAsyncResult(jd)
        emit getField(r, "done") == "1" ? "done" : "running"
    }
    if w == "wait" {
        let jd = varGet("__job" + a1)
        if jd == "" { printErr("kash: wait: unknown job " + a1 + "\n")  LASTRC = 1  emit "" }
        let r = scAsyncWait(jd)
        LASTRC = toInt(getField(r, "rc"))
        emit trim(getField(r, "out"))
    }
    if w == "waitall" {
        let out = ""
        let i = 1
        while i <= JOBN {
            let jd = varGet("__job" + i)
            if jd != "" {
                let r = scAsyncWait(jd)
                LASTRC = toInt(getField(r, "rc"))
                let o = trim(getField(r, "out"))
                if o != "" {
                    if out != "" { out = out + "\n" }
                    out = out + o
                }
            }
            i = i + 1
        }
        varSet("__poolactive", "0")
        emit out
    }
    if w == "chan" {
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", a1)  printErr("kash: KUDO denied write (missing CAP_WRITE): " + a1 + "\n")  LASTRC = 1  emit "" }
        if chanDirFail(a1) == "1" { printErr("kash: KUDO denied channel name: " + a1 + "\n")  LASTRC = 1  emit "" }
        scMkdirp(chanDir(a1))
        emit "ok"
    }
    if w == "send" {
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", a1)  printErr("kash: KUDO denied write (missing CAP_WRITE): " + a1 + "\n")  LASTRC = 1  emit "" }
        if chanDirFail(a1) == "1" { printErr("kash: KUDO denied channel name: " + a1 + "\n")  LASTRC = 1  emit "" }
        let dir = chanDir(a1)
        if scIsDir(dir) == "0" { scMkdirp(dir) }
        let msg = kRest(rest)
        let out = shellOnce("cd " + _scQ(dir) + " && mkdir lock 2>/dev/null || exit 9; n=0; [ -f seq ] && IFS= read -r n < seq; c=0; [ -f count ] && IFS= read -r c < count; if [ $c -ge 1024 ]; then rmdir lock; echo FULL; exit 0; fi; printf %s " + _scQ(msg) + " > m$(printf %06d $n).txt; echo $((n+1)) > seq; echo $((c+1)) > count; rmdir lock; echo $((c+1))")
        if out == "" { printErr("kash: channel lock timeout: " + a1 + "\n")  LASTRC = 1  emit "" }
        if out == "FULL" { printErr("kash: channel full (cap 1024): " + a1 + "\n")  LASTRC = 1  emit "" }
        emit out
    }
    if w == "recv" {
        if kudoCapOk("read") == "0" { kudoAuditDeny("read-cap", a1)  printErr("kash: KUDO denied read (missing CAP_READ): " + a1 + "\n")  LASTRC = 1  emit "" }
        if chanDirFail(a1) == "1" { printErr("kash: KUDO denied channel name: " + a1 + "\n")  LASTRC = 1  emit "" }
        let dir = chanDir(a1)
        if scIsDir(dir) == "0" { scMkdirp(dir) }
        let out = shellOnce("cd " + _scQ(dir) + " && mkdir lock 2>/dev/null || exit 9; f=; for x in m*.txt; do [ -f \"$x\" ] && { f=$x; break; }; done; if [ -z \"$f\" ]; then rmdir lock; echo __KASH_EMPTY__; exit 0; fi; IFS= read -r line < \"$f\"; printf %s \"$line\"; rm -f \"$f\"; c=0; [ -f count ] && IFS= read -r c < count; if [ $c -gt 0 ]; then echo $((c-1)) > count; fi; rmdir lock")
        if out == "" { printErr("kash: channel lock timeout: " + a1 + "\n")  LASTRC = 1  emit "" }
        if out == "__KASH_EMPTY__" { printErr("kash: recv would block (empty channel): " + a1 + "\n")  LASTRC = 1  emit "" }
        emit out
    }
    if w == "trysend" {
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", a1)  printErr("kash: KUDO denied write (missing CAP_WRITE): " + a1 + "\n")  LASTRC = 1  emit "" }
        if chanDirFail(a1) == "1" { printErr("kash: KUDO denied channel name: " + a1 + "\n")  LASTRC = 1  emit "" }
        let dir = chanDir(a1)
        if scIsDir(dir) == "0" { scMkdirp(dir) }
        let msg = kRest(rest)
        let out = shellOnce("cd " + _scQ(dir) + " && mkdir lock 2>/dev/null || exit 9; n=0; [ -f seq ] && IFS= read -r n < seq; c=0; [ -f count ] && IFS= read -r c < count; if [ $c -ge 1024 ]; then rmdir lock; echo FULL; exit 0; fi; printf %s " + _scQ(msg) + " > m$(printf %06d $n).txt; echo $((n+1)) > seq; echo $((c+1)) > count; rmdir lock; echo $((c+1))")
        if out == "" { printErr("kash: channel lock timeout: " + a1 + "\n")  LASTRC = 1  emit "" }
        if out == "FULL" { emit "0" }
        emit out
    }
    if w == "tryrecv" {
        if kudoCapOk("read") == "0" { kudoAuditDeny("read-cap", a1)  printErr("kash: KUDO denied read (missing CAP_READ): " + a1 + "\n")  LASTRC = 1  emit "" }
        if chanDirFail(a1) == "1" { printErr("kash: KUDO denied channel name: " + a1 + "\n")  LASTRC = 1  emit "" }
        let dir = chanDir(a1)
        if scIsDir(dir) == "0" { scMkdirp(dir) }
        let out = shellOnce("cd " + _scQ(dir) + " && mkdir lock 2>/dev/null || exit 9; f=; for x in m*.txt; do [ -f \"$x\" ] && { f=$x; break; }; done; if [ -z \"$f\" ]; then rmdir lock; echo __KASH_EMPTY__; exit 0; fi; IFS= read -r line < \"$f\"; printf %s \"$line\"; rm -f \"$f\"; c=0; [ -f count ] && IFS= read -r c < count; if [ $c -gt 0 ]; then echo $((c-1)) > count; fi; rmdir lock")
        if out == "" { printErr("kash: channel lock timeout: " + a1 + "\n")  LASTRC = 1  emit "" }
        if out == "__KASH_EMPTY__" { emit "" }
        emit out
    }
    if w == "incr" || w == "decr" {
        let delta = a2 == "" ? 1 : toInt(a2)
        if w == "decr" { delta = 0 - delta }
        let nv = toInt(varGet(a1)) + delta
        varSet(a1, nv + "")
        emit nv + ""
    }
    if w == "cas" {
        let a3 = kWordAt(words, 2)
        if varGet(a1) == a2 { varSet(a1, a3)  emit "1" }
        emit "0"
    }
    if w == "aincr" {
        // Cross-process atomic counter: read-modify-write under an atomic
        // mkdir lock in TMPDIR, so concurrent aincr calls never lose updates.
        if kudoCapOk("write") == "0" { kudoAuditDeny("write-cap", a1)  printErr("kash: KUDO denied write (missing CAP_WRITE): " + a1 + "\n")  LASTRC = 1  emit "" }
        if chanDirFail(a1) == "1" { printErr("kash: KUDO denied counter name: " + a1 + "\n")  LASTRC = 1  emit "" }
        let delta = a2 == "" ? 1 : toInt(a2)
        let file = "kash-atomic-" + a1 + ".txt"
        let out = shellOnce("cd " + _scQ(scTmpDir()) + " && mkdir " + file + ".lock 2>/dev/null || exit 9; cur=0; [ -f " + file + " ] && IFS= read -r cur < " + file + "; nv=$((cur + " + delta + ")); printf %s $nv > " + file + "; rmdir " + file + ".lock; echo $nv")
        if out == "" { printErr("kash: atomic lock timeout: " + a1 + "\n")  LASTRC = 1  emit "" }
        emit out
    }
    if w == "pool" {
        varSet("__pooln", a1)
        if toInt(a1) <= 0 { varSet("__pooln", "0") }
        emit a1
    }
    if w == "spawn" {
        // Real parallel execution (OS job via bgLaunch, same KUDO scan).
        // On Kryptos-compiled programs the equivalent surface is the
        // backend threadSpawn/threadJoin (elf.k Slice 1); spawn tasks are
        // shell commands, so both hosts run the same script unchanged.
        let pn = toInt(varGet("__pooln"))
        let act = toInt(varGet("__poolactive"))
        while pn > 0 && act >= pn {
            taskDrainOldest()
            act = toInt(varGet("__poolactive"))
        }
        let jd = bgLaunch(rest)
        if jd == "" { emit "" }
        varSet("__poolactive", act + 1 + "")
        TASKN = TASKN + 1
        varSet("__taskjob" + TASKN, jd)
        let q = varGet("__tasks")
        varSet("__tasks", q == "" ? TASKN + "" : q + US + TASKN)
        emit TASKN + ""
    }
    if w == "yield" {
        emit taskDrainOldest()
    }
    if w == "join" {
        let jd = varGet("__taskjob" + a1)
        if jd == "" { printErr("kash: join: unknown task " + a1 + "\n")  LASTRC = 1  emit "" }
        qRemove("__tasks", a1)
        varSet("__taskjob" + a1, "")
        let pact = toInt(varGet("__poolactive"))
        if pact > 0 { varSet("__poolactive", pact - 1 + "") }
        let r = scAsyncWait(jd)
        LASTRC = toInt(getField(r, "rc"))
        emit trim(getField(r, "out"))
    }
    if w == "tasks" {
        let q = varGet("__tasks")
        let out = ""
        let i = 0
        while i < len(q) {
            out = out + (q[i] == US ? "," : q[i])
            i = i + 1
        }
        emit out
    }
    if w == "ll" { emit sysExec("ls -la " + _scQ(a1 == "" ? KWD : kudoAbs(a1))) }
    if w == "l" { emit sysExec("ls -CF " + _scQ(a1 == "" ? KWD : kudoAbs(a1))) }
    if w == "gc" { emit sysExec("git checkout " + rest) }
    if w == "j" {
        let out = ""
        let i = 1
        while i <= JOBN {
            let jd = varGet("__job" + i)
            if jd != "" {
                let r = scAsyncResult(jd)
                if out != "" { out = out + "\n" }
                out = out + "[" + i + "] " + getField(r, "done") + " " + jd
            }
            i = i + 1
        }
        emit out
    }
    if w == "h" {
        let out = ""
        let n = toInt(kWordCount2(HISTORY))
        elemsReset(HISTORY)
        let idx = 1
        while CURDONE == "0" {
            elemsNext()
            if CURELEM != "" {
                if out != "" { out = out + "\n" }
                out = out + idx + "  " + CURELEM
                idx = idx + 1
            }
        }
        emit out
    }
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
            let wasEsc2 = esc
            if esc == "1" { esc = "0" }
            if wasEsc2 == "0" && ch == "\\" && inStr == "1" { esc = "1" }
            if wasEsc2 == "0" && ch == "\"" { inStr = inStr == "1" ? "0" : "1" }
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

func lastHistLine() {
    let at = 0
    let i = len(HISTORY) - 1
    while i >= 0 {
        if HISTORY[i] == RS { at = i + 1 }
        if at > 0 { i = 0 - 1 }
        if at == 0 { i = i - 1 }
    }
    emit substring(HISTORY, at, len(HISTORY))
}

func evalLine(raw) {
    let line = trim(raw)
    if line == "" { emit "0" }
    if HISTORY == "" { HISTORY = line }
    if HISTORY != "" && lastHistLine() != line { HISTORY = HISTORY + RS + line }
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
        if isCommand(kFirstWord(first)) == "1" && kudoCapOk("exec") == "0" {
            kudoAuditDeny("exec-cap", kFirstWord(first))
            printErr("kash: KUDO denied pipe (missing CAP_EXEC)\n")
            LASTRC = 1
            emit "0"
        }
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
    // Capability resolution (launcher-granted, like kernel ctx caps):
    // 1) $KASH_CAPS if set ("none" denies everything), else
    // 2) policy file ~/.config/kash/caps if present, else
    // 3) ambient terminal grant read,write,exec.
    KASH_CAPS = scEnvOr("KASH_CAPS", "")
    if KASH_CAPS == "" {
        let pol = trim(scReadTextOr(scHome() + "/.config/kash/caps", ""))
        if pol != "" { KASH_CAPS = pol }
    }
    if KASH_CAPS == "" { KASH_CAPS = "read,write,exec" }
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

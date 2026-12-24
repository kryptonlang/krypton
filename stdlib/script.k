// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// stdlib/script.k — native scripting surface for KryptScript (Linux + macOS).
//
// Bash-grade ergonomics on verified native primitives only (arg/environ/
// exec/readLine/readFile/writeFile/printErr builtins + k:args/k:sh/k:fsx/
// k:path). Exercised via `kr` on the Linux AArch64 seed→ELF pipeline
// (and x86_64 under QEMU) and on macOS arm64 (seed→Mach-O). Platform
// differences (GNU vs BSD userland) are handled inside the helpers that
// shell out (`date`, `sha256sum`/`shasum`).
//
// Boolean helpers return "1"/"0" strings, matching k:fsx/k:sh conventions:
//
//   import "k:script"
//   if scFlag("force") == "1" { ... }
//   let out = scMustRun("make -C sub")          // dies on failure
//   if scRunOk("test -d /etc") == "1" { ... }
//   scWriteText("/tmp/x.txt", "hello\n")
//   let all = scStdinAll()                      // whole stdin via cat
//   scDie("missing required --name")            // stderr + exit 1
//
// Known limits (inherited from the primitives, documented honestly):
//   - `exec` returns stdout only; scMustRun recovers the exit code with a
//     trailing marker echo in the same shell invocation.
//   - A set-but-empty environment variable reads like an unset one
//     (environ() returns "").
//   - scStdinLine() cannot distinguish an empty line from EOF; use
//     scStdinAll() when the distinction matters.

module script

import "k:args"
import "k:sh"
import "k:fsx"
import "k:path"
import "k:json_parse"
import "k:json_emit"
import "k:csv"
import "k:base64"
import "k:datetime"

// ── internal ──────────────────────────────────────────────────────────

func _scChomp(s) {
    let lo = 0
    let hi = len(s)
    while lo < hi {
        let c = toInt(charCode(s[lo]))
        if c == 32 || c == 9 || c == 10 || c == 13 { lo += 1 } else { break }
    }
    while hi > lo {
        let c = toInt(charCode(s[hi - 1]))
        if c == 32 || c == 9 || c == 10 || c == 13 { hi -= 1 } else { break }
    }
    emit substring(s, lo, hi)
}

func _scStartsWith(s, pfx) {
    if len(s) < len(pfx) { emit 0 }
    if substring(s, 0, len(pfx)) == pfx { emit 1 }
    emit 0
}

func _scLastIndexOf(s, needle) {
    let n = len(needle)
    let i = len(s) - n
    while i >= 0 {
        if substring(s, i, i + n) == needle { emit i }
        i -= 1
    }
    emit 0 - 1
}

func _scIsWindows() {
    if environ("OS") == "Windows_NT" { emit "1" }
    emit "0"
}

func _scWinPath(p) { emit replace(p, "/", fromCharCode(92)) }
func _scWQ(p) { emit "\"" + _scWinPath(p) + "\"" }

func _scWinToken() {
    let t = _scChomp(exec("echo %TIME%_%RANDOM%"))
    t = replace(t, ":", "_")
    t = replace(t, ".", "_")
    t = replace(t, " ", "_")
    if t == "" { t = "t" }
    emit t
}

func _scWinPrintf(seg) {
    let SQ = fromCharCode(39)
    let DQ = fromCharCode(34)
    let BS = fromCharCode(92)
    let rest = substring(seg, 7, len(seg))
    let i = 0
    while i < len(rest) && (rest[i] == " " || charCode(rest[i]) == 9) { i += 1 }
    rest = substring(rest, i, len(rest))
    let fmt = rest
    if len(rest) >= 2 {
        let q0 = rest[0]
        if q0 == SQ || q0 == DQ {
            let j = len(rest) - 1
            while j > 0 {
                if rest[j] == q0 { break }
                j -= 1
            }
            if j > 0 { fmt = substring(rest, 1, j) }
        } else {
            let sp = indexOf(rest, " ")
            if sp >= 0 { fmt = substring(rest, 0, sp) }
        }
    }
    let sb = sbNew()
    let k = 0
    while k < len(fmt) {
        let c = fmt[k]
        if c == BS && k + 1 < len(fmt) {
            let n = fmt[k + 1]
            if n == "n" { sb = sbAppend(sb, fromCharCode(10)) }
            else if n == "t" { sb = sbAppend(sb, fromCharCode(9)) }
            else if n == "r" { sb = sbAppend(sb, fromCharCode(13)) }
            else { sb = sbAppend(sb, n) }
            k += 2
        } else {
            sb = sbAppend(sb, c)
            k += 1
        }
    }
    let text = sbToString(sb)
    let NL = fromCharCode(10)
    let CRLF = fromCharCode(13) + fromCharCode(10)
    let out = ""
    let start = 0
    let m = 0
    while m < len(text) {
        if text[m] == NL {
            let chunk = substring(text, start, m)
            if out != "" { out = out + CRLF }
            out = out + "echo(" + chunk
            start = m + 1
        }
        m += 1
    }
    let chunk = substring(text, start, len(text))
    if chunk != "" {
        if out != "" { out = out + CRLF }
        let safe = replace(chunk, fromCharCode(39), fromCharCode(39) + fromCharCode(39))
        out = out + "powershell -NoProfile -Command \"[Console]::Out.Write('" + safe + "')\""
    }
    if out == "" { out = "rem" }
    emit out
}

func _scWinTranslateSeg(seg) {
    let s = _scChomp(seg)
    if s == "" { emit "" }
    if startsWith(s, "printf ") { emit _scWinPrintf(s) }
    if s == "printf" { emit "<nul set /p \"=\"" }
    if startsWith(s, "printenv ") {
        let nm = _scChomp(substring(s, 9, len(s)))
        emit "echo %" + nm + "%"
    }
    if s == "exit" { emit "exit /b" }
    if startsWith(s, "exit ") {
        let code = _scChomp(substring(s, 4, len(s)))
        emit "exit /b " + code
    }
    if startsWith(s, "kill ") {
        let pid = _scChomp(substring(s, 5, len(s)))
        emit "taskkill /PID " + pid + " /F >nul 2>&1"
    }
    emit s
}

func _scWinSplitSemi(cmd) {
    let SQ = fromCharCode(39)
    let DQ = fromCharCode(34)
    let out = sbNew()
    let q = ""
    let i = 0
    while i < len(cmd) {
        let c = cmd[i]
        if q == "" {
            if c == DQ || c == SQ { q = c  out = sbAppend(out, c) }
            else if c == ";" { out = sbAppend(out, fromCharCode(10)) }
            else { out = sbAppend(out, c) }
        } else {
            out = sbAppend(out, c)
            if c == q { q = "" }
        }
        i += 1
    }
    emit sbToString(out)
}

func _scWinTranslate(cmd) {
    let CRLF = fromCharCode(13) + fromCharCode(10)
    let segs = _scWinSplitSemi(cmd)
    let out = sbNew()
    let i = 0
    let n = lineCount(segs)
    while i < n {
        let line = _scWinTranslateSeg(getLine(segs, i))
        if line != "" {
            if len(sbToString(out)) > 0 { out = sbAppend(out, CRLF) }
            out = sbAppend(out, line)
        }
        i += 1
    }
    emit sbToString(out)
}

func _scWinRunRaw(envLine, cmd) {
    let CRLF = fromCharCode(13) + fromCharCode(10)
    let BS = fromCharCode(92)
    let tmpd = environ("TEMP")
    if tmpd == "" { tmpd = scTmpDir() }
    let wdir = _scWinPath(tmpd)
    let innerPath = tmpd + "/kr_ksrun_inner.cmd"
    let outerPath = tmpd + "/kr_ksrun_outer.cmd"
    let inner = "@echo off" + CRLF
    if envLine != "" { inner = inner + envLine + CRLF }
    inner = inner + _scWinTranslate(cmd) + CRLF
    writeFile(innerPath, inner)
    let outer = "@echo off" + CRLF + "call \"" + wdir + BS + "kr_ksrun_inner.cmd\"" + CRLF + "@echo __KR_RC__=%ERRORLEVEL%" + CRLF
    writeFile(outerPath, outer)
    let raw = exec("call \"" + wdir + BS + "kr_ksrun_outer.cmd\"")
    let res = structNew()
    let marker = "__KR_RC__="
    let at = _scLastIndexOf(raw, marker)
    if at >= 0 {
        res = setField(res, "out", substring(raw, 0, at))
        res = setField(res, "rcText", _scChomp(substring(raw, at + len(marker), len(raw))))
    } else {
        res = setField(res, "out", raw)
        res = setField(res, "rcText", "")
    }
    emit res
}

// ── arguments (bare names: scFlag("force") matches "--force" or "-force") ──

func scFlag(name) {
    if _scStartsWith(name, "-") == 1 { emit hasFlag(name) }
    if hasFlag("--" + name) == "1" { emit "1" }
    emit hasFlag("-" + name)
}

func scOpt(name, dflt) {
    if _scStartsWith(name, "-") == 1 { emit optValue(name, dflt) }
    let v = optValue("--" + name, "")
    if v != "" { emit v }
    let v2 = optValue("-" + name, "")
    if v2 != "" { emit v2 }
    emit optValue(name, dflt)
}

func scPos(k) { emit positional(k) }
func scNPos() { emit countPositional() }
func scAllArgs() { emit allArgs() }
func scHasArg(i) {
    if toInt(i) >= 0 && toInt(i) < argCount() { emit "1" }
    emit "0"
}

// ── environment (native environ builtin; no fork) ─────────────────────

func scEnv(name) { emit environ(name) }

func scEnvOr(name, dflt) {
    let v = environ(name)
    if v == "" { emit dflt }
    emit v
}

func scHasEnv(name) {
    if environ(name) != "" { emit "1" }
    emit "0"
}

func scHome() { emit scEnvOr("HOME", "") }
func scTmpDir() { emit scEnvOr("TMPDIR", "/tmp") }

// ── processes (exec builtin via k:sh patterns) ────────────────────────

func scRun(cmd) { emit shRaw(cmd) }
func scRunTrim(cmd) { emit sh(cmd) }
func scRunOk(cmd) { emit shOk(cmd) }
func scWhich(name) { emit which(name) }
func scHasCmd(name) { emit has(name) }
func scRunLines(cmd) { emit shLines(cmd) }

// _scRunMarked(cmd): single shell invocation; returns struct
// { out, rcText } by splitting off the trailing "__KR_RC__=<n>" marker
// line echoed after the command (no re-execution). Limitation: a command
// whose stdout contains the marker text itself will be split at its last
// occurrence — acceptable for scripting use, same as the scMustRun v1.
func _scRunMarked(cmd) {
    if _scIsWindows() == "1" { emit _scWinRunRaw("", cmd) }
    let marker = "__KR_RC__="
    let raw = exec("( " + cmd + " ); echo " + marker + "$?")
    let res = structNew()
    let at = _scLastIndexOf(raw, marker)
    if at >= 0 {
        res = setField(res, "out", substring(raw, 0, at))
        res = setField(res, "rcText", _scChomp(substring(raw, at + len(marker), len(raw))))
    } else {
        res = setField(res, "out", raw)
        res = setField(res, "rcText", "")
    }
    emit res
}

// scMustRun(cmd): run cmd, return its stdout verbatim; on non-zero exit,
// print the command to stderr and exit(1).
func scMustRun(cmd) {
    let r = _scRunMarked(cmd)
    let rcText = getField(r, "rcText")
    if rcText != "" && rcText != "0" {
        printErr("[scMustRun] command failed (rc=" + rcText + "): " + cmd)
        exit(1)
    }
    emit getField(r, "out")
}

// scRunResult(cmd): Python subprocess.run analogue in one execution.
// Returns struct { out (raw stdout), rc (int exit code, -1 if unknown),
// ok ("1"/"0") }.
func scRunResult(cmd) {
    let r = _scRunMarked(cmd)
    let res = structNew()
    let rcText = getField(r, "rcText")
    res = setField(res, "out", getField(r, "out"))
    res = setField(res, "rc", -1)
    res = setField(res, "ok", "0")
    if rcText != "" {
        res = setField(res, "rc", toInt(rcText))
        if rcText == "0" { res = setField(res, "ok", "1") }
    }
    emit res
}

// scMustRunTrim(cmd): scMustRun with surrounding whitespace trimmed.
func scMustRunTrim(cmd) { emit _scChomp(scMustRun(cmd)) }

// ── output / failure ──────────────────────────────────────────────────

func scEprint(msg) { printErr(msg)  emit "" }
func scWarn(msg) { printErr("[warn] " + msg)  emit "" }
func scInfo(msg) { print(msg)  emit "" }

func scDie(msg) {
    printErr(msg)
    exit(1)
    emit ""
}

func scDieCode(msg, code) {
    printErr(msg)
    exit(code)
    emit ""
}

// ── stdin ─────────────────────────────────────────────────────────────

func scStdinLine() { emit readLine() }
func scStdinAll() { emit exec("cat") }

// ── files (direct builtins for content; k:fsx for metadata) ───────────

func scReadText(path) { emit readFile(path) }

func scReadTextOr(path, dflt) {
    if exists(path) == "0" { emit dflt }
    emit readFile(path)
}

func _scEnsureParent(path) {
    let dir = parentDir(path)
    if dir != "" && dir != "." && exists(dir) == "0" { mkdirp(dir) }
    emit ""
}

func scWriteText(path, content) {
    _scEnsureParent(path)
    writeFile(path, content)
    emit ""
}

func scAppendText(path, content) {
    _scEnsureParent(path)
    if exists(path) == "1" {
        writeFile(path, readFile(path) + content)
    } else {
        writeFile(path, content)
    }
    emit ""
}

func scExists(p) { emit exists(p) }
func scIsDir(p) { emit isDir(p) }
func scIsFile(p) { emit isFile(p) }
func scListDir(p) { emit listDir(p) }
func scGlob(pattern) { emit glob(pattern) }
func scMkdirp(p) { mkdirp(p)  emit "" }
func scTouch(p) { touch(p)  emit "" }

// ── paths / cwd / time / misc ─────────────────────────────────────────

func scJoin(a, b) { emit pathJoin(a, b) }
func scBase(p) { emit basename(p) }
func scDir(p) { emit parentDir(p) }
func scExt(p) { emit extension(p) }

func scCwd() {
    if _scIsWindows() == "1" { emit _scChomp(exec("cd")) }
    emit sh("pwd")
}

func scNowEpoch() {
    if _scIsWindows() == "1" {
        let t = trim(timestamp())
        if t != "" { emit t }
        emit dtNowEpoch()
    }
    emit sh("date +%s")
}
func scNowMs() {
    if _scIsWindows() == "1" {
        let i = 0
        while i < 4 {
            let s1 = toInt(timestamp())
            let t = _scChomp(exec("echo %TIME%"))
            let s2 = toInt(timestamp())
            if s1 > 0 && s1 == s2 {
                let dot = indexOf(t, ".")
                let cs = 0
                if dot >= 0 { cs = toInt(substring(t, dot + 1, len(t))) }
                if cs >= 0 && cs < 100 { emit "" + (s1 * 1000 + cs * 10) }
                emit "" + (s1 * 1000)
            }
            i += 1
        }
        let v = trim(exec("powershell -NoProfile -Command \"[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()\""))
        if v != "" { emit v }
        emit "" + (toInt(dtNowEpoch()) * 1000)
    }
    // Portable epoch milliseconds: GNU date expands %3N, BSD/macOS date
    // leaves a literal "3N" suffix. Detect that, then fall back to perl
    // Time::HiRes (stock on macOS, common on Linux), then seconds*1000.
    let d = sh("d=$(date +%s%3N); case $d in *N*) d=$(perl -MTime::HiRes -e 'printf \"%d\", Time::HiRes::time()*1000' 2>/dev/null || date +%s000);; esac; printf %s $d")
    emit d
}

func scSleepMs(ms) {
    sleepUs(0, toInt(ms) * 1000)
    emit ""
}

func scTmpFile(prefix) {
    if _scIsWindows() == "1" { emit scTmpDir() + "/" + prefix + _scWinToken() }
    emit sh("mktemp " + scTmpDir() + "/" + prefix + "XXXXXX")
}

// ── quoting (safer than fsx._q: escapes \ " $ ` inside double quotes) ──

func _scQ(s) {
    let sb = sbNew()
    sb = sbAppend(sb, "\"")
    let i = 0
    while i < len(s) {
        let c = s[i]
        if c == "\\" { sb = sbAppend(sb, "\\\\") }
        else if c == "\"" { sb = sbAppend(sb, "\\\"") }
        else if c == "$" { sb = sbAppend(sb, "\\$") }
        else if c == "`" { sb = sbAppend(sb, "\\`") }
        else { sb = sbAppend(sb, c) }
        i += 1
    }
    sb = sbAppend(sb, "\"")
    emit sbToString(sb)
}

// ── input prompt (bash read -p analogue; prompt has no trailing newline) ──

func scInput(prompt) {
    exec("printf '%s' " + _scQ(prompt))
    emit readLine()
}

// ── shutil / walk (exec coreutils with _scQ quoting) ──────────────────

func scCopy(src, dst) {
    if _scIsWindows() == "1" {
        cp(src, dst)
        if exists(dst) == "1" { emit "1" }
        emit "0"
    }
    emit scRunOk("cp " + _scQ(src) + " " + _scQ(dst))
}
func scMove(src, dst) {
    if _scIsWindows() == "1" {
        mv(src, dst)
        if exists(dst) == "1" { emit "1" }
        emit "0"
    }
    emit scRunOk("mv " + _scQ(src) + " " + _scQ(dst))
}
func scRemove(p) {
    if _scIsWindows() == "1" {
        rmrf(p)
        if exists(p) == "0" { emit "1" }
        emit "0"
    }
    emit scRunOk("rm -rf " + _scQ(p))
}
func scRemoveFile(p) {
    if _scIsWindows() == "1" {
        rm(p)
        if exists(p) == "0" { emit "1" }
        emit "0"
    }
    emit scRunOk("rm -f " + _scQ(p))
}

func scWalk(dir) {
    if _scIsWindows() == "1" {
        emit replace(exec("dir /b /s /a-d " + _scQ(_scWinPath(dir)) + " 2>nul"), fromCharCode(13), "")
    }
    emit scRun("find " + _scQ(dir) + " -type f 2>/dev/null")
}
func scWalkDirs(dir) {
    if _scIsWindows() == "1" {
        emit replace(exec("dir /b /s /ad " + _scQ(_scWinPath(dir)) + " 2>nul"), fromCharCode(13), "")
    }
    emit scRun("find " + _scQ(dir) + " -type d 2>/dev/null")
}

// ── random / time ─────────────────────────────────────────────────────

func scRandInt(n) {
    if toInt(n) <= 0 { emit 0 }
    if _scIsWindows() == "1" {
        let v = toInt(_scChomp(exec("echo %RANDOM%"))) % toInt(n)
        if v < 0 { v = 0 - v }
        emit v
    }
    let v = toInt(_scChomp(exec("od -An -tu2 -N2 /dev/urandom")))
    emit v % toInt(n)
}

func scRandRange(a, b) {
    let lo = toInt(a)
    let hi = toInt(b)
    if hi < lo { let t = lo  lo = hi  hi = t }
    emit lo + scRandInt(hi - lo + 1)
}

func scNowIso() {
    if _scIsWindows() == "1" { emit dtIsoFromEpoch(scNowEpoch()) }
    emit sh("date -u +%Y-%m-%dT%H:%M:%SZ")
}

// ── hashing (sha256sum, else shasum -a 256; k:hashlib is Windows-bound) ──

func _scIsHexChar(c) {
    let v = toInt(charCode(c))
    if v >= 48 && v <= 57 { emit "1" }
    if v >= 97 && v <= 102 { emit "1" }
    if v >= 65 && v <= 70 { emit "1" }
    emit "0"
}
func _scIsHex(s) {
    let i = 0
    while i < len(s) {
        if _scIsHexChar(s[i]) == "0" { emit "0" }
        i += 1
    }
    emit "1"
}
func scSha256File(path) {
    if _scIsWindows() == "1" {
        let out = exec("certutil -hashfile " + _scWQ(path) + " SHA256 2>nul")
        let n = lineCount(out)
        let i = 0
        while i < n {
            let l = _scChomp(getLine(out, i))
            if len(l) == 64 && _scIsHex(l) == "1" { emit l }
            i += 1
        }
        if exists(path) == "1" && len(readFile(path)) == 0 { emit "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" }
        let sq = fromCharCode(39)
        let wp = replace(_scWinPath(path), sq, sq + sq)
        let h = trim(exec("powershell -NoProfile -Command \"(Get-FileHash -Algorithm SHA256 -LiteralPath '" + wp + "').Hash.ToLower()\""))
        if len(h) == 64 && _scIsHex(h) == "1" { emit h }
        emit ""
    }
    // sha256sum is GNU coreutils (stock on Linux, absent on older macOS
    // where `shasum -a 256` ships by default). Identical output format.
    let out = sh("sha256sum " + _scQ(path) + " 2>/dev/null || shasum -a 256 " + _scQ(path))
    let sp = __scFirstSpace(out)
    if sp > 0 { emit substring(out, 0, sp) }
    emit out
}

func __scFirstSpace(s) {
    let i = 0
    while i < len(s) {
        if s[i] == " " { emit i }
        i += 1
    }
    emit 0 - 1
}

func scSha256Text(text) {
    let p = scTmpFile("krsha-")
    scWriteText(p, text)
    let h = scSha256File(p)
    scRemoveFile(p)
    emit h
}

// ── JSON (k:json_parse flat dot-path maps + k:json_emit builders) ─────
// Values are looked up by dot path: scJsonGet(m, "user.addresses.0.city").
// Types: scJsonType -> "s"/"n"/"b"/"z"/"arr"/"obj"/"" (missing).

func scJsonParse(text) { emit jpParse(text) }
func scJsonParseFile(path) { emit jpParse(readFile(path)) }
func scJsonGet(map, path) { emit jpGet(map, path) }
func scJsonHas(map, path) { emit jpHas(map, path) }
func scJsonType(map, path) { emit jpTypeOf(map, path) }
func scJsonArrLen(map, path) { emit jpArrLen(map, path) }
func scJsonStr(s) { emit jeStr(s) }
func scJsonNum(n) { emit jeNum(n) }
func scJsonBool(b) { emit jeBool(b) }
func scJsonNull() { emit jeNull() }
func scJsonObj2(k1, v1, k2, v2) { emit jeObj2(k1, v1, k2, v2) }
func scJsonObj3(k1, v1, k2, v2, k3, v3) { emit jeObj3(k1, v1, k2, v2, k3, v3) }
func scJsonArr(itemsCsv) {
    // itemsCsv: comma-separated already-encoded JSON fragments.
    let n = count(itemsCsv)
    if n == 0 { emit "[]" }
    if n == 1 { emit "[" + split(itemsCsv, 0) + "]" }
    if n == 2 { emit "[" + split(itemsCsv, 0) + "," + split(itemsCsv, 1) + "]" }
    if n == 3 { emit "[" + split(itemsCsv, 0) + "," + split(itemsCsv, 1) + "," + split(itemsCsv, 2) + "]" }
    emit "[" + itemsCsv + "]"
}

// ── CSV file convenience (k:csv operates on in-memory text) ────────────

func scCsvRowsFile(path) { emit rowCount(readFile(path)) }
func scCsvCellFile(path, row, col) { emit getCell(readFile(path), row, col) }

// ── typed option + template ───────────────────────────────────────────

func scOptInt(name, dflt) {
    let v = scOpt(name, "")
    if v == "" { emit toInt(dflt) }
    emit toInt(v)
}

// scTemplate(tpl, keysCsv, valuesCsv): replace "{key}" placeholders from
// parallel comma-separated key/value lists (runtime f-string analogue).
// Values containing commas cannot be represented — keep values simple.
func scTemplate(tpl, keysCsv, valuesCsv) {
    let out = tpl
    let n = count(keysCsv)
    if n == 0 { emit out }
    let i = 0
    while i < n {
        out = replace(out, "{" + split(keysCsv, i) + "}", split(valuesCsv, i))
        i += 1
    }
    emit out
}

// ── verified math (do NOT delegate to min/max/abs/sqrt builtins: on the
// 2.5.0 macOS build probed for this module they return the second
// argument / identity; these use integer comparisons only) ─────────────

func scMin(a, b) {
    if toInt(a) < toInt(b) { emit toInt(a) }
    emit toInt(b)
}

func scMax(a, b) {
    if toInt(a) > toInt(b) { emit toInt(a) }
    emit toInt(b)
}

func scAbsInt(n) {
    let v = toInt(n)
    if v < 0 { emit 0 - v }
    emit v
}

func scClamp(v, lo, hi) {
    emit scMin(scMax(v, lo), hi)
}

// Integer floor square root (Newton). scIsqrt(17) == 4, scIsqrt(0) == 0.
func scIsqrt(n) {
    let v = toInt(n)
    if v <= 0 { emit 0 }
    let x = v
    let y = (x + 1) / 2
    while y < x {
        x = y
        y = (x + v / x) / 2
    }
    emit x
}

// ── environment for a child command ───────────────────────────────────
// No setenv builtin exists, so a script cannot change its own process
// environment. scEnvRun sets NAME=value for one child shell command and
// returns its stdout trimmed: scEnvRun("TZ", "UTC", "date +%H").

func _scValidEnvName(name) {
    if len(name) == 0 { emit "0" }
    let i = 0
    while i < len(name) {
        let c = toInt(charCode(name[i]))
        let okc = (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || (i > 0 && c >= 48 && c <= 57)
        if okc == 0 { emit "0" }
        i += 1
    }
    emit "1"
}

func scEnvRun(name, value, cmd) {
    if _scValidEnvName(name) == "0" { emit "" }
    if _scIsWindows() == "1" {
        let r = _scWinRunRaw("set \"" + name + "=" + value + "\"", cmd)
        emit _scChomp(getField(r, "out"))
    }
    emit _scChomp(exec(name + "=" + _scQ(value) + " " + cmd))
}

// scSetEnv(name, value) — set an environment variable for this process
// and its children. Returns "1" on success, "" on invalid name.
func scSetEnv(name, value) {
    if _scValidEnvName(name) == "0" { emit "" }
    setenv(name, value)
    emit "1"
}

// ── dates ─────────────────────────────────────────────────────────────
// scDateOfEpoch(epochSeconds) -> "YYYY-MM-DDTHH:MM:SSZ" (UTC, macOS date).

func scDateOfEpoch(epochSeconds) {
    if _scIsWindows() == "1" { emit dtIsoFromEpoch(epochSeconds) }
    emit _scChomp(exec("date -u -r " + toInt(epochSeconds) + " +%Y-%m-%dT%H:%M:%SZ 2>/dev/null"))
}

// ── regex (pure Krypton engine; no external grep) ────────────────────
// Supported: literals, "." (any char except newline), character classes
// "[a-z]", "[^x]", escapes \d \w \s \D \W \S and escaped literals,
// quantifiers "*", "+", "?", "{n}", "{n,}", "{n,m}", grouping "(...)",
// alternation "|", anchors "^" and "$". Semantics are leftmost-longest
// (POSIX-style): at the leftmost start position the longest match wins,
// regardless of alternation order. No capture groups, no backreferences,
// no non-greedy quantifiers, no lookaround — those remain future work.

func _scRxCsvHas(csv, v) {
    if csv == "" { emit 0 }
    let n = count(csv)
    let i = 0
    while i < n { if toInt(split(csv, i)) == toInt(v) { emit 1 }  i += 1 }
    emit 0
}

func _scRxCsvAdd(csv, v) {
    if _scRxCsvHas(csv, v) == 1 { emit csv }
    if csv == "" { emit "" + toInt(v) }
    emit csv + "," + toInt(v)
}

func _scRxCsvUnion(a, b) {
    let out = a
    if b == "" { emit out }
    let n = count(b)
    let i = 0
    while i < n { out = _scRxCsvAdd(out, split(b, i))  i += 1 }
    emit out
}

func _scRxCsvMax(csv) {
    let m = 0 - 1
    if csv == "" { emit m }
    let n = count(csv)
    let i = 0
    while i < n { if toInt(split(csv, i)) > m { m = toInt(split(csv, i)) }  i += 1 }
    emit m
}

func _scRxClassEscape(code, e) {
    let digit = code >= 48 && code <= 57
    let alpha = (code >= 65 && code <= 90) || (code >= 97 && code <= 122)
    let word = digit || alpha || code == 95
    let space = code == 32 || code == 9 || code == 10 || code == 13 || code == 12 || code == 11
    if e == "d" { emit digit ? 1 : 0 }
    if e == "D" { emit digit ? 0 : 1 }
    if e == "w" { emit word ? 1 : 0 }
    if e == "W" { emit word ? 0 : 1 }
    if e == "s" { emit space ? 1 : 0 }
    if e == "S" { emit space ? 0 : 1 }
    emit 0
}

func _scRxClassMatch(spec, code) {
    if spec == "\\d" || spec == "\\D" || spec == "\\w" || spec == "\\W" || spec == "\\s" || spec == "\\S" {
        emit _scRxClassEscape(code, substring(spec, 1, 2))
    }
    let negate = 0
    let i0 = 0
    if len(spec) > 0 && spec[0] == "^" { negate = 1  i0 = 1 }
    let matched = 0
    let i = i0
    while i < len(spec) {
        let lo = 0
        if spec[i] == "\\" && i + 1 < len(spec) {
            let e = spec[i + 1]
            if e == "d" || e == "D" || e == "w" || e == "W" || e == "s" || e == "S" {
                if _scRxClassEscape(code, e) == 1 { matched = 1 }
                i += 2
                lo = 0 - 1
            } else {
                lo = toInt(charCode(spec[i + 1]))
                i += 2
            }
        } else {
            lo = toInt(charCode(spec[i]))
            i += 1
        }
        if lo >= 0 {
            if i + 1 < len(spec) && spec[i] == "-" {
                let hi = 0
                if spec[i + 1] == "\\" && i + 2 < len(spec) {
                    hi = toInt(charCode(spec[i + 2]))
                    i += 3
                } else {
                    hi = toInt(charCode(spec[i + 1]))
                    i += 2
                }
                if code >= lo && code <= hi { matched = 1 }
            } else if code == lo { matched = 1 }
        }
    }
    if negate == 1 { emit matched ? 0 : 1 }
    emit matched
}

func _scRxParseAtom(pat, pi) {
    let r = structNew()
    let c = pat[pi]
    if c == "." { emit setField(setField(setField(r, "kind", 1), "arg", ""), "next", pi + 1) }
    if c == "^" { emit setField(setField(setField(r, "kind", 4), "arg", ""), "next", pi + 1) }
    if c == "$" { emit setField(setField(setField(r, "kind", 5), "arg", ""), "next", pi + 1) }
    if c == "[" {
        let j0 = pi + 1
        let j = j0
        if j < len(pat) && pat[j] == "^" { j += 1 }
        if j < len(pat) && pat[j] == "]" { j += 1 }
        while j < len(pat) && pat[j] != "]" {
            if pat[j] == "\\" { j += 1 }
            j += 1
        }
        let spec = substring(pat, j0, j)
        let nxt = j + 1
        if nxt > len(pat) { nxt = len(pat) }
        emit setField(setField(setField(r, "kind", 2), "arg", spec), "next", nxt)
    }
    if c == "(" {
        let depth = 1
        let j = pi + 1
        let inClass = 0
        while j < len(pat) && depth > 0 {
            let cj = pat[j]
            if cj == "\\" { j += 1 }
            else if inClass == 1 { if cj == "]" { inClass = 0 } }
            else if cj == "[" { inClass = 1 }
            else if cj == "(" { depth += 1 }
            else if cj == ")" { depth -= 1 }
            j += 1
        }
        let innerEnd = j - 1
        if innerEnd < pi + 1 { innerEnd = pi + 1 }
        let inner = substring(pat, pi + 1, innerEnd)
        emit setField(setField(setField(r, "kind", 3), "arg", inner), "next", j)
    }
    if c == "\\" && pi + 1 < len(pat) {
        let e = pat[pi + 1]
        if e == "d" || e == "D" || e == "w" || e == "W" || e == "s" || e == "S" {
            emit setField(setField(setField(r, "kind", 2), "arg", "\\" + e), "next", pi + 2)
        }
        emit setField(setField(setField(r, "kind", 0), "arg", toInt(charCode(e))), "next", pi + 2)
    }
    emit setField(setField(setField(r, "kind", 0), "arg", toInt(charCode(c))), "next", pi + 1)
}

func _scRxParseQuant(pat, pi) {
    let r = structNew()
    r = setField(r, "min", 1)
    r = setField(r, "max", 1)
    r = setField(r, "next", pi)
    if pi >= len(pat) { emit r }
    let c = pat[pi]
    if c == "*" { emit setField(setField(setField(r, "min", 0), "max", 0 - 1), "next", pi + 1) }
    if c == "+" { emit setField(setField(setField(r, "min", 1), "max", 0 - 1), "next", pi + 1) }
    if c == "?" { emit setField(setField(setField(r, "min", 0), "max", 1), "next", pi + 1) }
    if c == "{" {
        let j = pi + 1
        let loTxt = ""
        while j < len(pat) && pat[j] >= "0" && pat[j] <= "9" { loTxt = loTxt + pat[j]  j += 1 }
        if loTxt == "" { emit r }
        if j < len(pat) && pat[j] == "}" {
            let n = toInt(loTxt)
            emit setField(setField(setField(r, "min", n), "max", n), "next", j + 1)
        }
        if j < len(pat) && pat[j] == "," {
            j += 1
            let hiTxt = ""
            while j < len(pat) && pat[j] >= "0" && pat[j] <= "9" { hiTxt = hiTxt + pat[j]  j += 1 }
            if j < len(pat) && pat[j] == "}" {
                if hiTxt == "" { emit setField(setField(setField(r, "min", toInt(loTxt)), "max", 0 - 1), "next", j + 1) }
                emit setField(setField(setField(r, "min", toInt(loTxt)), "max", toInt(hiTxt)), "next", j + 1)
            }
        }
    }
    emit r
}

func _scRxStep(text, poss, kind, arg) {
    let out = ""
    if poss == "" { emit out }
    let n = count(poss)
    let i = 0
    while i < n {
        let pos = toInt(split(poss, i))
        if kind == 0 {
            if pos < len(text) && toInt(charCode(text[pos])) == toInt(arg) { out = _scRxCsvAdd(out, pos + 1) }
        } else if kind == 1 {
            if pos < len(text) && text[pos] != "\n" { out = _scRxCsvAdd(out, pos + 1) }
        } else if kind == 2 {
            if pos < len(text) && _scRxClassMatch(arg, toInt(charCode(text[pos]))) == 1 { out = _scRxCsvAdd(out, pos + 1) }
        } else if kind == 3 {
            out = _scRxCsvUnion(out, _scRxMatchAlt(text, arg, pos))
        } else if kind == 4 {
            if pos == 0 { out = _scRxCsvAdd(out, pos) }
        } else if kind == 5 {
            if pos == len(text) || (pos == len(text) - 1 && text[pos] == "\n") { out = _scRxCsvAdd(out, pos) }
        }
        i += 1
    }
    emit out
}

func _scRxApply(text, poss, atom, minRep, maxRep) {
    let kind = toInt(getField(atom, "kind"))
    let arg = getField(atom, "arg")
    let result = ""
    let current = poss
    let rep = 0
    while "1" == "1" {
        if rep >= minRep { result = _scRxCsvUnion(result, current) }
        if maxRep >= 0 && rep >= maxRep { break }
        if current == "" { break }
        let nxt = _scRxStep(text, current, kind, arg)
        if nxt == "" { break }
        if nxt == current {
            if rep + 1 >= minRep { result = _scRxCsvUnion(result, nxt) }
            break
        }
        current = nxt
        rep += 1
    }
    emit result
}

func _scRxMatchSeq(text, pat, startPos) {
    let poss = "" + toInt(startPos)
    let pi = 0
    while pi < len(pat) && poss != "" {
        let atom = _scRxParseAtom(pat, pi)
        pi = toInt(getField(atom, "next"))
        let q = _scRxParseQuant(pat, pi)
        pi = toInt(getField(q, "next"))
        poss = _scRxApply(text, poss, atom, toInt(getField(q, "min")), toInt(getField(q, "max")))
    }
    emit poss
}

func _scRxMatchAlt(text, pat, startPos) {
    let result = ""
    let branchStart = 0
    let depth = 0
    let inClass = 0
    let i = 0
    while i < len(pat) {
        let c = pat[i]
        if c == "\\" { i += 1 }
        else if inClass == 1 { if c == "]" { inClass = 0 } }
        else if c == "[" { inClass = 1 }
        else if c == "(" { depth += 1 }
        else if c == ")" { depth -= 1 }
        else if c == "|" && depth == 0 {
            result = _scRxCsvUnion(result, _scRxMatchSeq(text, substring(pat, branchStart, i), startPos))
            branchStart = i + 1
        }
        i += 1
    }
    result = _scRxCsvUnion(result, _scRxMatchSeq(text, substring(pat, branchStart, len(pat)), startPos))
    emit result
}

func _scRxSearchFrom(text, pattern, fromPos) {
    let r = structNew()
    r = setField(r, "found", "0")
    r = setField(r, "start", 0 - 1)
    r = setField(r, "end", 0 - 1)
    let s = toInt(fromPos)
    while s <= len(text) {
        let poss = _scRxMatchAlt(text, pattern, s)
        if poss != "" {
            r = setField(r, "found", "1")
            r = setField(r, "start", s)
            r = setField(r, "end", _scRxCsvMax(poss))
            emit r
        }
        s += 1
    }
    emit r
}

func scRegexSearch(text, pattern) {
    emit getField(_scRxSearchFrom(text, pattern, 0), "found")
}

func scRegexFind(text, pattern) {
    let r = _scRxSearchFrom(text, pattern, 0)
    if getField(r, "found") == "0" { emit "" }
    emit substring(text, toInt(getField(r, "start")), toInt(getField(r, "end")))
}

func scRegexFullMatch(text, pattern) {
    let poss = _scRxMatchAlt(text, pattern, 0)
    if _scRxCsvHas(poss, len(text)) == 1 { emit "1" }
    emit "0"
}

func scRegexFindAll(text, pattern) {
    let out = ""
    let pos = 0
    let guard = 0
    while pos <= len(text) && guard < 10000 {
        let r = _scRxSearchFrom(text, pattern, pos)
        if getField(r, "found") == "0" { break }
        let s = toInt(getField(r, "start"))
        let e = toInt(getField(r, "end"))
        let m = substring(text, s, e)
        if out != "" { out = out + "\n" }
        out = out + m
        if e > s { pos = e } else { pos = e + 1 }
        guard += 1
    }
    emit out
}

// ── process-based async jobs (cooperative; not threads) ──────────────
// scAsyncStart(cmd) runs cmd in a background child process and returns a
// job directory (the job id). scAsyncDone(jobDir) -> "1"/"0".
// scAsyncResult(jobDir) -> struct {done, rc, out, err} (rc is -1 until
// done). scAsyncWait(jobDir) polls until done and returns the result.
// True threads are implemented in the backend (threadSpawn/threadJoin);
// this process model is the async style for scripts that don't need shared
// memory, while threads are for allocation-free concurrent work.
// Stdlib pass-through bindings for the backend ops (threadSpawn/threadJoin,
// chan*, atomic*, aWaitReadable) are intentionally absent: those ops exist
// only in the Kryptos elf.k backend; the macOS backend (macho_arm64_self.k)
// does not implement them, so such bindings break fresh kcc/kr compiles
// of anything that imports k:script.

func scAsyncStart(cmd) {
    if _scIsWindows() == "1" {
        let CRLF = fromCharCode(13) + fromCharCode(10)
        let BS = fromCharCode(92)
        let dir = scTmpDir() + "/ksasync-" + _scWinToken()
        mkdirp(dir)
        let wdir = _scWinPath(dir)
        writeFile(dir + "/inner.cmd", "@echo off" + CRLF + _scWinTranslate(cmd) + CRLF)
        let job = "@echo off" + CRLF +
            "call \"" + wdir + BS + "inner.cmd\" > \"" + wdir + BS + "out\" 2> \"" + wdir + BS + "err\"" + CRLF +
            "echo %ERRORLEVEL% > \"" + wdir + BS + "rc\"" + CRLF +
            "echo 1 > \"" + wdir + BS + "done\"" + CRLF
        writeFile(dir + "/job.cmd", job)
        shellRun("start \"\" /b cmd.exe /c call \"" + wdir + BS + "job.cmd\" >nul 2>&1")
        emit dir
    }
    let dir = _scChomp(exec("mktemp -d " + _scQ(scTmpDir() + "/ksasync-XXXXXX")))
    let scriptPath = dir + "/job.sh"
    let body = "#!/bin/sh\n( " + cmd + "\n) >" + _scQ(dir + "/out") + " 2>" + _scQ(dir + "/err") + "\necho $? >" + _scQ(dir + "/rc") + "\ntouch " + _scQ(dir + "/done") + "\n"
    scWriteText(scriptPath, body)
    exec("sh " + _scQ(scriptPath) + " >/dev/null 2>&1 &")
    emit dir
}

func scAsyncDone(jobDir) {
    emit scExists(jobDir + "/done")
}

func scAsyncResult(jobDir) {
    let r = structNew()
    let done = scExists(jobDir + "/done")
    r = setField(r, "done", done)
    r = setField(r, "rc", 0 - 1)
    r = setField(r, "out", scReadTextOr(jobDir + "/out", ""))
    r = setField(r, "err", scReadTextOr(jobDir + "/err", ""))
    if done == "1" { r = setField(r, "rc", toInt(_scChomp(scReadTextOr(jobDir + "/rc", "-1")))) }
    emit r
}

func scAsyncWait(jobDir) {
    let guard = 0
    while scAsyncDone(jobDir) == "0" && guard < 100000 {
        scSleepMs(25)
        guard += 1
    }
    emit scAsyncResult(jobDir)
}

// ── encodings, UUID, hashing ──────────────────────────────────────────

func _scHexDigit(v) {
    emit substring("0123456789abcdef", toInt(v), toInt(v) + 1)
}

func _scHexVal(c) {
    let v = toInt(charCode(c))
    if v >= 48 && v <= 57 { emit v - 48 }
    if v >= 97 && v <= 102 { emit v - 87 }
    if v >= 65 && v <= 70 { emit v - 55 }
    emit 0
}

// Percent-encode every byte except unreserved [A-Za-z0-9-_.~]
// (JavaScript encodeURIComponent shape, plus "~" kept unreserved).
func scUrlEncode(s) {
    let out = ""
    let i = 0
    while i < len(s) {
        let c = toInt(charCode(s[i]))
        let keep = (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 45 || c == 95 || c == 46 || c == 126
        if keep == 1 {
            out = out + s[i]
        } else {
            out = out + "%" + _scHexDigit(c / 16) + _scHexDigit(c % 16)
        }
        i += 1
    }
    emit out
}

// Decode %XX sequences. "+" is preserved (decodeURIComponent semantics);
// use scUrlDecodeQuery for form/query strings where "+" means space.
func scUrlDecode(s) {
    let out = ""
    let i = 0
    while i < len(s) {
        if s[i] == "%" && i + 2 < len(s) {
            out = out + fromCharCode(_scHexVal(s[i + 1]) * 16 + _scHexVal(s[i + 2]))
            i += 3
        } else {
            out = out + s[i]
            i += 1
        }
    }
    emit out
}

func scUrlDecodeQuery(s) {
    emit scUrlDecode(replace(s, "+", " "))
}

// RFC 4648 base64 via the stock macOS base64 tool (BSD -D decode, GNU -d
// fallback). Encoded output has line wraps stripped.
func scBase64Encode(text) {
    if _scIsWindows() == "1" { emit b64Encode(text) }
    let out = exec("printf %s " + _scQ(text) + " | base64 2>/dev/null")
    emit replace(replace(out, "\n", ""), "\r", "")
}

func scBase64Decode(text) {
    if _scIsWindows() == "1" { emit b64Decode(text) }
    emit exec("printf %s " + _scQ(text) + " | base64 -D 2>/dev/null || printf %s " + _scQ(text) + " | base64 -d 2>/dev/null")
}

// Version-4 UUID from /dev/urandom: "xxxxxxxx-xxxx-4xxx-[89ab]xxx-xxxxxxxxxxxx" (36 chars).
func scUuid() {
    if _scIsWindows() == "1" {
        let raw = _scChomp(exec("echo %RANDOM%_%RANDOM%_%RANDOM%_%RANDOM%"))
        let seed = 0
        let ri = 0
        while ri < len(raw) {
            let c = toInt(charCode(raw[ri])) - 48
            if c >= 0 && c <= 9 { seed = (seed * 10 + c) % 1000000007 }
            ri += 1
        }
        if seed == 0 { seed = 7 }
        seed = seed % 2147483
        if seed < 0 { seed = 0 - seed }
        let hexb = sbNew()
        let i = 0
        while i < 32 {
            seed = (seed * 48271 + 12345) % 1000000007
            let d = seed % 16
            if i == 12 { d = 4 }
            if i == 16 { d = 8 + (d % 4) }
            hexb = sbAppend(hexb, _scHexDigit(d))
            i += 1
        }
        let out = sbToString(hexb)
        emit substring(out, 0, 8) + "-" + substring(out, 8, 12) + "-" + substring(out, 12, 16) + "-" + substring(out, 16, 20) + "-" + substring(out, 20, 32)
    }
    let raw = exec("od -An -tx1 -N16 /dev/urandom 2>/dev/null")
    let hex = ""
    let i = 0
    while i < len(raw) {
        let c = raw[i]
        let v = toInt(charCode(c))
        if (v >= 48 && v <= 57) || (v >= 97 && v <= 102) { hex = hex + c }
        i += 1
    }
    if len(hex) != 32 { emit "" }
    let variant = 8 + (_scHexVal(hex[16]) % 4)
    let out = substring(hex, 0, 8) + "-" + substring(hex, 8, 12) + "-4" + substring(hex, 13, 16) + "-" + _scHexDigit(variant) + substring(hex, 17, 20) + "-" + substring(hex, 20, 32)
    emit out
}

// ── HTTP client (stock macOS curl; bodies via tempfile for POST) ──────
// http(s) only. GET/POST return the response body; scHttpStatus returns
// the numeric status ("0" on transport failure). Bodies returned through
// exec are subject to its capture size limits; use scHttpDownload to a
// file for large payloads. URLs/headers/bodies are quoted, never
// interpolated unquoted into the shell command.

func _scHttpOkUrl(url) {
    if _scStartsWith(url, "http://") == 1 { emit "1" }
    if _scStartsWith(url, "https://") == 1 { emit "1" }
    emit "0"
}

func _scHttpHeaderArgs(headers) {
    let out = ""
    let n = lineCount(headers)
    let i = 0
    while i < n {
        let ln = getLine(headers, i)
        if len(ln) > 0 { out = out + " -H " + _scQ(ln) }
        i += 1
    }
    emit out
}

func scHttpGet(url) {
    if _scHttpOkUrl(url) == "0" { emit "" }
    emit exec("curl -sSL --max-time 30 " + _scQ(url) + " 2>/dev/null")
}

func scHttpGetWithHeaders(url, headers) {
    if _scHttpOkUrl(url) == "0" { emit "" }
    emit exec("curl -sSL --max-time 30" + _scHttpHeaderArgs(headers) + " " + _scQ(url) + " 2>/dev/null")
}

func scHttpStatus(url) {
    if _scHttpOkUrl(url) == "0" { emit "0" }
    let s = _scChomp(exec("curl -sSL --max-time 30 -o /dev/null -w '%{http_code}' " + _scQ(url) + " 2>/dev/null"))
    if s == "" { emit "0" }
    emit s
}

func scHttpPost(url, body, contentType) {
    if _scHttpOkUrl(url) == "0" { emit "" }
    let p = scTmpFile("krhttp-")
    scWriteText(p, body)
    let ct = ""
    if len(contentType) > 0 { ct = " -H " + _scQ("Content-Type: " + contentType) }
    let out = exec("curl -sSL --max-time 30 -X POST" + ct + " --data-binary " + _scQ("@" + p) + " " + _scQ(url) + " 2>/dev/null")
    scRemoveFile(p)
    emit out
}

func scHttpPostJson(url, jsonBody) {
    emit scHttpPost(url, jsonBody, "application/json")
}

func scHttpDownload(url, path) {
    if _scHttpOkUrl(url) == "0" { emit "0" }
    emit scRunOk("curl -sSL --max-time 60 -o " + _scQ(path) + " " + _scQ(url))
}

// ── timers ────────────────────────────────────────────────────────────
// scSleepMs(ms) (above) blocks via the sleepUs builtin. A timer is just
// a start timestamp: let t = scTimerStart(); ...; scTimerElapsedMs(t).

func scTimerStart() { emit scNowMs() }

func scTimerElapsedMs(startMs) {
    emit toInt(scNowMs()) - toInt(startMs)
}

// ── SQLite (stock macOS sqlite3 CLI; SQL is trusted caller input) ────
// scSqlite(dbPath, sql) runs one statement in -batch mode and returns
// raw stdout (list mode: "col|col" rows, trailing newline). Never pass
// untrusted values inside sql — quote/escape them at the call site, or
// format numbers as integers. scSqliteTrim trims surrounding whitespace.

// Minimal in-process table store for Windows (no sqlite3 CLI ships with
// Windows). Supports CREATE TABLE, INSERT INTO ... VALUES and SELECT cols
// FROM table for the scripting helpers; POSIX keeps using sqlite3.
func _scWinLastChar(s, ch) {
    let i = len(s) - 1
    while i >= 0 {
        if s[i] == ch { emit i }
        i -= 1
    }
    emit 0 - 1
}
func _scWinFindChar(s, ch, from) {
    let i = toInt(from)
    while i < len(s) {
        if s[i] == ch { emit i }
        i += 1
    }
    emit 0 - 1
}
func _scWinSqlCols(store, table) {
    let TAB = fromCharCode(9)
    let NL = fromCharCode(10)
    let pfx = "S" + TAB + table + TAB
    let n = lineCount(store)
    let i = 0
    while i < n {
        let l = getLine(store, i)
        if startsWith(l, pfx) { emit substring(l, len(pfx), len(l)) }
        i += 1
    }
    emit ""
}
func _scWinSqlColIndex(cols, name) {
    let want = toLower(_scChomp(name))
    let n = count(cols)
    let i = 0
    while i < n {
        let c = toLower(_scChomp(split(cols, i)))
        if c == want { emit i }
        i += 1
    }
    emit 0 - 1
}
func _scWinSqlStrip(q) {
    let v = _scChomp(q)
    let SQ = fromCharCode(39)
    let DQ = fromCharCode(34)
    if len(v) >= 2 {
        let a = v[0]
        if (a == SQ || a == DQ) && v[len(v) - 1] == a {
            emit substring(v, 1, len(v) - 1)
        }
    }
    emit v
}
func _scWinSqlExec(stmt, store) {
    let TAB = fromCharCode(9)
    let NL = fromCharCode(10)
    let res = structNew()
    res = setField(res, "store", store)
    res = setField(res, "out", "")
    let st = _scChomp(stmt)
    if st == "" { emit res }
    let up = toUpper(st)
    if startsWith(up, "CREATE TABLE") {
        let op = _scWinFindChar(st, "(", 0)
        let cl = _scWinLastChar(st, ")")
        if op < 0 || cl < 0 { emit res }
        let head = _scChomp(substring(st, 0, op))
        let table = _scChomp(substring(head, 12, len(head)))
        let defs = substring(st, op + 1, cl)
        let n = count(defs)
        let cols = ""
        let i = 0
        while i < n {
            let d = _scChomp(split(defs, i))
            let sp = indexOf(d, " ")
            let cn = d
            if sp >= 0 { cn = substring(d, 0, sp) }
            if i > 0 { cols = cols + "," }
            cols = cols + cn
            i += 1
        }
        let line = "S" + TAB + table + TAB + cols
        if store != "" { store = store + NL }
        store = store + line
        res = setField(res, "store", store)
        emit res
    }
    if startsWith(up, "INSERT INTO") {
        let vp = indexOf(up, "VALUES")
        if vp < 0 { emit res }
        let mid = _scChomp(substring(st, 11, vp))
        let table = mid
        let sp = indexOf(mid, " ")
        if sp >= 0 { table = substring(mid, 0, sp) }
        let op = _scWinFindChar(st, "(", vp)
        let cl = _scWinLastChar(st, ")")
        if op < 0 || cl < 0 { emit res }
        let vals = substring(st, op + 1, cl)
        let n = count(vals)
        let row = "R" + TAB + table + TAB
        let i = 0
        while i < n {
            if i > 0 { row = row + "," }
            row = row + _scWinSqlStrip(split(vals, i))
            i += 1
        }
        if store != "" { store = store + NL }
        store = store + row
        res = setField(res, "store", store)
        emit res
    }
    if startsWith(up, "SELECT ") {
        let fp = indexOf(up, " FROM ")
        if fp < 0 { emit res }
        let spec = _scChomp(substring(st, 7, fp))
        let after = _scChomp(substring(st, fp + 6, len(st)))
        let table = after
        let sp = indexOf(after, " ")
        if sp >= 0 { table = substring(after, 0, sp) }
        let schema = _scWinSqlCols(store, table)
        let sel = spec
        if spec == "*" { sel = schema }
        let sn = count(sel)
        let idxs = ""
        let i = 0
        while i < sn {
            let ci = _scWinSqlColIndex(schema, split(sel, i))
            if i > 0 { idxs = idxs + "," }
            idxs = idxs + ci
            i += 1
        }
        let rowPfx = "R" + TAB + table + TAB
        let out = ""
        let n = lineCount(store)
        let r = 0
        while r < n {
            let l = getLine(store, r)
            if startsWith(l, rowPfx) {
                let data = substring(l, len(rowPfx), len(l))
                let line = ""
                let j = 0
                while j < sn {
                    let ci = toInt(split(idxs, j))
                    if j > 0 { line = line + "|" }
                    if ci >= 0 && ci < count(data) { line = line + split(data, ci) }
                    j += 1
                }
                out = out + line + NL
            }
            r += 1
        }
        res = setField(res, "out", out)
        emit res
    }
    emit res
}
func _scWinSqlite(dbPath, sql) {
    let store = ""
    if exists(dbPath) == "1" { store = readFile(dbPath) }
    let segs = _scWinSplitSemi(sql)
    let out = ""
    let i = 0
    let n = lineCount(segs)
    while i < n {
        let seg = getLine(segs, i)
        if _scChomp(seg) != "" {
            let r = _scWinSqlExec(seg, store)
            store = getField(r, "store")
            out = out + getField(r, "out")
        }
        i += 1
    }
    if store != "" {
        _scEnsureParent(dbPath)
        writeFile(dbPath, store + fromCharCode(10))
    }
    emit out
}

func scSqlite(dbPath, sql) {
    if _scIsWindows() == "1" { emit _scWinSqlite(dbPath, sql) }
    emit exec("sqlite3 -batch " + _scQ(dbPath) + " " + _scQ(sql) + " 2>/dev/null")
}

func scSqliteTrim(dbPath, sql) {
    emit _scChomp(scSqlite(dbPath, sql))
}

// ── zip / tar (stock OS tools, paths quoted; Windows uses bsdtar) ─────

func scZipCreate(zipPath, srcPath) {
    if _scIsWindows() == "1" {
        emit scRunOk("tar.exe -a -cf " + _scWQ(zipPath) + " " + _scWQ(srcPath))
    }
    emit scRunOk("zip -qr " + _scQ(zipPath) + " " + _scQ(srcPath))
}

func scZipList(zipPath) {
    if _scIsWindows() == "1" {
        emit _scChomp(exec("tar.exe -tf " + _scWQ(zipPath) + " 2>nul"))
    }
    let out = exec("unzip -Z1 " + _scQ(zipPath) + " 2>/dev/null")
    emit _scChomp(out)
}

func scUnzip(zipPath, destDir) {
    scMkdirp(destDir)
    if _scIsWindows() == "1" {
        emit scRunOk("tar.exe -xf " + _scWQ(zipPath) + " -C " + _scWQ(destDir))
    }
    emit scRunOk("unzip -oq " + _scQ(zipPath) + " -d " + _scQ(destDir))
}

func scTarCreate(tarPath, srcPath) {
    if _scIsWindows() == "1" {
        emit scRunOk("tar.exe -cf " + _scWQ(tarPath) + " " + _scWQ(srcPath))
    }
    emit scRunOk("tar -cf " + _scQ(tarPath) + " " + _scQ(srcPath) + " 2>/dev/null")
}

func scTarList(tarPath) {
    if _scIsWindows() == "1" {
        emit _scChomp(exec("tar.exe -tf " + _scWQ(tarPath) + " 2>nul"))
    }
    emit _scChomp(exec("tar -tf " + _scQ(tarPath) + " 2>/dev/null"))
}

func scTarExtract(tarPath, destDir) {
    scMkdirp(destDir)
    if _scIsWindows() == "1" {
        emit scRunOk("tar.exe -xf " + _scWQ(tarPath) + " -C " + _scWQ(destDir))
    }
    emit scRunOk("tar -xf " + _scQ(tarPath) + " -C " + _scQ(destDir))
}

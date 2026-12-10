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

func scCwd() { emit sh("pwd") }

func scNowEpoch() { emit sh("date +%s") }
func scNowMs() {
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

func scCopy(src, dst) { emit scRunOk("cp " + _scQ(src) + " " + _scQ(dst)) }
func scMove(src, dst) { emit scRunOk("mv " + _scQ(src) + " " + _scQ(dst)) }
func scRemove(p) { emit scRunOk("rm -rf " + _scQ(p)) }
func scRemoveFile(p) { emit scRunOk("rm -f " + _scQ(p)) }

func scWalk(dir) { emit scRun("find " + _scQ(dir) + " -type f 2>/dev/null") }
func scWalkDirs(dir) { emit scRun("find " + _scQ(dir) + " -type d 2>/dev/null") }

// ── random / time ─────────────────────────────────────────────────────

func scRandInt(n) {
    if toInt(n) <= 0 { emit 0 }
    let v = toInt(_scChomp(exec("od -An -tu2 -N2 /dev/urandom")))
    emit v % toInt(n)
}

func scRandRange(a, b) {
    let lo = toInt(a)
    let hi = toInt(b)
    if hi < lo { let t = lo  lo = hi  hi = t }
    emit lo + scRandInt(hi - lo + 1)
}

func scNowIso() { emit sh("date -u +%Y-%m-%dT%H:%M:%SZ") }

// ── hashing (sha256sum, else shasum -a 256; k:hashlib is Windows-bound) ──

func scSha256File(path) {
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

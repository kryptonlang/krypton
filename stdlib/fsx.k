// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// stdlib/fsx.k — C-free filesystem for KryptScript on macOS/Linux. No clang.
//
// The existing k:fs uses Windows FindFirstFileA via cfunc (needs a C compiler).
// k:fsx does the same jobs through the native `exec` builtin (POSIX coreutils),
// so it works on the clang-free native path. macOS + Linux.
//
//   exists("/etc/hosts")     -> "1" / "0"
//   isDir("/tmp")            -> "1" / "0"
//   listDir("/tmp")          -> "a\nb\nc\n"  (iterate via lineCount/getLine)
//   mkdirp("a/b/c")          -> makes the whole path
//   readText / writeText / appendText
//
// File read/write use the native readFile/writeFile builtins (already C-free);
// everything else shells out. Paths are double-quoted, so spaces are fine.

module fsx

// native trim() strips spaces only (not \n\r\t), so chomp exec output here.
func _chomp(s) {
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

// Shell-safe argument quoting. POSIX: single quotes with '\'' for embedded
// single quotes (no $/`/\ expansion or command injection). Windows cmd.exe:
// double quotes with embedded double quotes doubled.
func _q(s) {
    if _isWin() == "1" {
        emit "\"" + replace(s, "\"", "\"\"") + "\""
    }
    let sb = sbNew()
    sb = sbAppend(sb, "'")
    let i = 0
    while i < len(s) {
        let c = s[i]
        if c == "'" { sb = sbAppend(sb, "'\\''") }
        else { sb = sbAppend(sb, c) }
        i += 1
    }
    sb = sbAppend(sb, "'")
    emit sbToString(sb)
}
func _ok(cmd) { emit _chomp(exec("( " + cmd + " ) >/dev/null 2>&1 && echo 1 || echo 0")) }

func _isWin() {
    if environ("OS") == "Windows_NT" { emit "1" }
    emit "0"
}
func _wpath(p) { emit replace(p, "/", fromCharCode(92)) }
func _wexists(p) {
    let out = _chomp(exec("if exist " + _q(_wpath(p)) + " (echo 1) else (echo 0)"))
    if out == "1" { emit "1" }
    emit "0"
}
func _wisdir(p) {
    let wp = _wpath(p)
    let bs = fromCharCode(92)
    if len(wp) > 0 && wp[len(wp) - 1] != bs { wp = wp + bs }
    let out = _chomp(exec("if exist " + _q(wp) + " (echo 1) else (echo 0)"))
    if out == "1" { emit "1" }
    emit "0"
}
func _wrun(cmd) { shellRun(cmd + " >nul 2>&1")  emit "" }

// ── existence / type ─────────────────────────────────────────────────
func exists(p) {
    if _isWin() == "1" { emit _wexists(p) }
    emit _ok("test -e " + _q(p))
}
func isDir(p) {
    if _isWin() == "1" { emit _wisdir(p) }
    emit _ok("test -d " + _q(p))
}
func isFile(p) {
    if _isWin() == "1" {
        if _wexists(p) == "1" && _wisdir(p) == "0" { emit "1" }
        emit "0"
    }
    emit _ok("test -f " + _q(p))
}

// ── listing ──────────────────────────────────────────────────────────
func listDir(p) {
    if _isWin() == "1" {
        emit replace(exec("dir /b /a " + _q(_wpath(p)) + " 2>nul"), fromCharCode(13), "")
    }
    emit exec("ls -1A " + _q(p) + " 2>/dev/null")
}
func listFiles(p) {
    if _isWin() == "1" {
        emit replace(exec("dir /b /s /a-d " + _q(_wpath(p)) + " 2>nul"), fromCharCode(13), "")
    }
    emit exec("find " + _q(p) + " -maxdepth 1 -type f 2>/dev/null")
}
func listDirs(p) {
    if _isWin() == "1" {
        emit replace(exec("dir /b /s /ad " + _q(_wpath(p)) + " 2>nul"), fromCharCode(13), "")
    }
    emit exec("find " + _q(p) + " -mindepth 1 -maxdepth 1 -type d 2>/dev/null")
}
func glob(pattern) {
    if _isWin() == "1" {
        emit replace(exec("dir /b " + replace(pattern, "/", fromCharCode(92)) + " 2>nul"), fromCharCode(13), "")
    }
    emit exec("ls -1d " + pattern + " 2>/dev/null")
}

// ── create / remove / move ───────────────────────────────────────────
func mkdirp(p) {
    if _isWin() == "1" { _wrun("mkdir " + _q(_wpath(p)))  emit "" }
    exec("mkdir -p " + _q(p))  emit ""
}
func touch(p) {
    if _isWin() == "1" {
        if _wexists(p) == "0" { writeFile(p, "") }
        emit ""
    }
    exec("touch " + _q(p))     emit ""
}
func rm(p) {
    if _isWin() == "1" { _wrun("del /f /q " + _q(_wpath(p)))  emit "" }
    exec("rm -f " + _q(p))      emit ""
}
func rmrf(p) {
    if _isWin() == "1" {
        let wp = _wpath(p)
        let bs = fromCharCode(92)
        _wrun("if exist " + _q(wp + bs) + " (rmdir /s /q " + _q(wp) + ") else (del /f /q " + _q(wp) + ")")
        emit ""
    }
    exec("rm -rf " + _q(p))     emit ""
}
func rmdir(p) {
    if _isWin() == "1" { _wrun("rmdir " + _q(_wpath(p)))  emit "" }
    exec("rmdir " + _q(p) + " 2>/dev/null")  emit ""
}
func cp(src, dst) {
    if _isWin() == "1" { _wrun("copy /Y " + _q(_wpath(src)) + " " + _q(_wpath(dst)))  emit "" }
    exec("cp " + _q(src) + " " + _q(dst))   emit ""
}
func cpr(src, dst) {
    if _isWin() == "1" { _wrun("xcopy /E /I /Y " + _q(_wpath(src)) + " " + _q(_wpath(dst)))  emit "" }
    exec("cp -r " + _q(src) + " " + _q(dst)) emit ""
}
func mv(src, dst) {
    if _isWin() == "1" { _wrun("move /Y " + _q(_wpath(src)) + " " + _q(_wpath(dst)))  emit "" }
    exec("mv " + _q(src) + " " + _q(dst))   emit ""
}

// ── info ─────────────────────────────────────────────────────────────
func size(p) {
    if _isWin() == "1" {
        let s = _chomp(exec("for %I in (" + _q(_wpath(p)) + ") do @echo %~zI"))
        if s == "" { emit 0 }
        emit toInt(s)
    }
    let s = _chomp(exec("wc -c < " + _q(p) + " 2>/dev/null"))
    if s == "" { emit 0 }
    emit toInt(s)
}
func cwd() {
    if _isWin() == "1" { emit _chomp(exec("cd")) }
    emit _chomp(exec("pwd"))
}
func home() {
    if _isWin() == "1" {
        let h = environ("USERPROFILE")
        if h != "" { emit h }
        emit environ("HOME")
    }
    emit _chomp(exec("printf '%s' \"$HOME\""))
}

// ── read / write (native builtins, already C-free) ───────────────────
func readText(p)  { emit readFile(p) }
func writeText(p, s) { writeFile(p, s)  emit "" }
// appendText: read-modify-write (writeFile truncates). Fine for small files.
func appendText(p, s) {
    let cur = ""
    if exists(p) == "1" { cur = readFile(p) }
    writeFile(p, cur + s)
    emit ""
}

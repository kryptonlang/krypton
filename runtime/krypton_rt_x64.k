// krypton_rt_x64.k — compiled Windows x86_64 runtime (Phase 2).
// Built by compiler/windows_x86/x64.k normal DLL mode as krypton_rt.dll,
// importing primitive kernel helpers from krypton_rt_legacy.dll.

export func kr_str(s) {
    emit s
}

export func kr_plus(a, b) {
    emit a + b
}

export func kr_sub(a, b) {
    emit a - b
}

export func kr_mul(a, b) {
    emit a * b
}

export func kr_div(a, b) {
    emit a / b
}

export func kr_mod(a, b) {
    emit a % b
}

export func kr_not(s) {
    if s == "" { emit "1" }
    if s == "0" { emit "1" }
    emit "0"
}

export func kr_eq(a, b) {
    if a == b { emit "1" }
    emit "0"
}

export func kr_neq(a, b) {
    if a != b { emit "1" }
    emit "0"
}

export func kr_lt(a, b) {
    if a < b { emit "1" }
    emit "0"
}

export func kr_gt(a, b) {
    if a > b { emit "1" }
    emit "0"
}

export func kr_lte(a, b) {
    if a <= b { emit "1" }
    emit "0"
}

export func kr_gte(a, b) {
    if a >= b { emit "1" }
    emit "0"
}

export func kr_truthy(s) {
    if s == "" { emit "0" }
    if s == "0" { emit "0" }
    emit "1"
}

export func kr_print(s) {
    print(s)
    emit ""
}

export func kr_printerr(s) {
    printErr(s)
    emit ""
}

export func kr_printl(s) {
    print(s)
    emit ""
}

export func kr_exit(code) {
    exit(toInt(code))
    emit ""
}

export func kr_len(s) {
    emit len(s)
}

export func kr_idx(s, i) {
    let n = toInt(i)
    emit substring(s, n, n + 1)
}

export func kr_substring(s, a, b) {
    emit substring(s, toInt(a), toInt(b))
}

export func kr_startswith(s, p) {
    if startsWith(s, p) { emit "1" }
    emit "0"
}

export func kr_contains(s, n) {
    if contains(s, n) { emit "1" }
    emit "0"
}

export func kr_indexof(s, n) {
    emit indexOf(s, n)
}

export func kr_trim(s) {
    emit trim(s)
}

export func kr_toint(s) {
    emit toInt(s)
}

export func kr_charcode(s) {
    emit charCode(s)
}

export func kr_isdigit(s) {
    emit isDigit(s)
}

export func kr_replace(s, a, b) {
    emit replace(s, a, b)
}

export func kr_split(s, i) {
    emit split(s, toInt(i))
}

export func kr_readfile(p) {
    emit readFile(p)
}

export func kr_arg(i) {
    emit arg(i)
}

export func kr_sbnew() {
    emit sbNew()
}

export func kr_sbappend(sb, s) {
    emit sbAppend(sb, s)
}

export func kr_sbtostring(sb) {
    emit sbToString(sb)
}

export func kr_init_args(a, b) {
    emit ""
}

export func kr_linecount(s) {
    emit lineCount(s)
}

export func kr_getline(s, i) {
    emit getLine(s, toInt(i))
}

export func kr_count(s) {
    emit count(s)
}

export func kr_argcount() {
    emit argCount()
}

export func kr_writefile(p, d) {
    emit writeFile(p, d)
}

export func kr_writebytes(p, h) {
    emit writeBytes(p, h)
}

export func kr_range(a, b) {
    emit range(a, b)
}

export func kr_length(s) {
    emit count(s)
}

export func kr_fromcharcode(n) {
    emit fromCharCode(n)
}

export func kr_tolower(s) {
    emit toLower(s)
}

export func kr_bitor(a, b) {
    emit bitOr(a, b)
}

export func kr_bitand(a, b) {
    emit bitAnd(a, b)
}

export func kr_bitxor(a, b) {
    emit bitXor(a, b)
}

export func kr_bitnot(a) {
    emit bitNot(a)
}

export func kr_shl(a, b) {
    emit shl(a, b)
}

export func kr_shr(a, b) {
    emit shr(a, b)
}

export func kr_bufnew(sz) {
    emit bufNew(sz)
}

export func kr_bufsetdword(buf, val) {
    emit bufSetDword(buf, val)
}

export func kr_bufgetdword(buf) {
    emit bufGetDword(buf)
}

export func kr_bufsetdwordat(buf, off, val) {
    emit bufSetDwordAt(buf, off, val)
}

export func kr_bufgetdwordat(buf, off) {
    emit bufGetDwordAt(buf, off)
}

export func kr_bufgetword(buf) {
    emit bufGetWord(buf)
}

export func kr_bufgetqword(buf) {
    emit bufGetQword(buf)
}

export func kr_bufsetbyte(buf, off, val) {
    emit bufSetByte(buf, off, val)
}

export func kr_structnew(name) {
    emit structNew(name)
}

export func kr_structget(buf, sn, fld) {
    emit structGet(buf, sn, fld)
}

export func kr_structset(buf, sn, fld, val) {
    emit structSet(buf, sn, fld, val)
}

export func kr_bufstr(buf) {
    emit bufStr(buf)
}

export func kr_bufgetqwordat(buf, off) {
    emit bufGetQwordAt(buf, off)
}

export func kr_handleout() {
    emit handleOut()
}

export func kr_handlevalid(h) {
    emit handleValid(h)
}

export func kr_handleint(h) {
    emit handleInt(h)
}

export func kr_ptrindex(p, n) {
    emit ptrIndex(p, n)
}

export func kr_callptr1(f, a0) {
    emit callPtr(f, a0)
}

export func kr_callptr2(f, a0, a1) {
    emit callPtr(f, a0, a1)
}

export func kr_callptr3(f, a0, a1, a2) {
    emit callPtr(f, a0, a1, a2)
}

export func kr_callptr4(f, a0, a1, a2, a3) {
    emit callPtr(f, a0, a1, a2, a3)
}

export func kr_hex(n) {
    emit hex(n)
}

export func kr_touppers(s) {
    emit toUpper(s)
}

export func kr_div64(a, b) {
    emit div64(a, b)
}

export func kr_environ(n) {
    emit environ(n)
}

export func kr_sizeof(n) {
    emit sizeOf(n)
}

export func kr_rawalloc(sz) {
    emit rawAlloc(sz)
}

export func kr_rawfree(p) {
    emit rawFree(p)
}

export func kr_rawrealloc(p, sz) {
    emit rawRealloc(p, sz)
}

export func kr_ptradd(p, n) {
    emit ptrAdd(p, n)
}

export func kr_ptrtoint(p) {
    emit ptrToInt(p)
}

export func kr_rawreadbyte(p, o) {
    emit rawReadByte(p, o)
}

export func kr_rawreadword(p, o) {
    emit rawReadWord(p, o)
}

export func kr_envnew() {
    emit envNew()
}

export func kr_envset(e, n, v) {
    emit envSet(e, n, v)
}

export func kr_envget(e, n) {
    emit envGet(e, n)
}

export func kr_hasfield(e, n) {
    emit hasField(e, n)
}

export func kr_structfields(e) {
    emit structFields(e)
}

export func kr_repeat(s, n) {
    emit repeat(s, n)
}

export func kr_padleft(s, n, c) {
    emit padLeft(s, n, c)
}

export func kr_padright(s, n, c) {
    emit padRight(s, n, c)
}

export func kr_reverse(s) {
    emit reverse(s)
}

export func kr_abs(s) {
    emit abs(s)
}

export func kr_min(a, b) {
    emit min(a, b)
}

export func kr_max(a, b) {
    emit max(a, b)
}

export func kr_endswith(s, x) {
    emit endsWith(s, x)
}

export func kr_bin(n) {
    emit bin(n)
}

export func kr_pow(a, b) {
    emit pow(a, b)
}

export func kr_gc_allocated() {
    emit gcAllocated()
}

export func kr_gc_limit() {
    emit gcLimit()
}

export func kr_gc_set_limit(n) {
    emit gcSetLimit(n)
}

export func kr_gc_collect() {
    emit gcCollect()
}

export func kr_arena_reset() {
    emit gcReset()
}

export func kr_gc_checkpoint() {
    emit gcCheckpoint()
}

export func kr_gc_restore(x) {
    emit gcRestore(x)
}

export func kr_gc_slab_count() {
    emit gcSlabCount()
}

export func kr_gc_slab_bytes() {
    emit gcSlabBytes()
}

export func kr_bufgetbyte(b, o) {
    emit bufGetByte(b, o)
}

export func kr_bufgetwordat(b, o) {
    emit bufGetWordAt(b, o)
}

export func kr_bufsetwordat(b, o, v) {
    emit bufSetWordAt(b, o, v)
}

export func kr_bufsetqwordat(b, o, v) {
    emit bufSetQwordAt(b, o, v)
}

export func kr_bufgetwordatbe(b, o) {
    emit bufGetWordAtBE(b, o)
}

export func kr_bufgetdwordatbe(b, o) {
    emit bufGetDwordAtBE(b, o)
}

export func kr_bufgetqwordatbe(b, o) {
    emit bufGetQwordAtBE(b, o)
}

export func kr_gc_alloc_count() {
    emit gcAllocCount()
}

export func kr_gc_shadow_count() {
    emit "0"
}

export func kr_gc_shadow_pop_n(n) {
    emit n
}

export func kr_gc_shadow_push(v) {
    emit v
}

export func kr_gc_walk_allocs() {
    emit gcWalkAllocs()
}

export func kr_rdtsc() {
    emit rdtsc()
}

export func kr_gc_mark() {
    emit gcMark()
}

export func kr_gc_sweep() {
    emit gcSweep()
}

export func kr_pause() {
    emit pause()
}

export func kr_mfence() {
    emit mfence()
}

export func kr_lfence() {
    emit lfence()
}

export func kr_sfence() {
    emit sfence()
}

export func kr_gc_freelist_count() {
    emit gcFreelistCount()
}

export func kr_set_wndproc(f) {
    emit setWindowProc(f)
}

export func kr_wndproc_addr() {
    emit windowProcAddr()
}

export func kr_inttoptr(s) {
    emit intToPtr(s)
}

export func kr_gc_set_threshold(n) {
    emit gcSetThreshold(n)
}

export func kr_neg(a) {
    if a == "" { emit "0" }
    if a == "0" { emit "0" }
    if startsWith(a, "-") { emit substring(a, 1, len(a)) }
    emit "-" + a
}

export func kr_handleget(h) {
    emit bufGetQwordAt(h, "0")
}

export func kr_ptrderef(p) {
    emit bufGetQwordAt(p, "0")
}

export func kr_tohandle(s) {
    let raw = intToPtr(s)
    emit raw
}

export func kr_rawwriteword(p, o, v) {
    bufSetWordAt(intToPtr(p), o, v)
    emit ""
}

export func kr_rawwriteqword(p, o, v) {
    bufSetQwordAt(intToPtr(p), o, v)
    emit ""
}

// ── Float helpers (decimal fixed-point, 6 fractional digits) ──────────

func _f_is_nan(s) {
    let t = trim(s)
    if t == "nan" { emit "1" }
    if t == "-nan" { emit "1" }
    emit "0"
}

func _f_parse(s) {
    let t = trim(s)
    let neg = 0
    if startsWith(t, "-") { neg = 1  t = substring(t, 1, len(t)) }
    if startsWith(t, "+") { t = substring(t, 1, len(t)) }
    let dot = indexOf(t, ".")
    let ip = t
    let fp = ""
    if dot >= 0 {
        ip = substring(t, 0, dot)
        fp = substring(t, dot + 1, len(t))
    }
    let whole = 0
    if len(ip) > 0 { whole = toInt(ip) }
    let val = whole * 1000000
    let i = 0
    let mult = 100000
    let nfp = len(fp)
    while i < nfp && i < 6 {
        let ch = substring(fp, i, i + 1)
        let c = toInt(charCode(ch))
        val = val + (c - 48) * mult
        mult = mult / 10
        i = i + 1
    }
    if neg == 1 { val = 0 - val }
    emit val
}

func _f_to_scaled_str(v) {
    let neg = 0
    let av = v
    if av < 0 { neg = 1  av = 0 - av }
    let intp = av / 1000000
    let frac = av % 1000000
    let fs = frac
    while len(fs) < 6 { fs = "0" + fs }
    let s = intp + "." + fs
    if neg == 1 { s = "-" + s }
    emit s
}

func _f_pow10(n) {
    let r = 1
    let i = 0
    let k = toInt(n)
    while i < k {
        r = r * 10
        i = i + 1
    }
    emit r
}

func _f_format_fixed(v, prec) {
    let neg = 0
    let av = v
    if av < 0 { neg = 1  av = 0 - av }
    let p = toInt(prec)
    if p <= 6 {
        let div = 1
        let j = p
        while j < 6 {
            div = div * 10
            j = j + 1
        }
        let q = av / div
        let rem = av % div
        if rem * 2 >= div { q = q + 1 }
        let base = _f_pow10(p)
        let intp = q / base
        let frac = q % base
        let s = intp
        if p > 0 {
            let fs = frac
            while len(fs) < p { fs = "0" + fs }
            s = s + "." + fs
        }
        if neg == 1 {
            if q != 0 { s = "-" + s }
        }
        emit s
    }
    let intp = av / 1000000
    let frac = av % 1000000
    let fs = frac
    while len(fs) < 6 { fs = "0" + fs }
    let extra = p - 6
    let z = ""
    while len(z) < extra { z = z + "0" }
    let s = intp + "." + fs + z
    if neg == 1 { s = "-" + s }
    emit s
}

export func kr_fadd(a, b) {
    if _f_is_nan(a) == "1" { emit "nan" }
    if _f_is_nan(b) == "1" { emit "nan" }
    let x = _f_parse(a)
    let y = _f_parse(b)
    emit _f_to_scaled_str(x + y)
}

export func kr_fsub(a, b) {
    if _f_is_nan(a) == "1" { emit "nan" }
    if _f_is_nan(b) == "1" { emit "nan" }
    let x = _f_parse(a)
    let y = _f_parse(b)
    emit _f_to_scaled_str(x - y)
}

export func kr_fmul(a, b) {
    if _f_is_nan(a) == "1" { emit "nan" }
    if _f_is_nan(b) == "1" { emit "nan" }
    let x = _f_parse(a)
    let y = _f_parse(b)
    emit _f_to_scaled_str((x * y) / 1000000)
}

export func kr_fdiv(a, b) {
    if _f_is_nan(a) == "1" { emit "nan" }
    if _f_is_nan(b) == "1" { emit "nan" }
    let x = _f_parse(a)
    let y = _f_parse(b)
    if y == "0" { emit "nan" }
    emit _f_to_scaled_str((x * 1000000) / y)
}

export func kr_fsqrt(a) {
    if _f_is_nan(a) == "1" { emit "nan" }
    let v = _f_parse(a)
    if v < 0 { emit "nan" }
    if v == 0 { emit "0.000000" }
    let target = v * 1000000
    let x = v
    let i = 0
    while i < 40 {
        let nx = (x + target / x) / 2
        x = nx
        i = i + 1
    }
    emit _f_to_scaled_str(x)
}

export func kr_ffloor(a) {
    if _f_is_nan(a) == "1" { emit "nan" }
    let v = _f_parse(a)
    if v >= 0 { emit v / 1000000 }
    let q = v / 1000000
    let rem = v % 1000000
    if rem != 0 { q = q - 1 }
    emit q
}

export func kr_fceil(a) {
    if _f_is_nan(a) == "1" { emit "nan" }
    let v = _f_parse(a)
    if v < 0 { emit v / 1000000 }
    let q = v / 1000000
    let rem = v % 1000000
    if rem != 0 { q = q + 1 }
    emit q
}

export func kr_fround(a) {
    if _f_is_nan(a) == "1" { emit "nan" }
    let v = _f_parse(a)
    let neg = 0
    let av = v
    if av < 0 { neg = 1  av = 0 - av }
    let q = (av + 500000) / 1000000
    if neg == 1 { q = 0 - q }
    emit q
}

export func kr_feq(a, b) {
    if _f_is_nan(a) == "1" { emit "0" }
    if _f_is_nan(b) == "1" { emit "0" }
    let x = _f_parse(a)
    let y = _f_parse(b)
    if x == y { emit "1" }
    emit "0"
}

export func kr_flt(a, b) {
    if _f_is_nan(a) == "1" { emit "0" }
    if _f_is_nan(b) == "1" { emit "0" }
    let x = _f_parse(a)
    let y = _f_parse(b)
    if x < y { emit "1" }
    emit "0"
}

export func kr_fgt(a, b) {
    if _f_is_nan(a) == "1" { emit "0" }
    if _f_is_nan(b) == "1" { emit "0" }
    let x = _f_parse(a)
    let y = _f_parse(b)
    if x > y { emit "1" }
    emit "0"
}

export func kr_inttofloat(a) {
    emit toInt(a)
}

export func kr_floattoint(a) {
    if _f_is_nan(a) == "1" { emit "0" }
    let v = _f_parse(a)
    emit v / 1000000
}

export func kr_fformat(a, prec) {
    if _f_is_nan(a) == "1" { emit "nan" }
    let v = _f_parse(a)
    emit _f_format_fixed(v, toInt(prec))
}

// ── Misc builtins ─────────────────────────────────────────────────────

export func kr_charat(s, i) {
    let n = toInt(i)
    if n < 0 { emit "" }
    if n >= len(s) { emit "" }
    emit substring(s, n, n + 1)
}

export func kr_isspace(s) {
    if len(s) == 0 { emit "0" }
    let c = toInt(charCode(substring(s, 0, 1)))
    if c == 32 { emit "1" }
    if c == 9 { emit "1" }
    if c == 10 { emit "1" }
    if c == 13 { emit "1" }
    emit "0"
}

export func kr_random(n) {
    let m = toInt(n)
    if m <= 0 { emit "0" }
    let t = GetTickCount64()
    emit toInt(t) % m
}

export func kr_timestamp() {
    let t = toInt(GetTickCount64())
    emit 1700000000 + (t / 1000)
}

export func kr_sleepus(a, b) {
    let us = toInt(b)
    if us <= 0 { emit "0" }
    let ms = us / 1000
    if ms == "0" { ms = "1" }
    let r = Sleep(ms)
    emit "0"
}

export func kr_setenv(name, value) {
    let r = SetEnvironmentVariableA(name, value)
    emit r
}

export func kr_ptreq(a, b) {
    if ptrToInt(a) == ptrToInt(b) { emit "1" }
    emit "0"
}

export func kr_rawreadqword(p, off) {
    let raw = intToPtr(p)
    emit bufGetQwordAt(raw, off)
}

// ── Dynamic library / Vulkan FFI ──────────────────────────────────────

export func kr_loadlibrary(name) {
    let h = LoadLibraryA(name)
    emit ptrToInt(h)
}

export func kr_getprocaddress(hs, name) {
    let h = intToPtr(hs)
    let p = GetProcAddress(h, name)
    emit ptrToInt(p)
}

export func kr_calldll1(pstr, a0) {
    let f = intToPtr(pstr)
    let r = callPtr(f, a0)
    emit ptrToInt(r)
}

export func kr_calldll0(pstr) {
    let f = intToPtr(pstr)
    let r = callPtr(f, "0")
    emit ptrToInt(r)
}

func _argptr(x) {
    let b0 = toInt(bufGetByte(x, "0"))
    let b1 = toInt(bufGetByte(x, "1"))
    if b0 == 48 && b1 == 0 { emit intToPtr("0") }
    emit x
}

func _vk_lookup(nm) {
    let h = LoadLibraryA("vulkan-1.dll")
    let hs = ptrToInt(h)
    if hs == "0" { emit h }
    let p = GetProcAddress(h, nm)
    emit p
}

func _vk_s32(rawv) {
    let v = toInt(ptrToInt(rawv))
    let m = v % 4294967296
    if m > 2147483647 { m = m - 4294967296 }
    emit m
}

export func kr_vkenumerateinstanceversion(p) {
    let f = _vk_lookup("vkEnumerateInstanceVersion")
    if ptrToInt(f) == "0" { emit "-1" }
    let r = callPtr(f, p)
    emit _vk_s32(r)
}

export func kr_vkcreateinstance(info, alloc, pinst) {
    let f = _vk_lookup("vkCreateInstance")
    if ptrToInt(f) == "0" { emit "-1" }
    let ap = _argptr(alloc)
    let r = callPtr(f, info, ap, pinst)
    emit _vk_s32(r)
}

export func kr_vkdestroyinstance(inst, alloc) {
    let f = _vk_lookup("vkDestroyInstance")
    if ptrToInt(f) == "0" { emit "-1" }
    let ip = intToPtr(inst)
    let ap = _argptr(alloc)
    let r = callPtr(f, ip, ap)
    emit _vk_s32(r)
}

export func kr_vkenumerateinstanceextensionproperties(layer, countbuf, props) {
    let f = _vk_lookup("vkEnumerateInstanceExtensionProperties")
    if ptrToInt(f) == "0" { emit "-1" }
    let lp = _argptr(layer)
    let pp = _argptr(props)
    let r = callPtr(f, lp, countbuf, pp)
    emit _vk_s32(r)
}

export func kr_vkenumeratephysicaldevices(inst, countbuf, devices) {
    let f = _vk_lookup("vkEnumeratePhysicalDevices")
    if ptrToInt(f) == "0" { emit "-1" }
    let ip = intToPtr(inst)
    let dp = _argptr(devices)
    let r = callPtr(f, ip, countbuf, dp)
    emit _vk_s32(r)
}

export func kr_vkgetphysicaldeviceproperties(dev, props) {
    let f = _vk_lookup("vkGetPhysicalDeviceProperties")
    if ptrToInt(f) == "0" { emit "-1" }
    let dp = intToPtr(dev)
    let r = callPtr(f, dp, props)
    emit _vk_s32(r)
}

// ── Winsock TCP / unixConnect compat ──────────────────────────────────

export func kr_sockmake() {
    let d = bufNew(512)
    let ws = WSAStartup("514", d)
    let fd = socket("2", "1", "6")
    emit fd
}

export func kr_sockbind(fd, hi, lo) {
    let sa = bufNew(16)
    bufSetQwordAt(sa, "0", "0")
    bufSetQwordAt(sa, "8", "0")
    bufSetWordAt(sa, "0", "2")
    bufSetByte(sa, "2", hi)
    bufSetByte(sa, "3", lo)
    let r = bind(fd, sa, "16")
    emit r
}

export func kr_socklisten(fd, backlog) {
    let r = listen(fd, backlog)
    emit r
}

export func kr_sockaccept(fd) {
    let r = accept(fd, "0", "0")
    emit r
}

export func kr_sockrecv(fd, buf, n) {
    let r = recv(fd, buf, n, "0")
    emit r
}

export func kr_socksend(fd, data, n) {
    let r = send(fd, data, n, "0")
    emit r
}

export func kr_sockrecvstr(fd) {
    let b = bufNew(65536)
    let r = recv(fd, b, "65535", "0")
    let n = toInt(r)
    if n <= 0 { emit "" }
    bufSetByte(b, n, "0")
    emit bufStr(b)
}

export func kr_sockclose(fd) {
    let r = closesocket(fd)
    emit r
}

export func kr_sockconnect(fd, a, b, c, d, hi, lo) {
    let sa = bufNew(16)
    bufSetQwordAt(sa, "0", "0")
    bufSetQwordAt(sa, "8", "0")
    bufSetWordAt(sa, "0", "2")
    bufSetByte(sa, "2", hi)
    bufSetByte(sa, "3", lo)
    bufSetByte(sa, "4", a)
    bufSetByte(sa, "5", b)
    bufSetByte(sa, "6", c)
    bufSetByte(sa, "7", d)
    let r = connect(fd, sa, "16")
    emit r
}

export func kr_socksendfd(fd, data, n, passfd) {
    let r = send(fd, data, n, "0")
    emit r
}

export func kr_sockrecvfd(fd, buf, maxlen, fdsbuf) {
    let r = recv(fd, buf, maxlen, "0")
    emit r
}

export func kr_unixconnect(path) {
    // Windows has no AF_UNIX display sockets; ENOENT-compatible contract.
    emit "-2"
}

// ── fd / memfd / pty compatibility ────────────────────────────────────

export func kr_memfdcreate(size) {
    let p = bufNew(size)
    emit ptrToInt(p)
}

export func kr_mmapshared(fd, size) {
    let p = intToPtr(fd)
    emit p
}

export func kr_fdwrite(fd, data, n) {
    let f = toInt(fd)
    if f >= 200 && f <= 299 {
        let chunk = substring(data, 0, toInt(n))
        writeFile("kr_pty_200.tmp", chunk)
        emit n
    }
    let ptr = intToPtr(fd)
    let count = toInt(n)
    let i = 0
    while i < count {
        let ch = substring(data, i, i + 1)
        bufSetByte(ptr, i, charCode(ch))
        i = i + 1
    }
    emit n
}

export func kr_fdread(fd, maxlen) {
    let f = toInt(fd)
    if f >= 200 && f <= 299 {
        let content = readFile("kr_pty_200.tmp")
        let n = toInt(maxlen)
        if len(content) < n { n = len(content) }
        emit substring(content, 0, n)
    }
    let ptr = intToPtr(fd)
    let n = toInt(maxlen)
    let s = ""
    let i = 0
    while i < n {
        let b = toInt(bufGetByte(ptr, i))
        if b == 0 { i = n } else { s = s + fromCharCode(b)  i = i + 1 }
    }
    emit s
}

export func kr_fdreadn(fd, buf, n) {
    let r = recv(fd, buf, n, "0")
    emit r
}

export func kr_fdclose(fd) {
    let f = toInt(fd)
    if f >= 200 && f <= 299 { emit "0" }
    if f > 1000000 { emit "0" }
    let r = closesocket(fd)
    emit "0"
}

export func kr_fdsetnonblock(fd) {
    emit "0"
}

export func kr_ptymaster(path) {
    emit "200"
}

export func kr_ptyslavename(fd) {
    emit "/dev/pts/" + (toInt(fd) - 200)
}

export func kr_ptysetsize(fd, rows, cols) {
    emit "0"
}

export func kr_ptyioctl(fd, req, ws) {
    bufSetWordAt(ws, "0", "24")
    bufSetWordAt(ws, "2", "80")
    emit "0"
}

export func kr_ptyforkexec(slave, cmd) {
    emit "300"
}

export func kr_waitchild(pid) {
    if toInt(pid) >= 300 { emit "1" }
    emit "0"
}

export func kr_procalive(pid) {
    if toInt(pid) >= 300 { emit "0" }
    emit "1"
}

// ── Threads / atomics (real OS thread via Win32 CreateThread) ─────────

export func kr_atomicinc(cell) {
    let raw = intToPtr(cell)
    let v = InterlockedIncrement64(raw)
    emit ptrToInt(v)
}

export func kr_secthreadspawn(start, cell) {
    let tidbuf = bufNew(8)
    let z = intToPtr("0")
    let h = CreateThread(z, z, start, cell, z, tidbuf)
    emit ptrToInt(h)
}

export func kr_secthreadjoin(h) {
    let r = WaitForSingleObject(h, "-1")
    let c = CloseHandle(h)
    emit "0"
}

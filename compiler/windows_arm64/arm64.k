// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// compiler/windows_arm64/arm64.k — Krypton IR to Windows ARM64 PE emitter.
//
// Cross backend (same pattern as linux_aarch64/elf.k): built by the macOS
// or Linux seed, runs on the build host, emits Windows ARM64 PE. Reads
// Krypton IR (arg 0), writes PE (arg 1).
//
// STATUS: Milestone 0 COMPLETE — PE container + import thunk proven by
// execution in a Windows 11 ARM64 guest (exit code 42). The emitted
// image ignores the IR and its entry point calls ExitProcess(42) via a
// kernel32 import, proving: PE32+ structure (Machine ARM64),
// .text/.rdata sections, import directory + IAT thunk (adrp/ldr/br), and the
// macOS-seed -> host-emitter bootstrap ladder. Loader quirks are
// documented in README.md (SizeOfCode>=SizeOfHeaders, MSVC-default
// security-cookie placeholder, null-terminated ILT/IAT). Next: M1 IR
// lowering ported from linux_aarch64/elf.k (A64 encoders, x19/x20 frame
// model) retargeted to the Windows ARM64 ABI + PE imports/relocations,
// growing to the driver, krypton_rt.dll, and kr.exe. Goal: native
// Windows ARM64 toolchain (Objective-K on Windows ARM rides on top).
// Memory management + GC MUST match the Linux/macOS stage-6 model
// (16B headers [next][size|mark63], bump arena + alloc list, freelist
// first-fit reuse, conservative mark-sweep over stack/globals/shadow
// stack, threshold-triggered collection, stack-safe alloc wrappers,
// separate raw allocator, no moving) — see README.md in this directory.

let HEX = "0123456789ABCDEF"

// ── byte helpers (bytes as "xHH" hex pairs, assembled for writeBytes) ──

func hb(n) {
    let v = n
    if v < 0 { v = v + 256 }
    if v > 255 { v = v % 256 }
    emit "x" + HEX[v / 16] + HEX[v % 16]
}

func w16le(v) { emit hb(v % 256) + hb((v / 256) % 256) }
func w32le(v) { emit w16le(v % 65536) + w16le((v / 65536) % 65536) }
func w64le(lo, hi) { emit w32le(lo) + w32le(hi) }

// one 32-bit A64 instruction as high16:low16, little-endian (cf. elf.k).
func wordHL(hi16, lo16) {
    emit hb(lo16 % 256) + hb((lo16 / 256) % 256) + hb(hi16 % 256) + hb((hi16 / 256) % 256)
}

func zeros(n) {
    let s = ""
    let i = 0
    while i < n { s = s + "x00"  i = i + 1 }
    emit s
}

func asc(s) {
    let out = ""
    let i = 0
    while i < len(s) { out = out + hb(charCode(s[i]))  i = i + 1 }
    emit out
}

func hexNib(c) {
    let v = charCode(c)
    if v >= 48 && v <= 57 { emit v - 48 }
    emit v - 55
}

func byteAt(hex, idx) {
    let p = idx * 3
    emit hexNib(hex[p + 1]) * 16 + hexNib(hex[p + 2])
}

// Standard PE checksum over a "xHH"-hex image: sum of u16 LE words
// (checksum field at file offset 0xD8 skipped), folded to 16 bits,
// plus the file size. Sum stays well under the int ceiling here.
func peChecksum(hex) {
    let nbytes = len(hex) / 3
    let sum = 0
    let i = 0
    while i + 1 < nbytes {
        if i != 216 && i != 218 {
            sum = sum + byteAt(hex, i) + byteAt(hex, i + 1) * 256
        }
        i = i + 2
    }
    if nbytes % 2 == 1 { sum = sum + byteAt(hex, nbytes - 1) }
    while sum > 65535 { sum = (sum % 65536) + sum / 65536 }
    emit sum + nbytes
}

// ── PE layout constants (Milestone 0) ────────────────────────────────
// File: headers 0x400 @0x000 | .text 0x200 @0x400 (RVA 0x1000)
//       .rdata 0x200 @0x600 (RVA 0x2000) | .pdata 0x200 @0x800 (RVA 0x3000)
//       .reloc 0x200 @0xA00 (RVA 0x4000) | .data 0x200 @0xC00 (RVA 0x5000)
// .rdata: ILT[2]@+0x00 IAT[2]@+0x10 descriptors@+0x20 hintname@+0x48
//         dllname@+0x56 loadcfg@+0x68 (152B); cookie qword in .data

func emitPE(csum) {
    // DOS header: MZ + e_lfanew=0x80 at 0x3C, padded to 0x80.
    let dos = "x4D" + "x5A" + zeros(58) + w32le(128) + zeros(64)
    // PE signature + COFF header (Machine=ARM64 0xAA64, 5 sections).
    let coff = asc("PE") + "x00" + "x00"
        + w16le(0xAA64) + w16le(5) + w32le(0) + w32le(0) + w32le(0)
        + w16le(240) + w16le(0x0022)
    // Optional header PE32+ (112 bytes fixed + 16 data directories).
    // NOTE: SizeOfCode (0x400) must be >= SizeOfHeaders (0x400): the loader
    // rejects images where SizeOfCode < SizeOfHeaders (STATUS_INVALID_IMAGE_FORMAT
    // during exception-table initialization).
    let opt = w16le(0x20B) + hb(14) + hb(38)
        + w32le(0x400) + w32le(0x800) + w32le(0)
        + w32le(0x1000) + w32le(0x1000)
        + w64le(0x40000000, 1)
        + w32le(0x1000) + w32le(0x200)
        + w16le(10) + w16le(0) + w16le(10) + w16le(0) + w16le(10) + w16le(0)
        + w32le(0)
        + w32le(0x6000) + w32le(0x400) + w32le(csum)
        + w16le(3) + w16le(0x8160)
        + w64le(0x100000, 0) + w64le(0x100000, 0) + w64le(0x100000, 0) + w64le(0x1000, 0)
        + w32le(0) + w32le(16)
        + w32le(0) + w32le(0)
        + w32le(0x2020) + w32le(40)
        + w32le(0) + w32le(0)
        + w32le(0x3000) + w32le(8)
        + w32le(0) + w32le(0)
        + w32le(0x4000) + w32le(14)
        + zeros(4 * 8)
        + w32le(0x2068) + w32le(152)
        + zeros(5 * 8)
    // Section headers.
    let sText = asc(".text") + zeros(3)
        + w32le(0x200) + w32le(0x1000) + w32le(0x200) + w32le(0x400)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(0x60000020)
    let sRdata = asc(".rdata") + zeros(2)
        + w32le(0x200) + w32le(0x2000) + w32le(0x200) + w32le(0x600)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(0x40000040)
    // Exception directory (.pdata) is REQUIRED for ARM64 images to load.
    let sPdata = asc(".pdata") + zeros(2)
        + w32le(0x200) + w32le(0x3000) + w32le(0x200) + w32le(0x800)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(0x40000040)
    let sReloc = asc(".reloc") + zeros(2)
        + w32le(0x200) + w32le(0x4000) + w32le(0x200) + w32le(0xA00)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(0x42000040)
    // .data holds the security cookie qword: the loader writes it during
    // process init, so it must live in a WRITABLE section (not .rdata).
    let sData = asc(".data") + zeros(3)
        + w32le(0x200) + w32le(0x5000) + w32le(0x200) + w32le(0xC00)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + hb(0x40) + hb(0) + hb(0) + hb(0xC0)
    let headers = dos + coff + opt + sText + sRdata + sPdata + sReloc + sData + zeros(432)

    // .text: entry movz w0,#42; bl thunk; nop; thunk: adrp x16,.rdata page;
    // ldr x16,[x16,#0x10]; br x16   (IAT[0] is ExitProcess at .rdata+0x10, and the
    // thunk at .text+0x0C is in the same page as the entry, so the adrp
    // page delta from the thunk PC is exactly one page).
    let code = wordHL(0x5280, 0x0540)
        + wordHL(0x9400, 0x0002)
        + wordHL(0xD503, 0x201F)
        + wordHL(0xB000, 0x0010)
        + wordHL(0xF940, 0x0A10)
        + wordHL(0xD61F, 0x0200)
        + wordHL(0xD65F, 0x03C0)
        + zeros(512 - 28)

    // .rdata: ILT[2]@+0x00 IAT[2]@+0x10 descriptors@+0x20 hintname@+0x48
    //         dllname@+0x56 loadcfg@+0x68 (152B); cookie qword in .data.
    //         ILT/IAT MUST be null-terminated: the loader walks thunks
    //         until a zero entry (missing terminators corrupt resolution).
    // Windows 11 ARM64 loader requires .reloc + LoadConfig presence.
    let rdata = w64le(0x2048, 0) + w64le(0, 0)
        + w64le(0x2048, 0) + w64le(0, 0)
        + w32le(0x2000) + w32le(0) + w32le(0) + w32le(0x2056) + w32le(0x2010)
        + zeros(20)
        + w16le(0) + asc("ExitProcess") + "x00"
        + asc("kernel32.dll") + "x00"
        + zeros(5)
        + w32le(152) + w32le(0) + w16le(0) + w16le(0)
        + w32le(0) + w32le(0) + w32le(0)
        + w64le(0, 0) + w64le(0, 0) + w64le(0, 0) + w64le(0, 0) + w64le(0, 0) + w64le(0, 0)
        + w32le(0) + w16le(0) + w16le(0)
        + w64le(0, 0)
        + w64le(0x40005000, 1)
        + w64le(0, 0) + w64le(0, 0)
        + w64le(0x40001018, 1) + w64le(0x40001018, 1) + w64le(0, 0) + w64le(0, 0)
        + w32le(0) + w32le(0)
        + w64le(0, 0)
    let rdataPad = 512 - (104 + 160)
    rdata = rdata + zeros(rdataPad)

    // .pdata: ARM64 records are 8 bytes {BeginAddress, UnwindInfoAddress}
    // (EndAddress is the next entry's BeginAddress; NOT x64's 12-byte
    // layout). One entry covering .text from 0x1000, then a minimal
    // UNWIND_INFO (version 1, no prolog, no codes, no frame reg).
    let pdata = w32le(0x1000) + w32le(0x3008)
        + "x01" + "x00" + "x00" + "x00"
        + zeros(512 - 12)

    // .reloc: DIR64 entries for the three absolute VAs stored in the load
    // config (SecurityCookie +0x58, GuardCFCheck +0x70, GuardDispatch
    // +0x78 — all on .rdata page 0x2000 at offsets 0xC0/0xD8/0xE0).
    // The loader rebases the image (DYNAMIC_BASE) and applies these during
    // mapping; stale VAs fail process initialization (C000007B).
    let reloc = w32le(0x2000) + w32le(14) + w16le(0xA0C0) + w16le(0xA0D8) + w16le(0xA0E0) + zeros(512 - 14)

    // .data: security cookie qword at +0 (VA 0x140005000, referenced from
    // the load config). The loader's cookie initializer requires the
    // on-disk placeholder to equal the standard MSVC default
    // 0x00002B992DDFA232, otherwise initialization fails (C000007B).
    let data = w64le(0x2DDFA232, 0x2B99) + zeros(504)

    emit headers + code + rdata + pdata + reloc + data
}

// ── M1: IR lowering subset (ported from linux_aarch64/elf.k) ───────
// Frame model identical to elf.k: x19 = locals base (frame on sp),
// x20 = operand-stack pointer (grows down, 16-byte slots), GB (in .data)
// holds the __main__ frame pointer at +216 for globals. Absolute
// addresses in elf.k (load base 0x7F000000) become ADRP+ADD PC-relative
// sequences here (same 2-instruction size, so op byte sizes carry over).
// Supported ops: FUNC/END/PARAM/LOCAL/PUSH(imm,str)/FUNCPTR/LOAD/STORE/
// POP/ADD/SUB/MUL/DIV/MOD/LT/GT/LTE/GTE/EQ/NEQ/NOT/NEG/STRUCTNEW/LABEL/
// JUMP/JUMPIF/JUMPIFNOT/CALL(user funcs + bitAnd/bitOr/bitXor/bitNot/shl/shr)/
// BUILTIN exit/RETURN. Integer semantics only (no coerce/boxing/GC yet —
// M2). Unsupported ops fail loudly at sizing time.

func e_movz(rd, imm)   { let p = imm * 32 + rd  emit wordHL(53888 + p / 65536, p % 65536) }
func e_movk16(rd, imm) { let p = imm * 32 + rd  emit wordHL(62112 + p / 65536, p % 65536) }
func e_movk32(rd, imm) { let p = imm * 32 + rd  emit wordHL(62144 + p / 65536, p % 65536) }
func e_movk48(rd, imm) { let p = imm * 32 + rd  emit wordHL(62176 + p / 65536, p % 65536) }
func e_addi(rd, rn, imm) { let p = imm * 1024 + rn * 32 + rd  emit wordHL(37120 + p / 65536, p % 65536) }
func e_subi(rd, rn, imm) { let p = imm * 1024 + rn * 32 + rd  emit wordHL(53504 + p / 65536, p % 65536) }
func e_str0(rt, rn)  { let p = rn * 32 + rt  emit wordHL(63744, p) }
func e_ldr0(rt, rn)  { let p = rn * 32 + rt  emit wordHL(63808, p) }
func e_strIdx(rt, rn, slot) { let p = slot * 2048 + rn * 32 + rt  emit wordHL(63744 + p / 65536, p % 65536) }
func e_ldrIdx(rt, rn, slot) { let p = slot * 2048 + rn * 32 + rt  emit wordHL(63808 + p / 65536, p % 65536) }
func e_addr(rd, rn, rm) { emit wordHL(35584 + rm, rn * 32 + rd) }
func e_subr(rd, rn, rm) { emit wordHL(51968 + rm, rn * 32 + rd) }
func e_mul(rd, rn, rm)  { let p = 31744 + rn * 32 + rd  emit wordHL(39680 + rm + p / 65536, p % 65536) }
func e_sdiv(rd, rn, rm) { let p = 3072 + rn * 32 + rd   emit wordHL(39616 + rm + p / 65536, p % 65536) }
func e_msub(rd, rn, rm, ra) { let p = 32768 + ra * 1024 + rn * 32 + rd  emit wordHL(39680 + rm + p / 65536, p % 65536) }
func e_cmp(rn, rm)   { let p = rn * 32 + 31  emit wordHL(60160 + rm + p / 65536, p % 65536) }
func e_cmpi0(rn) { let p = rn * 32 + 31  emit wordHL(61696 + p / 65536, p % 65536) }
func e_cset(rd, cc) { let p = 2016 + cc * 4096 + rd  emit wordHL(39583 + p / 65536, p % 65536) }
func e_and(rd, rn, rm) { emit wordHL(35328 + rm, rn * 32 + rd) }
func e_orr(rd, rn, rm) { emit wordHL(43520 + rm, rn * 32 + rd) }
func e_eor(rd, rn, rm) { emit wordHL(51712 + rm, rn * 32 + rd) }
func e_orn(rd, rn, rm) { emit wordHL(43552 + rm, rn * 32 + rd) }
func e_lslv(rd, rn, rm) { let p = 8192 + rn * 32 + rd  emit wordHL(39616 + rm + p / 65536, p % 65536) }
func e_lsrv(rd, rn, rm) { let p = 9216 + rn * 32 + rd  emit wordHL(39616 + rm + p / 65536, p % 65536) }
func e_movr(rd, rm)  { let p = 992 + rd  emit wordHL(43520 + rm + p / 65536, p % 65536) }
func e_str8(rt, rn, off8) { let p = off8 * 1024 + rn * 32 + rt  emit wordHL(63744 + p / 65536, p % 65536) }
func e_ldr8(rt, rn, off8) { let p = off8 * 1024 + rn * 32 + rt  emit wordHL(63808 + p / 65536, p % 65536) }
func e_ret() { emit wordHL(54879, 960) }
func e_nop() { emit wordHL(54531, 8223) }
func e_b(dsp)  { let q = dsp / 4  if q < 0 { q = q + 67108864 }  emit wordHL(5120 + q / 65536, q % 65536) }
func e_bl(dsp) { let q = dsp / 4  if q < 0 { q = q + 67108864 }  emit wordHL(37888 + q / 65536, q % 65536) }
func e_br(rm)  { emit wordHL(54815, rm * 32) }
func e_cbz(rt, dsp)  { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + rt  emit wordHL(46080 + p / 65536, p % 65536) }
func e_cbnz(rt, dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + rt  emit wordHL(46336 + p / 65536, p % 65536) }
func e_ldrw0(rt, rn) { emit wordHL(47424, rn * 32 + rt) }   // ldr Wt,[Xn] (imm0)
func e_ldrbO(wt, xn, xm) { let p = 26624 + xn * 32 + wt  emit wordHL(14432 + xm + p / 65536, p % 65536) } // ldrb Wt,[Xn,Xm]

// adrp Rd, page(target) from instruction at RVA insnOff (image-relative offs).
func e_adrp(rd, insnOff, targetOff) {
    let pcPage = insnOff - (insnOff % 4096)
    let tgPage = targetOff - (targetOff % 4096)
    let imm = (tgPage - pcPage) / 4096
    if imm < 0 { imm = imm + 2097152 }
    let immlo = imm % 4
    let immhi = (imm - immlo) / 4
    let p = immlo * 536870912 + immhi * 32 + rd
    emit wordHL(0x9000 + p / 65536, p % 65536)
}
// rd = targetOff (image-relative): adrp + add (2 insns, like elf movz+movk).
func e_loadAbs(rd, insnOff, targetOff) {
    emit e_adrp(rd, insnOff, targetOff) + e_addi(rd, rd, targetOff % 4096)
}
// ldr Xt,[Xt,#imm] with imm a multiple of 8, imm<4096 (for IAT thunk loads).
func e_ldrOff(rd, imm) {
    let p = (imm / 8) * 1024 + rd * 32 + rd
    emit wordHL(0xF940 + p / 65536, p % 65536)
}

func c_push() { emit e_subi(20, 20, 16) + e_str0(0, 20) }
func c_pop0() { emit e_ldr0(0, 20) + e_addi(20, 20, 16) }
func c_pop1() { emit e_ldr0(1, 20) + e_addi(20, 20, 16) }
func c_loadImm(v) {
    let lo = v % 65536
    if lo < 0 { lo = lo + 65536 }
    let hi = ((v - lo) / 65536) % 65536
    if hi < 0 { hi = hi + 65536 }
    if v < 0 {
        let c = e_movz(0, lo) + e_movk16(0, hi) + e_movk32(0, 65535)
        emit c + e_movk48(0, 65535)
    }
    emit e_movz(0, lo) + e_movk16(0, hi)
}
func parseImm(s) {
    let i = 0
    let neg = 0
    if len(s) > 0 && s[0] == "-" { neg = 1  i = 1 }
    let v = 0
    while i < len(s) {
        v = v * 10 + (charCode(s[i]) - 48)
        i = i + 1
    }
    if neg == 1 { v = 0 - v }
    emit v
}
func immBytes(s) {
    if len(s) > 0 && s[0] == "-" { emit "24" }
    emit "16"
}

// ── IR text helpers (verbatim from elf.k) ──
func opcode(ln) {
    let p = indexOf(ln, " ")
    if p < 0 { emit ln }
    emit substring(ln, 0, toInt(p))
}
func operand(ln) {
    let p = indexOf(ln, " ")
    if p < 0 { emit "" }
    emit substring(ln, toInt(p) + 1, len(ln))
}
func isStrPush(ln) {
    if startsWith(ln, "PUSH \"") { emit "1" }
    emit "0"
}
func decodeStr(s) {
    let nl = fromCharCode("10")
    let tab = fromCharCode("9")
    let cr = fromCharCode("13")
    let bs = fromCharCode("92")
    let dq = fromCharCode("34")
    let out = sbNew()
    let i = 0
    while i < len(s) {
        if s[i] == "\\" && i + 1 < len(s) {
            let c = s[i + 1]
            if c == "n" { out = sbAppend(out, nl) }
            else if c == "t" { out = sbAppend(out, tab) }
            else if c == "r" { out = sbAppend(out, cr) }
            else if c == "\\" { out = sbAppend(out, bs) }
            else if c == "\"" { out = sbAppend(out, dq) }
            else if c == "0" { }
            else { out = sbAppend(out, c) }
            i += 2
        } else {
            out = sbAppend(out, s[i])
            i += 1
        }
    }
    emit sbToString(out)
}
func quoted(ln) {
    let q1 = indexOf(ln, "\"")
    emit decodeStr(substring(ln, toInt(q1) + 1, len(ln) - 1))
}
func headName(ln) {
    let rest = operand(ln)
    let p = indexOf(rest, " ")
    if p < 0 { emit rest }
    emit substring(rest, 0, toInt(p))
}
func funcArgc(ln) {
    let rest = operand(ln)
    let p = indexOf(rest, " ")
    if p < 0 { emit "0" }
    emit substring(rest, toInt(p) + 1, len(rest))
}
func countLocals(ir, fStart, globalTab, isMain) {
    let n = toInt(lineCount(ir))
    let i = fStart + 1
    let c = 0
    let seen = ""
    let declared = ""
    while i < n {
        let ln = getLine(ir, i)
        let op = opcode(ln)
        if op == "FUNC" { emit c + "" }
        if op == "END"  { emit c + "" }
        if op == "PARAM" || op == "LOCAL" || op == "LOAD" || op == "STORE" {
            let nm = operand(ln)
            if op == "PARAM" || op == "LOCAL" { declared = declared + "\n" + nm + " " }
            let add = "1"
            if isMain == "0" && (op == "LOAD" || op == "STORE") && tabHas(globalTab, nm) == "1" && indexOf(declared, "\n" + nm + " ") < 0 { add = "0" }
            if add == "1" && indexOf(seen, "\n" + nm + " ") < 0 {
                seen = seen + "\n" + nm + " "
                c = c + 1
            }
        }
        i = i + 1
    }
    emit c + ""
}
func tabHas(tab, name) {
    if indexOf(tab, "\n" + name + " ") >= 0 { emit "1" }
    emit "0"
}
func tabLookup(tab, name) {
    let p = toInt(indexOf(tab, "\n" + name + " "))
    if p < 0 { emit "0" }
    let vs = p + len(name) + 2
    let n = len(tab)
    let e = vs
    let stop = 0
    while e < n && stop == 0 {
        if tab[e] == "\n" { stop = 1 }
        else { e = e + 1 }
    }
    emit substring(tab, vs, e)
}
func labelAbsOffset(tab, name) { emit tabLookup(tab, name) }
func funcVaddrOf(tab, name) { emit tabLookup(tab, name) }
func buildSlots(ir, fStart, globalTab, isMain) {
    let i = fStart + 1
    let slot = 0
    let out = sbNew()
    let seen = ""
    let declared = ""
    let keep = 1
    while keep == 1 {
        let ln = getLine(ir, i)
        let op = opcode(ln)
        if op == "FUNC" { keep = 0 }
        else if op == "END" { keep = 0 }
        else if op == "PARAM" || op == "LOCAL" || op == "LOAD" || op == "STORE" {
            let nm = operand(ln)
            if op == "PARAM" || op == "LOCAL" { declared = declared + "\n" + nm + " " }
            let add = "1"
            if isMain == "0" && (op == "LOAD" || op == "STORE") && tabHas(globalTab, nm) == "1" && indexOf(declared, "\n" + nm + " ") < 0 { add = "0" }
            if add == "1" && indexOf(seen, "\n" + nm + " ") < 0 {
                out = sbAppend(out, "\n" + nm + " " + (slot + ""))
                seen = seen + "\n" + nm + " "
                slot = slot + 1
            }
        }
        i = i + 1
    }
    emit sbToString(out)
}
// M1 op sizes (bytes). Must match emitted sequences in runIR exactly.
func opBytes1(ir, i, scope, globalTab, declared) {
    let ln = getLine(ir, i)
    let op = opcode(ln)
    if op == "FUNC" {
        let extra = 0
        if headName(ln) == "__main__" { extra = 12 }
        emit ((5 + 3 * toInt(funcArgc(ln))) * 4 + extra) + ""
    }
    if op == "PARAM" { emit "0" }
    if op == "LOCAL" { emit "0" }
    if op == "LABEL" { emit "0" }
    if op == "LOAD" || op == "STORE" {
        if scope != "__main__" && tabHas(globalTab, operand(ln)) == "1" && indexOf(declared, "\n" + operand(ln) + " ") < 0 { emit "24" }
        emit "12"
    }
    if op == "PUSH" {
        if isStrPush(ln) == "1" { emit "16" }
        if indexOf(operand(ln), ".") >= 0 { printErr("windows_arm64: float PUSH unsupported in M1\n")  exit(1) }
        emit immBytes(operand(ln))
    }
    if op == "FUNCPTR" { emit "16" }
    if op == "POP" { emit "4" }
    if op == "ADD" || op == "SUB" || op == "MUL" || op == "DIV" { emit "28" }
    if op == "MOD" { emit "32" }
    if op == "LT" || op == "GT" || op == "LTE" || op == "GTE" || op == "EQ" || op == "NEQ" { emit "32" }
    if op == "NOT" { emit "24" }
    if op == "NEG" { emit "20" }
    if op == "STRUCTNEW" { emit "12" }
    if op == "JUMP" { emit "4" }
    if op == "JUMPIF" || op == "JUMPIFNOT" { emit "12" }
    if op == "RETURN" { emit "20" }
    if op == "END" { emit "32" }
    if op == "CALL" {
        let cn = headName(ln)
        if cn == "bitAnd" || cn == "bitOr" || cn == "bitXor" || cn == "shl" || cn == "shr" { emit "28" }
        if cn == "bitNot" { emit "20" }
        emit "4"
    }
    if op == "BUILTIN" {
        if startsWith(operand(ln), "exit") { emit "12" }
        if startsWith(operand(ln), "print ") { emit "128" }
    }
    printErr("windows_arm64: unsupported IR op in M1: " + op + " (line " + (i + "") + ")\n")  exit(1)
}

func roundUpN(n, m) { let r = n % m  if r > 0 { emit n + (m - r) }  emit n }

// Generalized PE writer for IR mode (M0's emitPE is the fixed-layout special case).
func emitPE1(csum, textHx, rdataHx, dataHx, textVa, rdataVa, pdataVa, relocVa, dataVa, dataVsize, impRva, lcRva, relocHx2) {
    let textRaw = roundUpN(len(textHx) / 3, 512)
    let rdataRaw = roundUpN(len(rdataHx) / 3, 512)
    let relocRaw = 512
    let dataRaw = len(dataHx) / 3
    let textPtr = 1024
    let rdataPtr = textPtr + textRaw
    let pdataPtr = rdataPtr + rdataRaw
    let relocPtr = pdataPtr + 512
    let dataPtr = relocPtr + relocRaw
    let sizeImage = dataVa + roundUpN(dataVsize, 4096)
    let sizeCode = textRaw
    if sizeCode < 1024 { sizeCode = 1024 }
    let sizeInit = rdataRaw + 512 + relocRaw + dataRaw
    let relocSize = len(relocHx2) / 3

    let dos = "x4D" + "x5A" + zeros(58) + w32le(128) + zeros(64)
    let coff = asc("PE") + "x00" + "x00"
        + w16le(0xAA64) + w16le(5) + w32le(0) + w32le(0) + w32le(0)
        + w16le(240) + w16le(0x0022)
    let opt = w16le(0x20B) + hb(14) + hb(38)
        + w32le(sizeCode) + w32le(sizeInit) + w32le(0)
        + w32le(textVa) + w32le(textVa)
        + w64le(0x40000000, 1)
        + w32le(0x1000) + w32le(0x200)
        + w16le(10) + w16le(0) + w16le(10) + w16le(0) + w16le(10) + w16le(0)
        + w32le(0)
        + w32le(sizeImage) + w32le(1024) + w32le(csum)
        + w16le(3) + w16le(0x8160)
        + w64le(0x100000, 0) + w64le(0x100000, 0) + w64le(0x100000, 0) + w64le(0x1000, 0)
        + w32le(0) + w32le(16)
        + w32le(0) + w32le(0)
        + w32le(impRva) + w32le(40)
        + w32le(0) + w32le(0)
        + w32le(pdataVa) + w32le(8)
        + w32le(0) + w32le(0)
        + w32le(relocVa) + w32le(relocSize)
        + zeros(4 * 8)
        + w32le(lcRva) + w32le(152)
        + zeros(5 * 8)
    let sText = asc(".text") + zeros(3)
        + w32le(textRaw) + w32le(textVa) + w32le(textRaw) + w32le(textPtr)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(0x60000020)
    let sRdata = asc(".rdata") + zeros(2)
        + w32le(rdataRaw) + w32le(rdataVa) + w32le(rdataRaw) + w32le(rdataPtr)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(0x40000040)
    let sPdata = asc(".pdata") + zeros(2)
        + w32le(512) + w32le(pdataVa) + w32le(512) + w32le(pdataPtr)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(0x40000040)
    let sReloc = asc(".reloc") + zeros(2)
        + w32le(relocRaw) + w32le(relocVa) + w32le(relocRaw) + w32le(relocPtr)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(0x42000040)
    let sData = asc(".data") + zeros(3)
        + w32le(dataVsize) + w32le(dataVa) + w32le(dataRaw) + w32le(dataPtr)
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(3 * 1073741824 + 64)
    let headers = dos + coff + opt + sText + sRdata + sPdata + sReloc + sData + zeros(432)

    let textSec = textHx + zeros(textRaw - len(textHx) / 3)
    let rdataSec = rdataHx + zeros(rdataRaw - len(rdataHx) / 3)
    let pdataSec = w32le(textVa) + w32le(pdataVa + 8)
        + "x01" + "x00" + "x00" + "x00"
        + zeros(512 - 12)
    let relocSec = relocHx2 + zeros(relocRaw - relocSize)
    let dataSec = dataHx + zeros(dataRaw - len(dataHx) / 3)

    emit headers + textSec + rdataSec + pdataSec + relocSec + dataSec
}

func runIR(inFile, outFile) {
    let ir = readFile(inFile)
    let nlines = toInt(lineCount(ir))

    // Layout (image-relative RVAs).
    let RVA_TEXT = 4096
    let STUB = 56
    let DATA_VSIZE = 135168
    let OPTOP_OFF = 131328

    // Pass 1: code size + label/func tables (mirrors elf.k sizing pass).
    let mainStart = 0 - 1
    let i = 0
    while i < nlines {
        let ml = getLine(ir, i)
        if opcode(ml) == "FUNC" && headName(ml) == "__main__" { mainStart = i }
        i = i + 1
    }
    let globalTab = ""
    if mainStart >= 0 { globalTab = buildSlots(ir, mainStart, "", "1") }

    let labelTabB = sbNew()
    let funcTabB = sbNew()
    let aoff = RVA_TEXT + STUB
    let scope = ""
    let declared = ""
    let mainRVA = 0
    let codeSize = 0
    i = 0
    while i < nlines {
        let ln0 = getLine(ir, i)
        let op0 = opcode(ln0)
        if op0 == "FUNC" && headName(ln0) == "__main__" { mainRVA = aoff }
        if op0 == "FUNC" { scope = headName(ln0)  declared = "" }
        if op0 == "PARAM" || op0 == "LOCAL" { declared = declared + "\n" + operand(ln0) + " " }
        if op0 == "LABEL" { labelTabB = sbAppend(labelTabB, "\n" + scope + ":" + operand(ln0) + " " + (aoff + "")) }
        if op0 == "FUNC"  { funcTabB = sbAppend(funcTabB, "\n" + headName(ln0) + " " + (aoff + "")) }
        let bs = toInt(opBytes1(ir, i, scope, globalTab, declared))
        aoff = aoff + bs
        codeSize = codeSize + bs
        i = i + 1
    }
    let labelTab = sbToString(labelTabB)
    let funcTab = sbToString(funcTabB)

    // String literals (in PUSH order, decoded bytes + NUL).
    let strBytes = 0
    i = 0
    while i < nlines {
        let l0 = getLine(ir, i)
        if isStrPush(l0) == "1" { strBytes = strBytes + (len(quoted(l0)) + 1) }
        i = i + 1
    }

    // Section RVAs (must match emitPE1's layout math).
    let textRaw = roundUpN(STUB + codeSize, 512)
    let RVA_RDATA = RVA_TEXT + roundUpN(textRaw, 4096)
    let impOff = strBytes
    if impOff % 8 > 0 { impOff = impOff + (8 - impOff % 8) }
    let lcOff = impOff + 168
    let rdataContent = lcOff + 160
    let rdataRaw = roundUpN(rdataContent, 512)
    let RVA_PDATA = RVA_RDATA + roundUpN(rdataRaw, 4096)
    let RVA_RELOC = RVA_PDATA + 4096
    let RVA_DATA = RVA_RELOC + 4096
    let impRva = RVA_RDATA + impOff
    let lcRva = RVA_RDATA + lcOff
    let iatRva = impRva + 32
    let nlRva = RVA_RDATA + impOff + 158
    let opTopRva = RVA_DATA + OPTOP_OFF

    // Pass 2: emit code.
    let code = sbNew()
    let off = RVA_TEXT + STUB
    let curFName = ""
    let curDeclared = ""
    let frame = 0
    let curSlots = ""
    let strCursor = 0
    i = 0
    while i < nlines {
        let ln = getLine(ir, i)
        let op = opcode(ln)
        if op == "PARAM" || op == "LOCAL" { curDeclared = curDeclared + "\n" + operand(ln) + " " }
        if op == "FUNC" {
            curFName = headName(ln)
            curDeclared = ""
            let isMain = "0"
            if curFName == "__main__" { isMain = "1" }
            curSlots = buildSlots(ir, i, globalTab, isMain)
            let argc = toInt(funcArgc(ln))
            let localCount = toInt(countLocals(ir, i, globalTab, isMain))
            if localCount > 255 { printErr("windows_arm64 function has too many locals\n")  exit(1) }
            frame = localCount * 16
            code = sbAppend(code, e_subi(31, 31, 16) + e_str0(19, 31) + e_str8(30, 31, 1))
            code = sbAppend(code, e_subi(31, 31, frame) + e_addi(19, 31, 0))
            if isMain == "1" {
                code = sbAppend(code, e_loadAbs(9, off + 20, RVA_DATA) + e_str8(19, 9, 27))
            }
            let p = 0
            while p < argc {
                code = sbAppend(code, e_ldr0(0, 20) + e_addi(20, 20, 16) + e_strIdx(0, 19, argc - 1 - p))
                p = p + 1
            }
            off = off + (5 + 3 * argc) * 4
            if isMain == "1" { off = off + 12 }
        }
        if op == "PUSH" {
            if isStrPush(ln) == "1" {
                code = sbAppend(code, e_loadAbs(0, off, RVA_RDATA + strCursor) + c_push())
                strCursor = strCursor + (len(quoted(ln)) + 1)
                off = off + 16
            } else {
                code = sbAppend(code, c_loadImm(parseImm(operand(ln))) + c_push())
                off = off + toInt(immBytes(operand(ln)))
            }
        }
        if op == "FUNCPTR" {
            code = sbAppend(code, e_loadAbs(0, off, toInt(funcVaddrOf(funcTab, operand(ln)))) + c_push())
            off = off + 16
        }
        if op == "STORE" {
            let nm = operand(ln)
            if curFName != "__main__" && tabHas(globalTab, nm) == "1" && indexOf(curDeclared, "\n" + nm + " ") < 0 {
                let gs = toInt(tabLookup(globalTab, nm))
                code = sbAppend(code, c_pop0() + e_loadAbs(9, off + 8, RVA_DATA) + e_ldr8(9, 9, 27) + e_strIdx(0, 9, gs))
                off = off + 24
            } else { code = sbAppend(code, c_pop0() + e_strIdx(0, 19, toInt(tabLookup(curSlots, nm))))  off = off + 12 }
        }
        if op == "LOAD" {
            let nm = operand(ln)
            if curFName != "__main__" && tabHas(globalTab, nm) == "1" && indexOf(curDeclared, "\n" + nm + " ") < 0 {
                let gs = toInt(tabLookup(globalTab, nm))
                code = sbAppend(code, e_loadAbs(9, off, RVA_DATA) + e_ldr8(9, 9, 27) + e_ldrIdx(0, 9, gs) + c_push())
                off = off + 24
            } else { code = sbAppend(code, e_ldrIdx(0, 19, toInt(tabLookup(curSlots, nm))) + c_push())  off = off + 12 }
        }
        if op == "ADD" { code = sbAppend(code, c_pop1() + c_pop0() + e_addr(0, 0, 1) + c_push())  off = off + 28 }
        if op == "SUB" { code = sbAppend(code, c_pop1() + c_pop0() + e_subr(0, 0, 1) + c_push())  off = off + 28 }
        if op == "MUL" { code = sbAppend(code, c_pop1() + c_pop0() + e_mul(0, 0, 1) + c_push())  off = off + 28 }
        if op == "DIV" { code = sbAppend(code, c_pop1() + c_pop0() + e_sdiv(0, 0, 1) + c_push())  off = off + 28 }
        if op == "MOD" { code = sbAppend(code, c_pop1() + c_pop0() + e_sdiv(2, 0, 1) + e_msub(0, 2, 1, 0) + c_push())  off = off + 32 }
        if op == "LT"  { code = sbAppend(code, c_pop1() + c_pop0() + e_cmp(0, 1) + e_cset(0, 10) + c_push())  off = off + 32 }
        if op == "GT"  { code = sbAppend(code, c_pop1() + c_pop0() + e_cmp(0, 1) + e_cset(0, 13) + c_push())  off = off + 32 }
        if op == "LTE" { code = sbAppend(code, c_pop1() + c_pop0() + e_cmp(0, 1) + e_cset(0, 12) + c_push())  off = off + 32 }
        if op == "GTE" { code = sbAppend(code, c_pop1() + c_pop0() + e_cmp(0, 1) + e_cset(0, 11) + c_push())  off = off + 32 }
        if op == "EQ"  { code = sbAppend(code, c_pop1() + c_pop0() + e_cmp(0, 1) + e_cset(0, 1) + c_push())  off = off + 32 }
        if op == "NEQ" { code = sbAppend(code, c_pop1() + c_pop0() + e_cmp(0, 1) + e_cset(0, 0) + c_push())  off = off + 32 }
        if op == "NOT" { code = sbAppend(code, c_pop0() + e_cmpi0(0) + e_cset(0, 1) + c_push())  off = off + 24 }
        if op == "NEG" { code = sbAppend(code, c_pop0() + e_subr(0, 31, 0) + c_push())  off = off + 20 }
        if op == "STRUCTNEW" { code = sbAppend(code, e_movz(0, 0) + c_push())  off = off + 12 }
        if op == "POP" { code = sbAppend(code, e_addi(20, 20, 16))  off = off + 4 }
        if op == "JUMP" { code = sbAppend(code, e_b(toInt(labelAbsOffset(labelTab, curFName + ":" + operand(ln))) - off))  off = off + 4 }
        if op == "JUMPIFNOT" { code = sbAppend(code, c_pop0() + e_cbz(0, toInt(labelAbsOffset(labelTab, curFName + ":" + operand(ln))) - (off + 8)))  off = off + 12 }
        if op == "JUMPIF" { code = sbAppend(code, c_pop0() + e_cbnz(0, toInt(labelAbsOffset(labelTab, curFName + ":" + operand(ln))) - (off + 8)))  off = off + 12 }
        if op == "CALL" {
            let cn = headName(ln)
            if cn == "bitAnd" { code = sbAppend(code, c_pop1() + c_pop0() + e_and(0, 0, 1) + c_push())  off = off + 28 }
            else if cn == "bitOr"  { code = sbAppend(code, c_pop1() + c_pop0() + e_orr(0, 0, 1) + c_push())  off = off + 28 }
            else if cn == "bitXor" { code = sbAppend(code, c_pop1() + c_pop0() + e_eor(0, 0, 1) + c_push())  off = off + 28 }
            else if cn == "bitNot" { code = sbAppend(code, c_pop0() + e_orn(0, 31, 0) + c_push())  off = off + 20 }
            else if cn == "shl" { code = sbAppend(code, c_pop1() + c_pop0() + e_lslv(0, 0, 1) + c_push())  off = off + 28 }
            else if cn == "shr" { code = sbAppend(code, c_pop1() + c_pop0() + e_lsrv(0, 0, 1) + c_push())  off = off + 28 }
            else {
                if tabHas(funcTab, cn) == "0" { printErr("windows_arm64: CALL to unknown function (M1): " + cn + "\n")  exit(1) }
                code = sbAppend(code, e_bl(toInt(funcVaddrOf(funcTab, cn)) - off))  off = off + 4
            }
        }
        if op == "BUILTIN" {
            let b = operand(ln)
            if startsWith(b, "exit") { code = sbAppend(code, c_pop0() + e_bl((RVA_TEXT + 20) - (off + 8)))  off = off + 12 }
            if startsWith(b, "print ") {
                // pop str->x12; handle=GetStdHandle(-11)->x13; len loop in x2;
                // WriteFile(handle,str,len,&written,0); WriteFile(handle,"\n",1,...);
                // x0=len; push. 128 bytes (32 insns) — sizing table must match.
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0() + e_movr(12, 0))
                kc = sbAppend(kc, e_movz(0, 65525) + e_movk16(0, 65535))
                kc = sbAppend(kc, e_bl((RVA_TEXT + 32) - (off + 20)))
                kc = sbAppend(kc, e_movr(13, 0) + e_movz(2, 0))
                kc = sbAppend(kc, e_ldrbO(3, 12, 2) + e_cbz(3, 12) + e_addi(2, 2, 1) + e_b(0 - 12))
                kc = sbAppend(kc, e_movr(14, 2) + e_movr(0, 13) + e_movr(1, 12))
                kc = sbAppend(kc, e_subi(31, 31, 16) + e_movr(3, 31) + e_movz(4, 0))
                kc = sbAppend(kc, e_bl((RVA_TEXT + 44) - (off + 72)))
                kc = sbAppend(kc, e_addi(31, 31, 16) + e_movr(0, 13))
                kc = sbAppend(kc, e_loadAbs(1, off + 84, nlRva) + e_movz(2, 1))
                kc = sbAppend(kc, e_subi(31, 31, 16) + e_movr(3, 31) + e_movz(4, 0))
                kc = sbAppend(kc, e_bl((RVA_TEXT + 44) - (off + 108)))
                kc = sbAppend(kc, e_addi(31, 31, 16) + e_movr(0, 14) + c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 128
            }
        }
        if op == "RETURN" { code = sbAppend(code, e_addi(31, 31, frame) + e_ldr0(19, 31) + e_ldr8(30, 31, 1) + e_addi(31, 31, 16) + e_ret())  off = off + 20 }
        if op == "END"    { code = sbAppend(code, e_movz(0, 0) + c_push() + e_addi(31, 31, frame) + e_ldr0(19, 31) + e_ldr8(30, 31, 1) + e_addi(31, 31, 16) + e_ret())  off = off + 32 }
        i = i + 1
    }
    if off != RVA_TEXT + STUB + codeSize { printErr("windows_arm64 code size mismatch: " + (off + "") + " != " + ((RVA_TEXT + STUB + codeSize) + "") + "\n")  exit(1) }
    let codeHx = sbToString(code)

    // Entry stub (56B): x20=&opTop; bl __main__; w0=[x20]; bl thunk0(ExitProcess);
    // thunk0/1/2: adrp x16,.rdata; ldr x16,[x16,#iatOff]; br x16 (ExitProcess,
    // GetStdHandle, WriteFile thunks).
    let stub = e_adrp(20, RVA_TEXT, opTopRva) + e_addi(20, 20, opTopRva % 4096)
    if mainRVA > 0 {
        stub = stub + e_bl(mainRVA - (RVA_TEXT + 8)) + e_ldrw0(0, 20)
    } else {
        stub = stub + e_movz(0, 0) + e_nop()
    }
    stub = stub + e_bl(4) + e_adrp(16, RVA_TEXT + 20, iatRva) + e_ldrOff(16, iatRva % 4096) + e_br(16)
    stub = stub + e_adrp(16, RVA_TEXT + 32, iatRva) + e_ldrOff(16, (iatRva % 4096) + 8) + e_br(16)
    stub = stub + e_adrp(16, RVA_TEXT + 44, iatRva) + e_ldrOff(16, (iatRva % 4096) + 16) + e_br(16)
    let textHx = stub + codeHx

    // .rdata: strings, imports block (104B), load config (160B emitted, 152 declared).
    let strHx = ""
    i = 0
    while i < nlines {
        let l1 = getLine(ir, i)
        if isStrPush(l1) == "1" { strHx = strHx + asc(quoted(l1)) + "x00" }
        i = i + 1
    }
    let hint0Rva = impRva + 104
    let hint1Rva = impRva + 118
    let hint2Rva = impRva + 133
    let dllRva = impRva + 145
    let impHx = w64le(hint0Rva, 0) + w64le(hint1Rva, 0) + w64le(hint2Rva, 0) + w64le(0, 0)
        + w64le(hint0Rva, 0) + w64le(hint1Rva, 0) + w64le(hint2Rva, 0) + w64le(0, 0)
        + w32le(impRva) + w32le(0) + w32le(0) + w32le(dllRva) + w32le(iatRva)
        + zeros(20)
        + w16le(0) + asc("ExitProcess") + "x00"
        + w16le(0) + asc("GetStdHandle") + "x00"
        + w16le(0) + asc("WriteFile") + "x00"
        + asc("kernel32.dll") + "x00"
        + hb(10)
        + zeros(9)
    let lcHx = w32le(152) + w32le(0) + w16le(0) + w16le(0)
        + w32le(0) + w32le(0) + w32le(0)
        + w64le(0, 0) + w64le(0, 0) + w64le(0, 0) + w64le(0, 0) + w64le(0, 0) + w64le(0, 0)
        + w32le(0) + w16le(0) + w16le(0)
        + w64le(0, 0)
        + w64le(1073741824 + RVA_DATA, 1)
        + w64le(0, 0) + w64le(0, 0)
        + w64le(1073741824 + RVA_TEXT + 24, 1) + w64le(1073741824 + RVA_TEXT + 24, 1) + w64le(0, 0) + w64le(0, 0)
        + w32le(0) + w32le(0)
        + w64le(0, 0)
    // Note: w64abs splits absolute VAs into (lo,hi) 32-bit halves.
    let rdataHx = strHx + zeros(impOff - strBytes) + impHx + lcHx

    // .reloc: DIR64 blocks for the three LC absolute VAs (grouped by page).
    let f1 = lcRva + 88
    let f2 = lcRva + 112
    let f3 = lcRva + 120
    let relocHx = ""
    let seenPg = ""
    let fi = 0
    while fi < 3 {
        let fr = f1
        if fi == 1 { fr = f2 }
        if fi == 2 { fr = f3 }
        let fp = fr - (fr % 4096)
        if indexOf(seenPg, "\n" + (fp + "") + " ") < 0 {
            seenPg = seenPg + "\n" + (fp + "") + " "
            let cnt = 0
            let fj = 0
            while fj < 3 {
                let fr2 = f1
                if fj == 1 { fr2 = f2 }
                if fj == 2 { fr2 = f3 }
                if fr2 - (fr2 % 4096) == fp { cnt = cnt + 1 }
                fj = fj + 1
            }
            relocHx = relocHx + w32le(fp) + w32le(8 + cnt * 2)
            fj = 0
            while fj < 3 {
                let fr3 = f1
                if fj == 1 { fr3 = f2 }
                if fj == 2 { fr3 = f3 }
                if fr3 - (fr3 % 4096) == fp { relocHx = relocHx + w16le(40960 + (fr3 % 4096)) }
                fj = fj + 1
            }
        }
        fi = fi + 1
    }

    let dataHx = w64le(0x2DDFA232, 0x2B99) + zeros(504)

    let hex0 = emitPE1(0, textHx, rdataHx, dataHx, RVA_TEXT, RVA_RDATA, RVA_PDATA, RVA_RELOC, RVA_DATA, DATA_VSIZE, impRva + 64, lcRva, relocHx)
    writeBytes(outFile, emitPE1(peChecksum(hex0), textHx, rdataHx, dataHx, RVA_TEXT, RVA_RDATA, RVA_PDATA, RVA_RELOC, RVA_DATA, DATA_VSIZE, impRva + 64, lcRva, relocHx))
    print("wrote " + outFile)
}

just run {
    if argCount() >= 2 {
        runIR(arg(0), arg(1))
    } else {
        let out = "hello_arm64.exe"
        if argCount() == 1 { out = arg(0) }
        let hex0 = emitPE(0)
        writeBytes(out, emitPE(peChecksum(hex0)))
        print("wrote " + out)
    }
}

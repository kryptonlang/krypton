// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// compiler/windows_arm64/arm64.k — Krypton IR to Windows ARM64 PE emitter.
//
// Cross backend (same pattern as linux_aarch64/elf.k): built by the macOS
// or Linux seed, runs on the build host, emits Windows ARM64 PE. Reads
// Krypton IR (arg 0), writes PE (arg 1).
//
// STATUS: Milestones 0+1 COMPLETE, M2a (GC + polymorphic ops) done.
// M0: PE container + import thunk proven by execution in a Windows 11
// ARM64 guest (exit code 42). M1: real IR pipeline (arm64_host in.kir
// out.exe) lowering a subset of elf.k's IR (integers, locals/params/
// globals, user calls, branches, comparisons, strings, kernel32 imports
// ExitProcess/GetStdHandle/WriteFile, BUILTIN print/exit) — hello-world
// prints and exits 42 natively in the guest (tests/t*.kir). M2a adds
// the GC allocator blob, kr_plus/kr_eq/kr_cmp/kr_concat/kr_atoi/
// kr_isnum/kr_str_int/kr_isTruthy helpers, numeric coerce, and
// bufNew/bufSetQwordAt/bufGetQwordAt (tests t7-t10). Loader quirks are
// documented in README.md (SizeOfCode>=SizeOfHeaders, MSVC-default
// security-cookie placeholder, null-terminated ILT/IAT). Next: rest of
// M2 (boxed f64, structs, string BUILTINs, exceptions), then
// krypton_rt.dll, driver wiring, kr.exe. Goal: native Windows ARM64
// toolchain (Objective-K on Windows ARM rides on top).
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

// ── Low-bit tagging (permanent int/pointer representation) ──────────
// Scheme A: every value word's bit 0 says what it is.
//   integer v  -> (v << 1) | 1   (always odd; 63-bit signed range)
//   pointer    -> raw address     (>= 8-byte aligned, so bit 0 = 0)
// Replaces the elf.k magnitude convention (value >= 0x7F000000 means
// pointer, which cannot represent 64-bit vaddr math). Pointers stay raw,
// so the GC blob and every string/struct/buffer helper keep their layout.
// Codegen rules:
//   - PUSH int literal: emit (v << 1) | 1.
//   - PUSH str / FUNCPTR / argv / raw pointers: emit the raw address.
//   - int test: TST Xn,#1 -> Z=1 means pointer, Z=0 means tagged int.
//   - untag int: ASR #1 (arithmetic, preserves sign).
//   - tag int:   LSL #1 / ORR #1.
//   - ADD/SUB can fix the extra +1 with a -1/+2 adjustment; MUL/DIV/MOD
//     untag both, operate raw, then tag the result.
//   - bitAnd/bitOr work directly on tagged ints; bitXor needs ORR #1;
//     bitNot is the tagged negate (~t + 1).
//   - comparisons preserve order after untagging; boolean results stay
//     raw 0/1 inside helpers and are tagged at value-producing sites.
// See docs/design/low-bit-tagging.md (Scheme A).
// New encoders (e_tst1/e_orrImm1/e_asrImm1/e_lsl1) live below.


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
func e_csel(rd, rn, rm, cc) { let p = cc * 4096 + rn * 32 + rd  emit wordHL(39552 + rm + p / 65536, p % 65536) }
func e_and(rd, rn, rm) { emit wordHL(35328 + rm, rn * 32 + rd) }
func e_orr(rd, rn, rm) { emit wordHL(43520 + rm, rn * 32 + rd) }
func e_eor(rd, rn, rm) { emit wordHL(51712 + rm, rn * 32 + rd) }
func e_orn(rd, rn, rm) { emit wordHL(43552 + rm, rn * 32 + rd) }
// ── Scheme A low-bit tag ops (int = 2v+1, pointer = raw) ──
// tst xN,#1: Z=1 -> pointer (even), Z=0 -> tagged int (odd).
func e_tst1(rn)       { emit wordHL(62016, 31 + rn * 32) }             // tst xN, #1
func e_orrImm1(rd, rn) { emit wordHL(45632, rn * 32 + rd) }            // orr xD, xN, #1
func e_asrImm1(rd, rn) { emit wordHL(37697, 64512 + rn * 32 + rd) }    // asr xD, xN, #1
func e_lsl1(rd, rn)    { emit wordHL(54143, 63488 + rn * 32 + rd) }    // lsl xD, xN, #1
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
func e_blr(rm) { emit wordHL(54847, rm * 32) }
func e_cbz(rt, dsp)  { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + rt  emit wordHL(46080 + p / 65536, p % 65536) }
func e_cbnz(rt, dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + rt  emit wordHL(46336 + p / 65536, p % 65536) }
func e_ldrw0(rt, rn) { emit wordHL(47424, rn * 32 + rt) }   // ldr Wt,[Xn] (imm0)
func e_ldrwI(rt, rn, off) { let p = (off / 4) * 1024 + rn * 32 + rt  emit wordHL(47424 + p / 65536, p % 65536) } // ldr Wt,[Xn,#off]
func e_sxtw(rd, rn) { emit wordHL(37696, 31744 + rn * 32 + rd) } // sxtw Xd,Wn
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
// ---- wide-immediate helpers (string domain) ----
// arm64_host runs on the macho runtime, whose ints are magnitude-tagged at
// 2^32: a tagged 64-bit constant (>= 2^32) cannot exist as an int here. All
// wide math therefore stays on DECIMAL DIGIT STRINGS; every intermediate int
// stays below 655360.

// decGE(a, b): 1 iff decimal digit string a >= b (equal lengths normalised
// by caller; both unsigned, no leading zeros except "0" itself).
func decGE(a, b) {
    if len(a) > len(b) { emit "1" }
    if len(a) < len(b) { emit "0" }
    let j = 0
    while j < len(a) {
        if charCode(a[j]) > charCode(b[j]) { emit "1" }
        if charCode(a[j]) < charCode(b[j]) { emit "0" }
        j += 1
    }
    emit "1"
}

// stripDs: remove leading zeros (keep one digit).
func stripDs(ds) {
    let i = 0
    while i < len(ds) - 1 && ds[i] == "0" { i += 1 }
    emit substring(ds, i, len(ds))
}

// decDoublePlusOne(ds): returns (2*ds + 1) as a decimal digit string.
// LSB-first carry pass into a builder (byte semantics, no `+` on digits),
// then +1 pass, then byte-wise reverse.
func decDoublePlusOne(ds) {
    let digs = "0123456789"
    let rev = sbNew()
    let carry = 1                       // fold the +1 in as initial carry
    let j = len(ds) - 1
    while j >= 0 {
        let d = (charCode(ds[j]) - 48) * 2 + carry
        rev = sbAppend(rev, substring(digs, d - d / 10 * 10, d - d / 10 * 10 + 1))
        carry = d / 10
        j -= 1
    }
    while carry > 0 {
        rev = sbAppend(rev, substring(digs, carry - carry / 10 * 10, carry - carry / 10 * 10 + 1))
        carry = carry / 10
    }
    let t = sbToString(rev)
    let out = sbNew()
    let k = len(t) - 1
    while k >= 0 {
        out = sbAppend(out, substring(t, k, k + 1))
        k -= 1
    }
    emit sbToString(out)
}

// decDivMod65536(ds): long division of decimal string by 65536.
// Emits "quot,rem": quot MSD-first (leading zeros stripped), rem < 65536.
// Intermediate rem*10+digit <= 655359 — far below the host int ceiling.
func decDivMod65536(ds) {
    let digs = "0123456789"
    let q = sbNew()
    let rem = 0
    let i = 0
    while i < len(ds) {
        rem = rem * 10 + (charCode(ds[i]) - 48)
        let qd = rem / 65536
        q = sbAppend(q, substring(digs, qd, qd + 1))
        rem = rem - qd * 65536
        i += 1
    }
    emit stripDs(sbToString(q)) + "," + (rem + "")
}

// c_loadImmStr(s): x0 = tagged immediate for DECIMAL operand string s.
// Wide path (s >= 2^31, so tagged >= 2^32): lanes of tv = v*2+1 come from
// four string long-divisions by 65536 — no int above 655359 is materialized.
func c_loadImmStr(s) {
    if decGE(s, "2147483648") == "1" {
        let tv = decDoublePlusOne(s)
        let l0 = 0
        let l1 = 0
        let l2 = 0
        let l3 = 0
        let qm = decDivMod65536(tv)
        let cpos = indexOf(qm, ",")
        l0 = toInt(substring(qm, cpos + 1, len(qm)))
        qm = decDivMod65536(substring(qm, 0, cpos))
        cpos = indexOf(qm, ",")
        l1 = toInt(substring(qm, cpos + 1, len(qm)))
        qm = decDivMod65536(substring(qm, 0, cpos))
        cpos = indexOf(qm, ",")
        l2 = toInt(substring(qm, cpos + 1, len(qm)))
        qm = decDivMod65536(substring(qm, 0, cpos))
        cpos = indexOf(qm, ",")
        l3 = toInt(substring(qm, cpos + 1, len(qm)))
        emit e_movz(0, l0) + e_movk16(0, l1) + e_movk32(0, l2) + e_movk48(0, l3)
    } else {
        // Small operand: tag here (tv = 2v+1 < 2^32 for v < 2^31, safe on
        // the macho host). Missing this tag loads raw even values, which
        // kp's tst#1 dispatch silently drops (even => pointer => no print).
        emit c_loadImm(parseImm(s) * 2 + 1)
    }
}

func c_loadImm(v) {
    let lo = v % 65536
    if lo < 0 { lo = lo + 65536 }
    let hi = ((v - lo) / 65536) % 65536
    if hi < 0 { hi = hi + 65536 }
    if v < 0 {
        emit e_movz(0, lo) + e_movk16(0, hi) + e_movk32(0, 65535) + e_movk48(0, 65535)
    } else {
        // KCC_WIDE_INT path: a tagged positive value carrying bits at 32+
        // needs the full movz + 3x movk sequence. The 2^32 threshold is
        // expressed as a division chain so this file stays compilable by a
        // frontend still enforcing the 32-bit literal ceiling.
        let above32 = v / 65536 / 65536
        if above32 > 0 {
            let h2 = above32 % 65536
            let h3 = above32 / 65536 % 65536
            emit e_movz(0, lo) + e_movk16(0, hi) + e_movk32(0, h2) + e_movk48(0, h3)
        } else {
            emit e_movz(0, lo) + e_movk16(0, hi)
        }
    }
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
    // Sized bytes INCLUDE the c_push (8B = 2 instrs). small = movz+movk16
    // (8B) + push = 16; negative = 4-instr sign-extended (16B) + push = 24;
    // wide positive (v >= 2^31 => tagged >= 2^32) = movz+3x movk (16B) +
    // push = 24. String compare only — must match c_loadImmStr exactly
    // (bytes == sizing invariant).
    if len(s) > 0 && s[0] == "-" { emit "24" }
    if decGE(s, "2147483648") == "1" { emit "24" }
    emit "16"
}
// Scheme A requires every value pointer to be even (bit 0 is the int tag).
// Literal string/field names are packed in .rdata, so round each span up.
func spanEven(n) {
    let m = n
    if m % 2 > 0 { m = m + 1 }
    emit m + ""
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
func callArgc(ln) {
    // "CALL name N" -> N
    let i = 0
    while i < len(ln) && ln[i] != " " { i = i + 1 }
    while i < len(ln) && ln[i] == " " { i = i + 1 }
    while i < len(ln) && ln[i] != " " { i = i + 1 }
    if i >= len(ln) { emit "0" }
    emit substring(ln, i + 1, len(ln))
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
func opBytes1(ir, i, scope, globalTab, declared, curChunks, allFuncs, impList) {
    let ln = getLine(ir, i)
    let op = opcode(ln)
    if op == "FUNC" {
        let extra = 0
        if headName(ln) == "__main__" { extra = 12 }
        let isM = "0"
        if headName(ln) == "__main__" { isM = "1" }
        let lc = toInt(countLocals(ir, i, globalTab, isM))
        let ch = (lc * 16 + 4079) / 4080
        if ch < 1 { ch = 1 }
        emit ((4 + ch + 3 * toInt(funcArgc(ln))) * 4 + extra) + ""
    }
    if op == "PARAM" { emit "0" }
    if op == "EXPORT" { emit "0" }
    if op == "LOCAL" { emit "0" }
    if op == "LABEL" { emit "0" }
    if op == "LOAD" || op == "STORE" {
        if scope != "__main__" && tabHas(globalTab, operand(ln)) == "1" && indexOf(declared, "\n" + operand(ln) + " ") < 0 { emit "24" }
        emit "12"
    }
    if op == "PUSH" {
        if isStrPush(ln) == "1" { emit "16" }
        if indexOf(operand(ln), ".") >= 0 { emit "60" }
        emit immBytes(operand(ln))
    }
    if op == "FUNCPTR" { emit "16" }
    if op == "POP" { emit "4" }
    if op == "ADD" || op == "CAT" { emit "28" }
    if op == "SUB" || op == "MUL" || op == "DIV" { emit "60" }
    if op == "MOD" { emit "64" }
    if op == "LT" || op == "GT" || op == "LTE" || op == "GTE" || op == "NEQ" { emit "44" }
    if op == "EQ" { emit "36" }
    if op == "NOT" { emit "36" }
    if op == "NEG" { emit "48" }
    if op == "STRUCTNEW" { emit "12" }
    if op == "SETFIELD" { emit "36" }
    if op == "GETFIELD" { emit "28" }
    if op == "INDEX" { emit "40" }
    if op == "JUMP" { emit "4" }
    if op == "JUMPIF" || op == "JUMPIFNOT" { emit "16" }
    if op == "RETURN" { emit (16 + curChunks * 4) + "" }
    if op == "END" { emit (28 + curChunks * 4) + "" }
    if op == "TRY" { emit "60" }
    if op == "ENDTRY" { emit "24" }
    if op == "THROW" { emit "96" }
    if op == "CALL" {
        let cn = headName(ln)
        if cn == "bitAnd" || cn == "bitOr" { emit "60" }
        if cn == "bitXor" { emit "60" }
        if cn == "shl" || cn == "shr" { emit "60" }
        if cn == "bitNot" { emit "32" }
        if cn == "hex" { emit "24" }
        if cn == "rawAlloc" { emit "20" }
        if cn == "rawFree" { emit "16" }
        if cn == "rawRealloc" { emit "108" }
        if cn == "rawReadQword" { emit "52" }
        if cn == "rawWriteQword" { emit "72" }
        if cn == "ptrEq" { emit "40" }
        if cn == "setenv" { emit "60" }
        if cn == "structGet" { emit "36" }
        if cn == "atomicInc" { emit "20" }
        if cn == "scThreadSpawn" { emit "28" }
        if cn == "scThreadJoin" { emit "20" }
        if cn == "writeBytes" { emit "36" }
        if cn == "repeat" { emit "40" }
        if cn == "ptrAdd" { emit "40" }
        if cn == "ptrToInt" { emit "28" }
        if cn == "loadLibrary" { emit "20" }
        if cn == "getProcAddress" { emit "40" }
        if cn == "callDll0" { emit "20" }
        if cn == "callDll1" { emit "28" }
        if cn == "vkEnumerateInstanceVersion" { emit ((toInt(callArgc(ln)) * 20 + 80) + "") }
        if cn == "vkCreateInstance" { emit ((toInt(callArgc(ln)) * 20 + 80) + "") }
        if cn == "vkDestroyInstance" { emit ((toInt(callArgc(ln)) * 20 + 80) + "") }
        if cn == "vkEnumerateInstanceExtensionProperties" { emit ((toInt(callArgc(ln)) * 20 + 80) + "") }
        if cn == "vkEnumeratePhysicalDevices" { emit ((toInt(callArgc(ln)) * 20 + 80) + "") }
        if cn == "vkGetPhysicalDeviceProperties" { emit ((toInt(callArgc(ln)) * 20 + 80) + "") }
        if cn == "CreateDirectoryA" {
            // sMkDirA override: argc=1 (path only, "0" folded) or 2
            // (path, sa): pop args, bl sMkDirA, push = argc*8 + 12.
            let argc = toInt(callArgc(ln))
            emit ((argc * 8 + 12) + "")
        } else if indexOf("\n" + impList + "\n", "\n" + cn + "\n") >= 0 {
            // Win32 import call: convert int args, pop into x0.., bl thunk,
            // tag numeric returns, push. argc>8: stack args at [sp+0].
            let argc = toInt(callArgc(ln))
            let nstack = argc - 8
            if nstack < 0 { nstack = 0 }
            let stkExtra = 0
            if nstack > 0 { stkExtra = 8 + nstack * 4 }
            let conv = 0
            let ia = win32IntArgs(cn)
            if ia != "" { conv = lineCount(ia) * 12 }
            let res = 20
            if cn == "GetFileAttributesA" { res = 24 } else { if win32RawReturn(cn) == "1" { res = 12 } }
            emit ((argc * 8 + res + conv + stkExtra) + "")
        }
        if indexOf(allFuncs, "\n" + cn + " ") < 0 {
            // indirect closure call: env insert + fp extract + blr
            let argc = toInt(callArgc(ln))
            if argc == 0 { emit "20" }
            else { emit "48" }
        }
        emit "4"
    }
    if op == "BUILTIN" {
        let bop = operand(ln)
        if startsWith(bop, "strReverse") { emit "20" }
        if startsWith(bop, "padLeft") { emit "84" }
        if startsWith(bop, "padRight") { emit "84" }
        if startsWith(bop, "handleOut") { emit "16" }
        if startsWith(bop, "handleGet") { emit "20" }
        if startsWith(bop, "handleInt") { emit "28" }
        if startsWith(bop, "toHandle") { emit "20" }
        if startsWith(bop, "ptrDeref") { emit "20" }
        if startsWith(bop, "ptrIndex") { emit "48" }
        if startsWith(bop, "gcCheckpoint") { emit "28" }
        if startsWith(bop, "gcRestore") { emit "36" }
        if startsWith(bop, "gcReset") { emit "12" }
        if startsWith(bop, "gcSlabCount") { emit "12" }
        if startsWith(bop, "gcSlabBytes") { emit "12" }
        if startsWith(bop, "random") { emit "32" }
        if startsWith(bop, "timestamp") { emit "12" }
        if startsWith(bop, "sleepUs") { emit "32" }
        if startsWith(bop, "shellRun") { emit "20" }
        if startsWith(bop, "hex") { emit "24" }
        if startsWith(bop, "sockMake") { emit "12" }
        if startsWith(bop, "sockBind") { emit "36" }
        if startsWith(bop, "sockListen") { emit "28" }
        if startsWith(bop, "sockAccept") { emit "20" }
        if startsWith(bop, "sockRecvStr") { emit "20" }
        if startsWith(bop, "sockRecvFd") { emit "44" }
        if startsWith(bop, "sockRecv ") { emit "36" }
        if startsWith(bop, "sockSendFd") { emit "44" }
        if startsWith(bop, "sockSend ") { emit "36" }
        if startsWith(bop, "sockClose") { emit "20" }
        if startsWith(bop, "sockConnect") { emit "68" }
        if startsWith(bop, "unixConnect") { emit "20" }
        if startsWith(bop, "fdReadN") { emit "36" }
        if startsWith(bop, "fdRead ") { emit "28" }
        if startsWith(bop, "fdWrite") { emit "36" }
        if startsWith(bop, "fdClose") { emit "20" }
        if startsWith(bop, "fdSetNonblock") { emit "20" }
        if startsWith(bop, "memfdCreate") { emit "20" }
        if startsWith(bop, "mmapShared") { emit "28" }
        if startsWith(bop, "exit") { emit "16" }
        if startsWith(bop, "print ") { emit "136" }
        if startsWith(bop, "bufNew ") { emit "24" }
        if startsWith(bop, "bufSetQwordAt ") { emit "48" }
        if startsWith(bop, "bufGetQwordAt ") { emit "36" }
        if startsWith(bop, "bufSetByte ") { emit "44" }
        if startsWith(bop, "bufGetByte ") { emit "40" }
        if startsWith(bop, "bufStr ") { emit "16" }
        if startsWith(bop, "bufSetWordAt ") { emit "44" }
        if startsWith(bop, "bufGetWordAt ") { emit "40" }
        if startsWith(bop, "bufGetWordAtBE ") { emit "44" }
        if startsWith(bop, "bufGetDwordAtBE ") { emit "44" }
        if startsWith(bop, "bufSetDwordAt ") { emit "48" }
        if startsWith(bop, "bufGetDwordAt ") { emit "40" }
        if startsWith(bop, "isDigit") { emit "44" }
        if startsWith(bop, "ptrToInt") { emit "28" }
        if startsWith(bop, "gcMark") { emit "12" }
        if startsWith(bop, "gcSweep") { emit "12" }
        if startsWith(bop, "intToPtr") { emit "20" }
        if startsWith(bop, "callPtr") { emit "24" }
        if startsWith(bop, "gcShadowCount") { emit "28" }
        if startsWith(bop, "gcShadowPush") { emit "36" }
        if startsWith(bop, "gcShadowPop") { emit "40" }
        if startsWith(bop, "fadd") || startsWith(bop, "fsub") || startsWith(bop, "fmul") || startsWith(bop, "fdiv") { emit "40" }
        if startsWith(bop, "feq") || startsWith(bop, "flt") || startsWith(bop, "fgt") { emit "56" }
        if startsWith(bop, "fsqrt") || startsWith(bop, "ffloor") || startsWith(bop, "fceil") { emit "28" }
        if startsWith(bop, "intToFloat") { emit "28" }
        if startsWith(bop, "floatToInt") { emit "32" }
        if startsWith(bop, "fformat") { emit "28" }
        if startsWith(bop, "length") { emit "28" }
        if startsWith(bop, "len ") { emit "60" }
        if startsWith(bop, "toStr") || startsWith(bop, "kr_str") { emit "28" }
        if startsWith(bop, "toInt") { emit "28" }
        if startsWith(bop, "fromCharCode") { emit "40" }
        
        if startsWith(bop, "isTruthy") { emit "28" }
        if startsWith(bop, "charCode") { emit "28" }
        if startsWith(bop, "charAt") { emit "40" }
        if startsWith(bop, "substring") { emit "80" }
        if startsWith(bop, "trim") { emit "20" }
        if startsWith(bop, "startsWith") { emit "36" }
        if startsWith(bop, "endsWith") { emit "36" }
        if startsWith(bop, "repeat") { emit "40" }
        if startsWith(bop, "contains") { emit "36" }
        if startsWith(bop, "indexOf") { emit "36" }
        if startsWith(bop, "toUpper") { emit "20" }
        if startsWith(bop, "toLower") { emit "20" }
        if startsWith(bop, "reverse") { emit "20" }
        if startsWith(bop, "count") { emit "28" }
        if startsWith(bop, "split") { emit "32" }
        if startsWith(bop, "lineCount") { emit "28" }
        if startsWith(bop, "getLine") { emit "32" }
        if startsWith(bop, "sbNew") { emit "12" }
        if startsWith(bop, "sbAppend") { emit "48" }
        if startsWith(bop, "sbToString") { emit "20" }
        if startsWith(bop, "printErr") { emit "24" }
        if startsWith(bop, "replace") { emit "36" }
        if startsWith(bop, "argCount") { emit "20" }
        if startsWith(bop, "arg") { emit "24" }
        if startsWith(bop, "readFile") { emit "20" }
        if startsWith(bop, "writeFile") { emit "36" }
        if startsWith(bop, "kp") { emit "24" }
        if startsWith(bop, "gcCollect") { emit "16" }
        if startsWith(bop, "gcAllocCount") { emit "28" }
        if startsWith(bop, "gcAllocated") { emit "28" }
        if startsWith(bop, "gcLimit") { emit "28" }
        if startsWith(bop, "gcSetLimit") { emit "36" }
        if startsWith(bop, "gcSetThreshold") { emit "36" }
        if startsWith(bop, "exec") { emit "20" }
        if startsWith(bop, "readLine") { emit "20" }
        if startsWith(bop, "gcFreelistCount") { emit "48" }
        if startsWith(bop, "gcWalkAllocs") { emit "28" }
        if startsWith(bop, "pause") { emit "16" }
        if startsWith(bop, "mfence") { emit "20" }
        if startsWith(bop, "lfence") { emit "20" }
        if startsWith(bop, "sfence") { emit "20" }
        if startsWith(bop, "rdtsc") { emit "32" }
        if startsWith(bop, "structNew 1") { emit "24" }
        if startsWith(bop, "structNew 0") { emit "12" }
        if startsWith(bop, "envNew") { emit "12" }
        if startsWith(bop, "setField") { emit "36" }
        if startsWith(bop, "envSet") { emit "36" }
        if startsWith(bop, "getField") { emit "28" }
        if startsWith(bop, "envGet") { emit "28" }
        if startsWith(bop, "hasField") { emit "36" }
        if startsWith(bop, "structFields") { emit "20" }
        if startsWith(bop, "isSpace") { emit "60" }
        if startsWith(bop, "bufGetQword ") { emit "24" }
        if startsWith(bop, "parseInt") { emit "28" }
        if startsWith(bop, "min ") { emit "64" }
        if startsWith(bop, "max ") { emit "64" }
        if startsWith(bop, "range ") { emit "60" }
        if startsWith(bop, "fround") { emit "72" }
        if startsWith(bop, "pow") { emit "64" }  // coerce2 + bl sPow + tag + push
        if startsWith(bop, "bufGetDword ") { emit "32" }
        if startsWith(bop, "bufGetWord ") { emit "32" }
        if startsWith(bop, "bufSetDword ") { emit "36" }
        if startsWith(bop, "bufSetWord ") { emit "36" }
        if startsWith(bop, "abs") { emit "40" }
        if startsWith(bop, "environ") { emit "68" }
        if startsWith(bop, "loadLibrary") { emit "20" }
        if startsWith(bop, "getProcAddress") { emit "40" }
        if startsWith(bop, "callDll0") { emit "20" }
        if startsWith(bop, "callDll1") { emit "28" }
        if isLinuxPtyBuiltin(bop) == "1" { emit ((toInt(callArgc(ln)) * 8 + 12) + "") }
    }
    printErr("windows_arm64: unsupported IR op in M1: " + op + " (line " + (i + "") + ")\n")  exit(1)
}

func roundUpN(n, m) { let r = n % m  if r > 0 { emit n + (m - r) }  emit n }

// ── M2 runtime helpers (verbatim from elf.k; slot layout is local to
// the PE backend: 0=alloc 1=strInt 2=plus 3=atoi 4=isnum 5=eq 6=cmp
// 7=concat 8=isTruthy, then the GC blob). Scheme A tag tests replace
// elf's magnitude (>= 0x7F000000) checks: TST #1, pointer iff Z=1.
func e_movzHi(rd, imm) { let p = imm * 32 + rd  emit wordHL(53920 + p / 65536, p % 65536) }
func e_udiv(rd, rn, rm) { let p = 2048 + rn * 32 + rd   emit wordHL(39616 + rm + p / 65536, p % 65536) }
func e_strb(wt, xn)  { let p = xn * 32 + wt  emit wordHL(14592, p) }
func e_ldrbO(wt, xn, xm) { let p = 26624 + xn * 32 + wt  emit wordHL(14432 + xm + p / 65536, p % 65536) }
func e_ldrb0(wt, xn) { let p = xn * 32 + wt  emit wordHL(14656, p) }
func e_strbO(wt, xn, off) { let p = off * 1024 + xn * 32 + wt  emit wordHL(14592 + p / 65536, p % 65536) }
func e_ldp(rt, rt2, rn, imm7) { let i = imm7  if i < 0 { i = i + 128 }  let p = i * 32768 + rt2 * 1024 + rn * 32 + rt  emit wordHL(43200 + p / 65536, p % 65536) }
func e_stp(rt, rt2, rn, imm7) { let i = imm7  if i < 0 { i = i + 128 }  let p = i * 32768 + rt2 * 1024 + rn * 32 + rt  emit wordHL(43392 + p / 65536, p % 65536) }
func e_bhs(dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + 2  emit wordHL(21504 + p / 65536, p % 65536) }
func e_bge(dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + 10 emit wordHL(21504 + p / 65536, p % 65536) }
func e_blt(dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + 11 emit wordHL(21504 + p / 65536, p % 65536) }
func e_ble(dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + 13 emit wordHL(21504 + p / 65536, p % 65536) }
func e_bne(dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + 1  emit wordHL(21504 + p / 65536, p % 65536) }
func e_beq(dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + 0  emit wordHL(21504 + p / 65536, p % 65536) }
// Byte-wise string compare for export-name sorting (no imports in this file).
func strCmpBytes(a, b) {
    let i = 0
    let r = 0
    let done = 0
    while done == 0 && i < len(a) && i < len(b) {
        let ca = charCode(a[i])
        let cb = charCode(b[i])
        if ca != cb { r = ca - cb  done = 1 }
        i = i + 1
    }
    if done == 0 { r = len(a) - len(b) }
    emit r
}
// names: "\n"-separated export names -> sorted "\n"-separated (trailing sep).
func sortExportNames(names, count) {
    let rem = names
    let remCount = count
    let out = ""
    while remCount > 0 {
        let best = getLine(rem, 0)
        let bestI = 0
        let k = 1
        while k < remCount {
            let cand = getLine(rem, k)
            if strCmpBytes(cand, best) < 0 { best = cand  bestI = k }
            k = k + 1
        }
        out = out + best + "\n"
        let nrem = ""
        k = 0
        while k < remCount {
            if k != bestI { nrem = nrem + getLine(rem, k) + "\n" }
            k = k + 1
        }
        rem = nrem
        remCount = remCount - 1
    }
    emit out
}
// PE export directory + EAT + NPT + ordinals + DLL name + name strings.
func buildExportTable(names, count, funcTab, rdataRva, exportBase, dllName, wrapperTab) {
    let dirSize = 40
    let eatSize = count * 4
    let nptSize = count * 4
    let otSize = count * 2
    let otPad = 0
    if otSize % 4 != 0 { otPad = 2 }
    let dllNameOffset = dirSize + eatSize + nptSize + otSize + otPad
    let nameStrsStart = dllNameOffset + len(dllName) + 1
    let eatRva = rdataRva + exportBase + dirSize
    let nptRva = eatRva + eatSize
    let otRva = nptRva + nptSize
    let dllNameRva = rdataRva + exportBase + dllNameOffset
    let eat = ""
    let i = 0
    while i < count {
        let fname = getLine(names, i)
        let rva = toInt(funcVaddrOf(funcTab, fname))
        let wr = toInt(tabLookup(wrapperTab, fname))
        if wr > 0 { rva = wr }
        eat = eat + w32le(rva)
        i = i + 1
    }
    let sorted = sortExportNames(names, count)
    let npt = ""
    let ot = ""
    let nameStrs = ""
    let nameOff = nameStrsStart
    let si = 0
    while si < count {
        let sn = getLine(sorted, si)
        npt = npt + w32le(rdataRva + exportBase + nameOff)
        let oi = 0
        let idx = 0
        while oi < count {
            if getLine(names, oi) == sn { idx = oi }
            oi = oi + 1
        }
        ot = ot + w16le(idx)
        nameStrs = nameStrs + asc(sn) + "x00"
        nameOff = nameOff + len(sn) + 1
        si = si + 1
    }
    if otPad > 0 { ot = ot + w16le(0) }
    let dir = w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(dllNameRva) + w32le(1) + w32le(count) + w32le(count) + w32le(eatRva) + w32le(nptRva) + w32le(otRva)
    emit dir + eat + npt + ot + asc(dllName) + "x00" + nameStrs
}
func padTo(code, bytes) {
    let have = len(code) / 3
    if have > bytes { printErr("windows_arm64 helper exceeds slot\n")  exit(1) }
    emit code + zeros(bytes - have)
}

func emitAlloc(gcRtVAddr, thisOff) {
    let d = gcRtVAddr - (thisOff + 60)   // BL is at wrapper offset 60 (PC relative)
    let c = sbNew()
    c = sbAppend(c, e_stp(1, 2, 31, -2))
    c = sbAppend(c, e_stp(3, 4, 31, -2))
    c = sbAppend(c, e_stp(5, 6, 31, -2))
    c = sbAppend(c, e_stp(7, 8, 31, -2))
    c = sbAppend(c, e_stp(9, 10, 31, -2))
    c = sbAppend(c, e_stp(11, 12, 31, -2))
    c = sbAppend(c, e_stp(13, 14, 31, -2))
    c = sbAppend(c, e_stp(15, 16, 31, -2))
    c = sbAppend(c, e_stp(17, 18, 31, -2))
    c = sbAppend(c, e_stp(19, 20, 31, -2))
    c = sbAppend(c, e_stp(21, 23, 31, -2))
    c = sbAppend(c, e_stp(24, 25, 31, -2))
    c = sbAppend(c, e_stp(26, 27, 31, -2))
    c = sbAppend(c, e_stp(28, 29, 31, -2))
    c = sbAppend(c, e_stp(30, 31, 31, -2))
    c = sbAppend(c, e_bl(d))
    c = sbAppend(c, e_ldp(30, 31, 31, 2))
    c = sbAppend(c, e_ldp(28, 29, 31, 2))
    c = sbAppend(c, e_ldp(26, 27, 31, 2))
    c = sbAppend(c, e_ldp(24, 25, 31, 2))
    c = sbAppend(c, e_ldp(21, 23, 31, 2))
    c = sbAppend(c, e_ldp(19, 20, 31, 2))
    c = sbAppend(c, e_ldp(17, 18, 31, 2))
    c = sbAppend(c, e_ldp(15, 16, 31, 2))
    c = sbAppend(c, e_ldp(13, 14, 31, 2))
    c = sbAppend(c, e_ldp(11, 12, 31, 2))
    c = sbAppend(c, e_ldp(9, 10, 31, 2))
    c = sbAppend(c, e_ldp(7, 8, 31, 2))
    c = sbAppend(c, e_ldp(5, 6, 31, 2))
    c = sbAppend(c, e_ldp(3, 4, 31, 2))
    c = sbAppend(c, e_ldp(1, 2, 31, 2))
    c = sbAppend(c, e_ret())
    emit sbToString(c)
}
func emitStrInt(allocOff, thisOff) {
    let c = e_movr(24, 30) + e_asrImm1(0, 0) + e_movr(10, 0) + e_movz(0, 24)  // [0] lr; untag val; x10=val; x0=24
    c = c + e_bl(allocOff - (thisOff + 16))                          // [16] bl kr_alloc -> x0=buf
    c = c + e_addi(1, 0, 23) + e_movr(0, 10) + e_movz(4, 10) + e_strb(31, 1)  // [20] x1=buf+23; x0=val; x4=10; *x1=NUL
    c = c + e_movz(6, 0) + e_cmpi0(0) + e_bge(12) + e_subr(0, 31, 0) + e_movz(6, 1)  // [36] x6=0; if val<0: neg x0, x6=1
    c = c + e_cbz(0, 36)                                             // [56] x0==0 -> .zero (92)
    c = c + e_udiv(3, 0, 4) + e_msub(5, 3, 4, 0) + e_addi(5, 5, 48) + e_subi(1, 1, 1)  // [60] .loop
    c = c + e_strb(5, 1) + e_movr(0, 3) + e_cbnz(0, 0 - 24)          // [76] *x1=dig; x0=q; x0!=0 -> .loop (60)
    c = c + e_b(16)                                                  // [88] -> .signcheck (104)
    c = c + e_subi(1, 1, 1) + e_movz(2, 48) + e_strb(2, 1)           // [92] .zero: x1--; *x1='0'
    c = c + e_cbz(6, 16)                                             // [104] .signcheck: x6==0 -> .done (120)
    c = c + e_subi(1, 1, 1) + e_movz(2, 45) + e_strb(2, 1)           // [108] x1--; *x1='-'
    // Scheme A: every value pointer must be even. The digit start can be odd
    // (buffer end is fixed), so shift the string one byte left when needed.
    c = c + e_tst1(1) + e_beq(40)                                    // [120,124] even -> .ret (164)
    c = c + e_movr(5, 1) + e_subi(6, 1, 1)                           // [128,132] src; dst
    c = c + e_ldrb0(2, 5) + e_strb(2, 6) + e_cbz(2, 16)              // [136,140,144] .mv: copy
    c = c + e_addi(5, 5, 1) + e_addi(6, 6, 1) + e_b(0 - 20)          // [148..156] advance; -> .mv
    c = c + e_subi(1, 1, 1)                                          // [160] .mvdone
    c = c + e_movr(0, 1) + e_movr(30, 24) + e_ret()                  // [164] .ret: x0=x1; restore lr; ret
    emit c
}
func emitAtoi() {
    // Value -> raw int. Tagged int untags; small raw handles/ints stay raw;
    // string parses (leading '-' ok).
    let c = e_tst1(0) + e_beq(12) + e_asrImm1(0, 0) + e_ret()
    c = c + e_cbz(0, 108) + e_movzHi(5, 16384) + e_cmp(0, 5) + e_bhs(8) + e_ret()
    c = c + e_movr(1, 0) + e_ldrb0(2, 1)
    c = c + e_subi(3, 2, 45) + e_cmpi0(3) + e_cset(6, 1)
    c = c + e_cbz(6, 8) + e_addi(1, 1, 1)
    c = c + e_movz(0, 0) + e_movz(4, 10)
    c = c + e_ldrb0(2, 1) + e_cbz(2, 36)
    c = c + e_subi(3, 2, 48) + e_cmp(3, 4) + e_bhs(24)
    c = c + e_mul(0, 0, 4) + e_subi(2, 2, 48) + e_addr(0, 0, 2)
    c = c + e_addi(1, 1, 1) + e_b(0 - 36)
    c = c + e_cbz(6, 8) + e_subr(0, 31, 0) + e_ret()
    c = c + e_movz(0, 0) + e_ret()
    emit c
}
func emitIsnum() {
    // Value -> raw 0/1. Tagged ints are not numeric strings; null/small raw
    // integer or handle values (< 1 GiB) are numeric.
    let c = e_tst1(0) + e_bne(100) + e_cbz(0, 88) + e_movzHi(9, 16384) + e_cmp(0, 9) + e_bhs(12) + e_movz(0, 1) + e_ret()
    c = c + e_movr(2, 0) + e_ldrb0(3, 2) + e_cbz(3, 64)
    c = c + e_subi(3, 3, 45) + e_cbnz(3, 16)
    c = c + e_addi(2, 2, 1) + e_ldrb0(3, 2) + e_cbz(3, 44)
    c = c + e_movz(4, 10)
    c = c + e_ldrb0(3, 2) + e_cbz(3, 24)
    c = c + e_subi(3, 3, 48) + e_cmp(3, 4) + e_bhs(20)
    c = c + e_addi(2, 2, 1) + e_b(0 - 24)
    c = c + e_movz(0, 1) + e_ret()
    c = c + e_movz(0, 0) + e_ret()
    emit c
}
func emitEq(atoiOff, isnumOff, thisOff) {
    let c = e_movr(23, 30) + e_movr(24, 0) + e_movr(25, 1)          // [0,4,8] lr; a; b
    c = c + e_tst1(24) + e_bne(72)                                   // [12,16] a int -> .a_int (88)
    c = c + e_tst1(25) + e_bne(128)                                  // [20,24] b int -> .b_int (152)
    c = c + e_movr(0, 24) + e_bl(isnumOff - (thisOff + 32)) + e_cbz(0, 156)   // [28,32,36] both strings: isnum(a)? no -> .byte
    c = c + e_movr(0, 25) + e_bl(isnumOff - (thisOff + 44)) + e_cbz(0, 144)   // [40,44,48] isnum(b)? no -> .byte
    c = c + e_movr(0, 24) + e_bl(atoiOff - (thisOff + 56)) + e_movr(10, 0)    // [52,56,60] av=atoi(a)
    c = c + e_movr(0, 25) + e_bl(atoiOff - (thisOff + 68))                    // [64,68] bv=atoi(b)
    c = c + e_cmp(10, 0) + e_movr(30, 23) + e_cset(0, 1) + e_ret()            // [72,76,80,84] eq
    c = c + e_tst1(25) + e_bne(44)                                   // [88,92] .a_int: b int -> .both_int (136)
    c = c + e_movr(0, 25) + e_bl(isnumOff - (thisOff + 100)) + e_cbz(0, 128)  // [96,100,104] isnum(b)? no -> .ne
    c = c + e_movr(0, 25) + e_bl(atoiOff - (thisOff + 112))                   // [108,112] bv
    c = c + e_asrImm1(10, 24) + e_cmp(10, 0) + e_movr(30, 23) + e_cset(0, 1) + e_ret()  // [116..132]
    c = c + e_cmp(24, 25) + e_movr(30, 23) + e_cset(0, 1) + e_ret()           // [136..148] .both_int
    c = c + e_movr(0, 24) + e_bl(isnumOff - (thisOff + 156)) + e_cbz(0, 72)   // [152,156,160] .b_int: isnum(a)? no -> .ne (232)
    c = c + e_movr(0, 24) + e_bl(atoiOff - (thisOff + 168))                   // [164,168] av
    c = c + e_asrImm1(10, 25) + e_cmp(10, 0) + e_movr(30, 23) + e_cset(0, 1) + e_ret()  // [172..188]
    // ── byte compare (both strings, at least one non-numeric) ──
    c = c + e_movr(0, 24) + e_movr(1, 25) + e_movz(2, 0)             // [192,196,200] .byte
    c = c + e_ldrbO(3, 0, 2) + e_ldrbO(4, 1, 2) + e_cmp(3, 4) + e_bne(16)     // [204..216] differ -> .ne (232)
    c = c + e_cbz(3, 24) + e_addi(2, 2, 1) + e_b(0 - 24)             // [220,224,228] both 0 -> .eq (244)
    c = c + e_movz(0, 0) + e_movr(30, 23) + e_ret()                  // [232] .ne
    c = c + e_movz(0, 1) + e_movr(30, 23) + e_ret()                  // [244] .eq
    emit c
}
func emitCmp(atoiOff, isnumOff, thisOff) {
    let c = e_movr(23, 30) + e_movr(24, 0) + e_movr(25, 1)          // [0,4,8] lr; a; b
    c = c + e_tst1(24) + e_bne(68)                                   // [12,16] a int -> .a_int (84)
    c = c + e_tst1(25) + e_bne(124)                                  // [20,24] b int -> .b_int (148)
    c = c + e_movr(0, 24) + e_bl(isnumOff - (thisOff + 32)) + e_cbz(0, 148)   // [28,32,36] both strings: isnum(a)? no -> .byte
    c = c + e_movr(0, 25) + e_bl(isnumOff - (thisOff + 44)) + e_cbz(0, 136)   // [40,44,48] isnum(b)? no -> .byte
    c = c + e_movr(0, 24) + e_bl(atoiOff - (thisOff + 56)) + e_movr(10, 0)    // [52,56,60] av
    c = c + e_movr(0, 25) + e_bl(atoiOff - (thisOff + 68))                    // [64,68] bv
    c = c + e_subr(0, 10, 0) + e_movr(30, 23) + e_ret()                       // [72,76,80] av-bv
    c = c + e_tst1(25) + e_bne(40)                                   // [84,88] .a_int: b int -> .both_int (128)
    c = c + e_movr(0, 25) + e_bl(isnumOff - (thisOff + 96)) + e_cbz(0, 136)   // [92,96,100] isnum(b)? no -> .mixed_a (236)
    c = c + e_movr(0, 25) + e_bl(atoiOff - (thisOff + 108))                   // [104,108] bv
    c = c + e_asrImm1(10, 24) + e_subr(0, 10, 0) + e_movr(30, 23) + e_ret()   // [112..124]
    c = c + e_asrImm1(10, 24) + e_asrImm1(0, 25) + e_subr(0, 10, 0) + e_movr(30, 23) + e_ret()  // [128..144] .both_int
    c = c + e_movr(0, 24) + e_bl(isnumOff - (thisOff + 152)) + e_cbz(0, 92)   // [148,152,156] .b_int: isnum(a)? no -> .mixed_b (248)
    c = c + e_movr(0, 24) + e_bl(atoiOff - (thisOff + 164))                   // [160,164] av
    c = c + e_asrImm1(10, 25) + e_subr(0, 0, 10) + e_movr(30, 23) + e_ret()   // [168..180]
    // ── byte compare (both strings) ──
    c = c + e_movr(0, 24) + e_movr(1, 25) + e_movz(2, 0)             // [184,188,192] .byte
    c = c + e_ldrbO(3, 0, 2) + e_ldrbO(4, 1, 2) + e_subr(10, 3, 4)   // [196,200,204] x10 = byte diff
    c = c + e_cbnz(10, 16) + e_cbz(3, 12) + e_addi(2, 2, 1) + e_b(0 - 24)  // [208..220] differ/both-0 -> .ret
    c = c + e_movr(0, 10) + e_movr(30, 23) + e_ret()                 // [224] .ret: return diff in x0
    c = c + e_movn(0, 0) + e_movr(30, 23) + e_ret()                  // [236] .mixed_a: int < string
    c = c + e_movz(0, 1) + e_movr(30, 23) + e_ret()                  // [248] .mixed_b: string > int
    emit c
}
func emitPlus(strIntOff, allocOff, atoiOff, isnumOff, thisOff) {
    let c = e_movr(23, 30) + e_movr(24, 0) + e_movr(25, 1)                          // [0,4,8] lr; a; b
    c = c + e_tst1(24) + e_bne(16)                                                  // [12,16] a int -> .a_int (32)
    c = c + e_movr(0, 24) + e_bl(isnumOff - (thisOff + 24)) + e_cbz(0, 64)          // [20,24,28] isnum(a)? no -> .concat (92)
    c = c + e_tst1(25) + e_bne(16)                                                  // [32,36] .a_int: b int -> .both_num (52)
    c = c + e_movr(0, 25) + e_bl(isnumOff - (thisOff + 44)) + e_cbz(0, 44)          // [40,44,48] isnum(b)? no -> .concat (92)
    c = c + e_movr(0, 24) + e_bl(atoiOff - (thisOff + 56)) + e_movr(10, 0)          // [52,56,60] .both_num: av
    c = c + e_movr(0, 25) + e_bl(atoiOff - (thisOff + 68))                          // [64,68] bv
    c = c + e_addr(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0)                       // [72,76,80] tag(av+bv)
    c = c + e_movr(30, 23) + e_ret()                                                // [84,88]
    c = c + e_movr(0, 24) + e_movr(1, 25)                                           // [92,96] .concat: restore a,b
    c = c + e_movr(13, 1)                                                           // [100] x13=b
    c = c + e_tst1(0) + e_beq(8) + e_bl(strIntOff - (thisOff + 112))                // [104,108,112] conv a (int only)
    c = c + e_movr(11, 0)                                                           // [116] sa
    c = c + e_movr(0, 13) + e_tst1(0) + e_beq(8) + e_bl(strIntOff - (thisOff + 132)) // [120,124,128,132] conv b
    c = c + e_movr(12, 0)                                                           // [136] sb
    c = c + e_movz(14, 0) + e_ldrbO(3, 11, 14) + e_cbz(3, 12) + e_addi(14, 14, 1) + e_b(0 - 12)  // [140] strlen sa
    c = c + e_movz(16, 0) + e_ldrbO(3, 12, 16) + e_cbz(3, 12) + e_addi(16, 16, 1) + e_b(0 - 12)  // [160] strlen sb
    c = c + e_addr(0, 14, 16) + e_addi(0, 0, 1) + e_bl(allocOff - (thisOff + 188)) + e_movr(17, 0)  // [180] dst=alloc(lenA+lenB+1)
    c = c + e_movz(2, 0) + e_cmp(2, 14) + e_bhs(24) + e_ldrbO(3, 11, 2) + e_strb(3, 0) + e_addi(0, 0, 1) + e_addi(2, 2, 1) + e_b(0 - 24)  // [196] copy sa
    c = c + e_movz(2, 0) + e_cmp(2, 16) + e_bhs(24) + e_ldrbO(3, 12, 2) + e_strb(3, 0) + e_addi(0, 0, 1) + e_addi(2, 2, 1) + e_b(0 - 24)  // [228] copy sb
    c = c + e_strb(31, 0) + e_movr(0, 17) + e_movr(30, 23) + e_ret()               // [260] NUL; return dst
    emit c
}
func emitCoerce2(atoiOff, thisOff) {
    let c = e_movr(10, 0) + e_movr(11, 1)
    c = c + e_bl(atoiOff - (thisOff + 8))
    c = c + e_movr(10, 0) + e_movr(0, 11)
    c = c + e_bl(atoiOff - (thisOff + 20))
    emit c
}
func emitConcat(strIntOff, allocOff, thisOff) {
    let c = e_movr(23, 30) + e_movr(13, 1)                          // [0,4] lr; x13=b
    c = c + e_tst1(0) + e_beq(8) + e_bl(strIntOff - (thisOff + 16))  // [8,12,16] conv a (int only)
    c = c + e_movr(11, 0) + e_movr(0, 13) + e_tst1(0)               // [20,24,28] sa; b
    c = c + e_beq(8) + e_bl(strIntOff - (thisOff + 36))             // [32,36] conv b (int only)
    c = c + e_movr(12, 0)                                           // [40] sb
    c = c + e_movz(14, 0) + e_ldrbO(3, 11, 14) + e_cbz(3, 12)       // [44] strlen sa
    c = c + e_addi(14, 14, 1) + e_b(0 - 12)                         // [56,60]
    c = c + e_movz(16, 0) + e_ldrbO(3, 12, 16) + e_cbz(3, 12)       // [64] strlen sb
    c = c + e_addi(16, 16, 1) + e_b(0 - 12)                         // [76,80]
    c = c + e_addr(0, 14, 16) + e_addi(0, 0, 1)                     // [84,88]
    c = c + e_bl(allocOff - (thisOff + 92)) + e_movr(17, 0)         // [92,96] dst=alloc
    c = c + e_movz(2, 0) + e_cmp(2, 14) + e_bhs(24)                 // [100,104,108]
    c = c + e_ldrbO(3, 11, 2) + e_strb(3, 0) + e_addi(0, 0, 1)      // [112,116,120]
    c = c + e_addi(2, 2, 1) + e_b(0 - 24)                           // [124,128]
    c = c + e_movz(2, 0) + e_cmp(2, 16) + e_bhs(24)                 // [132,136,140]
    c = c + e_ldrbO(3, 12, 2) + e_strb(3, 0) + e_addi(0, 0, 1)      // [144,148,152]
    c = c + e_addi(2, 2, 1) + e_b(0 - 24)                           // [156,160]
    c = c + e_strb(31, 0) + e_movr(0, 17) + e_movr(30, 23) + e_ret()  // [164] NUL; return dst
    emit c
}
func emitIsTruthy() {
    let c = e_tst1(0) + e_bne(124)                                // [0,4] tagged int -> .int (128)
    c = c + e_cbz(0, 136)                                         // [8] null -> .falsy (144)
    c = c + e_movr(10, 0) + e_ldrb0(2, 10) + e_cbz(2, 124)        // [12,16,20] b0; ""->.falsy
    c = c + e_addi(10, 10, 1) + e_subi(3, 2, 48) + e_cbnz(3, 12)  // [24,28,32] b0!='0' -> .notzero (44)
    c = c + e_ldrb0(3, 10) + e_cbz(3, 104)                        // [36,40] s[1]==0 -> "0" -> .falsy (144)
    c = c + e_subi(3, 2, 102) + e_cbnz(3, 88)                     // [44,48] .notzero: b0!='f' -> .truthy (136)
    c = c + e_ldrb0(3, 10) + e_subi(3, 3, 97) + e_cbnz(3, 76)     // [52,56,60]
    c = c + e_addi(10, 10, 1) + e_ldrb0(3, 10) + e_subi(3, 3, 108) // [64,68,72]
    c = c + e_cbnz(3, 60)                                         // [76]
    c = c + e_addi(10, 10, 1) + e_ldrb0(3, 10) + e_subi(3, 3, 115) // [80,84,88]
    c = c + e_cbnz(3, 44)                                         // [92]
    c = c + e_addi(10, 10, 1) + e_ldrb0(3, 10) + e_subi(3, 3, 101) // [96,100,104]
    c = c + e_cbnz(3, 28)                                         // [108]
    c = c + e_addi(10, 10, 1) + e_ldrb0(3, 10) + e_cbnz(3, 16)    // [112,116,120]
    c = c + e_b(20)                                               // [124] "false" -> .falsy (144)
    c = c + e_asrImm1(0, 0) + e_cbz(0, 12)                        // [128,132] .int: untag 0 -> .falsy
    c = c + e_movz(0, 1) + e_ret()                                // [136,140] .truthy
    c = c + e_movz(0, 0) + e_ret()                                // [144,148] .falsy
    emit c
}
func emitGcBlob() {
    let b = ""
    b = b + "xE1x0BxBFxA9xE3x13xBFxA9xE5x1BxBFxA9xE7x23xBFxA9xE9x2BxBFxA9xEBx33xBFxA9xEDx3BxBFxA9xEFx43xBFxA9xF1x4BxBFxA9xF3x53xBFxA9xF5x5FxBFxA9xF8x67xBFxA9xFAx6FxBFxA9xFCx77xBFxA9xFEx7FxBFxA9x11x00x00x94xFEx7FxC1xA8xFCx77xC1xA8xFAx6FxC1xA8xF8x67xC1xA8xF5x5FxC1xA8xF3x53xC1xA8xF1x4BxC1xA8xEFx43xC1xA8xEDx3BxC1xA8xEBx33xC1xA8xE9x2BxC1xA8xE7x23xC1xA8xE5x1BxC1xA8xE3x13xC1xA8xE1x0BxC1xA8xC0x03x5FxD6x0Ax17x00x10x4Ax01x40xF9x0Bx7Cx00x91x6BxEDx7Cx92x4Cx05x40xF9x8Cx05x00x91x4Cx05x00xF9x4Cx01x40xF9"
    b = b + "x8Cx01x0Bx8Bx4Cx01x00xF9x4Cx09x40xF9xCCx00x00xB4x7Fx01x0CxEBx89x00x00x54x20x33x20xD4xD5x03x20x1FxD5x03x20x1Fx40x11x40xF9xC0x03x00xB4xEEx03x1FxAAx0Fx08x80xD2x60x03x00xB4x0Dx04x40xF9xADxF9x40x92xBFx01x0BxEBxC2x00x00x54xEEx03x00xAAx00x00x40xF9xEFx05x00xD1x0FxFFxFFxB5x12x00x00x14x0Cx00x40xF9x6Ex00x00xB4xCCx01x00xF9x02x00x00x14x4Cx11x00xF9x4Cx2Dx40xF9x8Cx05x00xD1x4Cx2Dx00xF9x0Bx04x00xF9x4Cx0Dx40xF9x0Cx00x00xF9x40x0Dx00xF9x4Cx41x40xF9x8Cx05x00x91x4Cx41x00xF9x00x40x00x91x10x00x00x14"
    b = b + "xE0x03x16xAAxD6x02x0Bx8Bx4Cx29x40xF9xDFx02x0CxEBx49x00x00x54xD9xFFxFFx17x0Bx04x00xF9x4Cx0Dx40xF9x0Cx00x00xF9x40x0Dx00xF9x4Cx41x40xF9x8Cx05x00x91x4Cx41x00xF9x56x3Dx00xF9x00x40x00x91x4Cx1Dx40xF9x8Cx05x00x91x4Cx1Dx00xF9x4Dx19x40xF9x2Dx01x00xB4x9Fx01x0DxEBxE3x00x00x54xE0x0Fx1FxF8x06x00x00x94xE0x07x41xF8xEAx0Dx00x10x4Ax01x40xF9x5Fx1Dx00xF9xC0x03x5FxD6xFEx7FxBFxA9x04x00x00x94x32x00x00x94xFEx7FxC1xA8xC0x03x5FxD6xF3x53xBFxA9xF5x5BxBFxA9xF7x63xBFxA9xF9x6BxBFxA9xFBx73xBFxA9xFEx7FxBFxA9"
    b = b + "x15x0Cx00x10xB5x02x40xF9xF7x03x1FxAAxF3x03x00x91xB8x32x40xF9x7Fx02x18xEBxAAx00x00x54x60x02x40xF9x14x00x00x94x73x22x00x91xFBxFFxFFx17xF3x03x14xAAxB8x4Ax40xF9x7Fx02x18xEBxAAx00x00x54x60x02x40xF9x0Cx00x00x94x73x22x00x91xFBxFFxFFx17xB7x46x00xF9xE0x03x17xAAxFEx7FxC1xA8xFBx73xC1xA8xF9x6BxC1xA8xF7x63xC1xA8xF5x5BxC1xA8xF3x53xC1xA8xC0x03x5FxD6xA1x26x40xF9x1Fx00x01xEBx43x01x00x54xA1x3Ex40xF9x1Fx00x01xEBxE2x00x00x54x02x20x00xD1x43x00x40xF9x83x00xF8xB7x63x00x41xB2x43x00x00xF9xF7x06x00x91"
    b = b + "xC0x03x5FxD6xF3x53xBFxA9xF5x5BxBFxA9xF7x63xBFxA9xF9x6BxBFxA9xFBx73xBFxA9xFEx7FxBFxA9x35x06x00x10xB5x02x40xF9xB3x0Ex40xF9xB8x62x00x91xF7x03x1FxAAxD3x02x00xB4x60x06x40xF9xC0x00xF8xB6x00xF8x40x92x60x06x00xF9xF8x03x13xAAx73x02x40xF9xF9xFFxFFx17x79x02x40xF9x19x03x00xF9xBAx12x40xF9x7Ax02x00xF9xB3x12x00xF9xBAx42x40xF9x5Ax07x00xD1xBAx42x00xF9xBAx2Ex40xF9x5Ax07x00x91xBAx2Ex00xF9xF7x06x00x91xF3x03x19xAAxEBxFFxFFx17xE0x03x17xAAxFEx7FxC1xA8xFBx73xC1xA8xF9x6BxC1xA8xF7x63xC1xA8xF5x5BxC1xA8"
    b = b + "xF3x53xC1xA8xC0x03x5FxD6xCAx01x00x10x4Ax01x40xF9x5Fx01x00xF9x5Fx0Dx00xF9x5Fx11x00xF9x5Fx15x00xF9x5Fx1Dx00xF9x5Fx2Dx00xF9x5Fx41x00xF9x4Bx25x40xF9x4Bx3Dx00xF9xF6x03x0BxAAxC0x03x5FxD6x1Fx20x03xD5"
    b = b + zeros(8)
    let pad = 0
    while pad < 408 { b = b + hb(0)  pad = pad + 1 }
    emit b
}

func emitSetField(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 0) + e_movr(11, 1) + e_movr(12, 2)
    c = c + e_movr(13, 10) + e_cbz(13, 64)
    c = c + e_ldr0(14, 13) + e_movz(15, 0)
    c = c + e_ldrbO(3, 14, 15) + e_ldrbO(4, 11, 15) + e_cmp(3, 4) + e_bne(16)
    c = c + e_cbz(3, 20) + e_addi(15, 15, 1) + e_b(0 - 24)
    c = c + e_ldr8(13, 13, 2) + e_b(0 - 44)
    c = c + e_str8(12, 13, 1) + e_movr(0, 10) + e_movr(30, 26) + e_ret()
    c = c + e_movz(0, 24) + e_bl(allocOff - (thisOff + 88))
    c = c + e_str0(11, 0) + e_str8(12, 0, 1) + e_str8(10, 0, 2) + e_movr(30, 26) + e_ret()
    emit c
}
func emitGetField(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(11, 0) + e_movr(10, 1)        // [0,4,8] lr; name; cur=env
    c = c + e_cbz(10, 60)                                         // [12] .loop: cur==0 -> .notfound (72)
    c = c + e_ldr0(0, 10) + e_movz(2, 0)                          // [16,20] x0=cur.name; i=0
    c = c + e_ldrbO(3, 0, 2) + e_ldrbO(4, 11, 2)                  // [24,28] .sc: curname[i]; name[i]
    c = c + e_cmp(3, 4) + e_bne(16)                               // [32,36] differ -> .nomatch (52)
    c = c + e_cbz(3, 20) + e_addi(2, 2, 1)                        // [40,44] both 0 -> .match (60); i++
    c = c + e_b(0 - 24)                                           // [48] -> .sc (24)
    c = c + e_ldr8(10, 10, 2) + e_b(0 - 44)                       // [52,56] .nomatch: cur=prev; -> .loop (12)
    c = c + e_ldr8(0, 10, 1) + e_movr(30, 26) + e_ret()          // [60,64,68] .match: x0=cur.val; ret
    c = c + e_movz(0, 1) + e_bl(allocOff - (thisOff + 76))        // [72,76] .notfound: x0=alloc(1)
    c = c + e_strb(31, 0) + e_movr(30, 26) + e_ret()            // [80,84,88] *x0=0 (""); ret
    emit c
}
// ── M2 float encoders + boxing helpers (verbatim from elf.k) ──
func e_scvtf(dd, xn) { emit wordHL(40546, xn * 32 + dd) }
func e_fcvtzs(xd, dn) { emit wordHL(40568, dn * 32 + xd) }
func e_fadd(dd, dn, dm) { emit wordHL(7776 + dm, 10240 + dn * 32 + dd) }
func e_fsub(dd, dn, dm) { emit wordHL(7776 + dm, 14336 + dn * 32 + dd) }
func e_fmul(dd, dn, dm) { emit wordHL(7776 + dm, 2048 + dn * 32 + dd) }
func e_fdiv(dd, dn, dm) { emit wordHL(7776 + dm, 6144 + dn * 32 + dd) }
func e_fneg(dd, dn) { emit wordHL(7777, 16384 + dn * 32 + dd) }
func e_fabs(dd, dn) { emit wordHL(7776, 49152 + dn * 32 + dd) }
func e_frintm(dd, dn) { emit wordHL(7781, 16384 + dn * 32 + dd) }
func e_frintp(dd, dn) { emit wordHL(7780, 49152 + dn * 32 + dd) }
func e_fsqrt(dd, dn) { emit wordHL(7777, 49152 + dn * 32 + dd) }
func e_fcmp(dn, dm) { emit wordHL(7776 + dm, 8192 + dn * 32) }
func e_fcmp0(dn) { emit wordHL(7776, 8200 + dn * 32) }
func e_ldrd(dt, xn) { emit wordHL(64832, xn * 32 + dt) }
func e_strd(dt, xn) { emit wordHL(64768, xn * 32 + dt) }
func c_load64(rd, v) {
    emit e_movz(rd, v % 65536) + e_movk16(rd, (v / 65536) % 65536) + e_movk32(rd, 0) + e_movk48(rd, 0)
}

func emitFLoad1() {
    emit e_tst1(0) + e_bne(16) + e_cbz(0, 12) + e_ldrd(0, 0) + e_ret() + e_asrImm1(0, 0) + e_scvtf(0, 0) + e_ret()
}
func emitFLoad2() {
    emit e_tst1(1) + e_bne(16) + e_cbz(1, 12) + e_ldrd(1, 1) + e_ret() + e_asrImm1(1, 1) + e_scvtf(1, 1) + e_ret()
}
func emitFBox(allocOff, thisOff) {
    emit e_movr(24, 30) + e_movz(0, 8) + e_bl(allocOff - (thisOff + 8))
        + e_strd(0, 0) + e_movr(30, 24) + e_ret()
}
func emitFFormat(allocOff, thisOff) {
    let s = e_movr(25, 30) + e_asrImm1(1, 1) + e_tst1(0) + e_bne(20)
    s = s + e_cbz(0, 16) + e_ldrd(0, 0) + e_b(16) + e_nop()
    s = s + e_asrImm1(0, 0) + e_scvtf(0, 0)
    s = s + e_fcmp0(0) + e_cset(13, 5) + e_fabs(0, 0)
    s = s + e_movr(14, 1) + e_movz(3, 1) + e_movr(4, 1)
    s = s + e_cbz(4, 20) + e_movz(5, 10) + e_mul(3, 3, 5) + e_subi(4, 4, 1) + e_b(0 - 16)
    s = s + e_movr(15, 3) + e_scvtf(1, 3) + e_fmul(0, 0, 1)
    s = s + e_movz(2, 1) + e_scvtf(2, 2) + e_movz(3, 2) + e_scvtf(3, 3) + e_fdiv(2, 2, 3)
    s = s + e_fadd(0, 0, 2) + e_frintm(0, 0) + e_fcvtzs(16, 0)
    s = s + e_movz(0, 48) + e_bl(allocOff - (thisOff + 132))
    s = s + e_addi(6, 0, 47) + e_movz(7, 0) + e_strb(7, 6) + e_subi(6, 6, 1) + e_movr(8, 14)
    s = s + e_cbz(8, 40) + e_movz(5, 10) + e_udiv(9, 16, 5) + e_msub(10, 9, 5, 16)
    s = s + e_addi(10, 10, 48) + e_strb(10, 6) + e_subi(6, 6, 1) + e_movr(16, 9) + e_subi(8, 8, 1) + e_b(0 - 36)
    s = s + e_cbz(14, 16) + e_movz(7, 46) + e_strb(7, 6) + e_subi(6, 6, 1)
    s = s + e_movz(5, 10) + e_udiv(9, 16, 5) + e_msub(10, 9, 5, 16) + e_addi(10, 10, 48)
    s = s + e_strb(10, 6) + e_subi(6, 6, 1) + e_movr(16, 9) + e_cbnz(16, 0 - 24)
    s = s + e_cbz(13, 16) + e_movz(7, 45) + e_strb(7, 6) + e_subi(6, 6, 1)
    s = s + e_addi(0, 6, 1) + "x1Fx00x40xF2x40x01x00x54xE5x03x00xAAx06x04x00xD1xA2x00x40x39xC2x00x00x39x82x00x00x34xA5x04x00x91xC6x04x00x91xFBxFFxFFx17x00x04x00xD1" + e_movr(30, 25) + e_ret()
    emit s
}

func e_strbR(wt, xn, xm) { let p = 26624 + xn * 32 + wt  emit wordHL(14368 + xm + p / 65536, p % 65536) }
func e_bgt(dsp) { let q = dsp / 4  if q < 0 { q = q + 524288 }  let p = q * 32 + 12 emit wordHL(21504 + p / 65536, p % 65536) }
func e_movn(rd, imm) { let p = imm * 32 + rd  emit wordHL(37504 + p / 65536, p % 65536) }
func emitPrintWin(thisOff, gshRva, wfRva, nlRva, negImm) {
    // ABI-safe: preserve x24-x27. WriteFile clobbers x13-x15, and callers
    // (e.g. sKpDisp keeps its LR in x25) may hold values in callee-saved regs.
    let c = e_stp(24, 25, 31, -2) + e_stp(26, 27, 31, -2) + e_movr(26, 30)   // [0,4,8]
    c = c + e_movr(1, 0) + e_movz(2, 0)                                       // [12,16]
    c = c + e_ldrbO(3, 1, 2) + e_cbz(3, 12) + e_addi(2, 2, 1) + e_b(0 - 12)   // [20..32] strlen
    c = c + e_movr(24, 2) + e_movr(25, 1) + e_movn(0, negImm)                 // [36,40,44]
    c = c + e_bl(gshRva - (thisOff + 48)) + e_movr(27, 0)                     // [48,52] handle
    c = c + e_movr(0, 27) + e_movr(1, 25) + e_movr(2, 24)                     // [56,60,64]
    c = c + e_subi(31, 31, 16) + e_addi(3, 31, 0) + e_movz(4, 0)                 // [68,72,76]
    c = c + e_bl(wfRva - (thisOff + 80)) + e_addi(31, 31, 16)                 // [80,84]
    c = c + e_movr(0, 27) + e_adrp(1, thisOff + 92, nlRva) + e_addi(1, 1, nlRva % 4096) + e_movz(2, 1)  // [88..100]
    c = c + e_subi(31, 31, 16) + e_addi(3, 31, 0) + e_movz(4, 0)                 // [104,108,112]
    c = c + e_bl(wfRva - (thisOff + 116)) + e_addi(31, 31, 16)                // [116,120]
    c = c + e_movz(0, 0) + e_movr(30, 26) + e_ldp(26, 27, 31, 2) + e_ldp(24, 25, 31, 2) + e_ret()  // [124..140]
    emit c
}
func emitSbNew(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movz(0, 272)                       // [0] lr; size=16+256
    c = c + e_bl(allocOff - (thisOff + 8))                        // [8] x0=handle
    c = c + e_movz(1, 256) + e_str0(1, 0)                         // [12] [handle]=cap=256
    c = c + e_str8(31, 0, 1) + e_strbO(31, 0, 16)                 // [20] [handle+8]=len=0; data[0]=0
    c = c + e_movr(30, 26) + e_ret()                             // [28] return handle (x0)
    emit c
}
func emitSbAppend(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 1) + e_movr(11, 0)        // [0] lr; handle; s
    c = c + e_movz(12, 0)                                         // [12] slen=0
    c = c + e_ldrbO(3, 11, 12) + e_cbz(3, 12) + e_addi(12, 12, 1) + e_b(0 - 12)  // [16] strlen(s)->x12
    c = c + e_ldr8(13, 10, 1)                                     // [32] len=[handle+8]
    c = c + e_addr(4, 13, 12) + e_addi(4, 4, 1)                   // [36] need=len+slen+1
    c = c + e_ldr0(5, 10) + e_cmp(4, 5) + e_ble(64)               // [44] cap=[handle]; need<=cap -> .nogrow (116)
    c = c + e_movz(6, 2) + e_mul(6, 4, 6)                         // [56] newcap=need*2
    c = c + e_addi(0, 6, 16) + e_bl(allocOff - (thisOff + 68))    // [64] x0=alloc(newcap+16)=nb
    c = c + e_movr(7, 0) + e_movz(8, 0) + e_addi(14, 13, 16)      // [72] nb; i=0; count=len+16
    c = c + e_cmp(8, 14) + e_bge(20)                              // [84] .cpold: i>=count -> .cpolddone (108)
    c = c + e_ldrbO(3, 10, 8) + e_strbR(3, 7, 8) + e_addi(8, 8, 1) + e_b(0 - 20)  // [92] nb[i]=handle[i]
    c = c + e_str0(6, 7) + e_movr(10, 7)                          // [108] .cpolddone: [nb]=newcap; handle=nb
    c = c + e_addi(4, 10, 16) + e_addr(4, 4, 13)                  // [116] .nogrow: x4=handle+16+len (dst)
    c = c + e_movz(8, 0)                                          // [124] i=0
    c = c + e_cmp(8, 12) + e_bge(20)                              // [128] .cpapp: i>=slen -> .cpappdone (152)
    c = c + e_ldrbO(3, 11, 8) + e_strbR(3, 4, 8) + e_addi(8, 8, 1) + e_b(0 - 20)  // [136] dst[i]=s[i]
    c = c + e_addr(5, 13, 12) + e_str8(5, 10, 1)                  // [152] .cpappdone: newlen=len+slen; [handle+8]=newlen
    c = c + e_strbR(31, 4, 12)                                    // [160] dst[slen]=0
    c = c + e_movr(0, 10) + e_movr(30, 26) + e_ret()             // [164] return handle
    emit c
}
func emitSbToString() {
    emit e_addi(0, 0, 16) + e_ret()
}
func emitCount() {
    let c = e_ldrb0(3, 0) + e_cbz(3, 52)                           // [0] empty -> .zero (56)
    c = c + e_movz(1, 0) + e_movz(2, 0) + e_movz(9, 44)            // [8] commas=0; i=0; x9=','
    c = c + e_ldrbO(3, 0, 2) + e_cbz(3, 24)                        // [20] .cl: c=s[i]; c==0 -> .done (48)
    c = c + e_cmp(3, 9) + e_bne(8)                                 // [28] c!=',' -> .cont (40)
    c = c + e_addi(1, 1, 1)                                        // [36] commas++
    c = c + e_addi(2, 2, 1) + e_b(0 - 24)                          // [40] .cont: i++; -> .cl (20)
    c = c + e_addi(0, 1, 1) + e_ret()                             // [48] .done: x0=commas+1
    c = c + e_movz(0, 0) + e_ret()                                // [56] .zero: x0=0
    emit c
}
func emitSubstr(allocOff, thisOff) {
    let c = e_movr(26, 30)                                     // save x30 (clobbered by bl kr_alloc)
    c = c + e_cmpi0(1) + e_bge(8) + e_movz(1, 0)
    c = c + e_cmp(2, 1) + e_bge(8) + e_movr(2, 1)
    c = c + e_movz(5, 0) + e_ldrbO(6, 0, 5) + e_cbz(6, 12)
    c = c + e_addi(5, 5, 1) + e_b(0 - 12)
    c = c + e_cmp(2, 5) + e_ble(8) + e_movr(2, 5)
    c = c + e_subr(3, 2, 1) + e_addr(4, 0, 1)                  // x3=len=end-start, x4=src=s+start
    c = c + e_movr(10, 3) + e_movr(11, 4) + e_addi(0, 3, 1)    // save len/src, x0=size=len+1
    c = c + e_bl(allocOff - (thisOff + 80))                    // x0=dst (clobbers x0/x15/x22/x30)
    c = c + e_movz(5, 0) + e_cmp(5, 10) + e_bhs(20)            // i=0; .cl: i<len? no -> .done
    c = c + e_ldrbO(6, 11, 5) + e_strbR(6, 0, 5) + e_addi(5, 5, 1) + e_b(0 - 20) // dst[i]=src[i]; i++
    c = c + e_strbR(31, 0, 10) + e_movr(30, 26) + e_ret()      // .done: dst[len]=0; restore x30; ret
    emit c
}
func emitTrim(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 0) + e_movz(6, 0)           // [0] lr; x10=s; len=0
    c = c + e_ldrbO(3, 10, 6) + e_cbz(3, 12) + e_addi(6, 6, 1) + e_b(0 - 12)  // [12] strlen->x6
    c = c + e_movz(3, 0)                                            // [28] start=0
    c = c + e_cmp(3, 6) + e_bge(28)                                 // [32] .ls: start>=len -> .startdone (64)
    c = c + e_ldrbO(4, 10, 3) + e_subi(5, 4, 33) + e_cmpi0(5) + e_bge(12)  // [40] c>=33 -> .startdone (64)
    c = c + e_addi(3, 3, 1) + e_b(0 - 28)                           // [56] start++; -> .ls (32)
    c = c + e_movr(4, 6)                                            // [64] .startdone: end=len
    c = c + e_cmp(4, 3) + e_ble(32)                                 // [68] .le: end<=start -> .enddone (104)
    c = c + e_subi(5, 4, 1) + e_ldrbO(9, 10, 5) + e_subi(5, 9, 33) + e_cmpi0(5) + e_bge(12)  // [76] s[end-1]>=33 -> .enddone (104)
    c = c + e_subi(4, 4, 1) + e_b(0 - 32)                           // [96] end--; -> .le (68)
    c = c + e_subr(7, 4, 3) + e_addi(0, 7, 1)                       // [104] .enddone: newlen=end-start; x0=newlen+1
    c = c + e_bl(allocOff - (thisOff + 112)) + e_movr(14, 0)        // [112] alloc -> x14=buf
    c = c + e_movz(5, 0)                                            // [120] i=0
    c = c + e_cmp(5, 7) + e_bge(24)                                 // [124] .cp: i>=newlen -> .done (152)
    c = c + e_addr(9, 3, 5) + e_ldrbO(4, 10, 9) + e_strbR(4, 14, 5) + e_addi(5, 5, 1) + e_b(0 - 24)  // [132] buf[i]=s[start+i]
    c = c + e_strbR(31, 14, 7) + e_movr(0, 14) + e_movr(30, 26) + e_ret()  // [152] .done: buf[newlen]=0; return
    emit c
}
func emitStartsWith() {
    let c = e_movz(3, 0)                                            // [0] i=0
    c = c + e_ldrbO(4, 0, 3) + e_cbz(4, 24)                         // [4] .cl: pc=prefix[i]; ==0 -> .yes (32)
    c = c + e_ldrbO(5, 1, 3) + e_cmp(4, 5) + e_bne(20)              // [12] sc=s[i]; differ -> .no (40)
    c = c + e_addi(3, 3, 1) + e_b(0 - 24)                           // [24] i++; -> .cl (4)
    c = c + e_movz(0, 1) + e_ret()                                  // [32] .yes: x0=1
    c = c + e_movz(0, 0) + e_ret()                                  // [40] .no: x0=0
    emit c
}
func emitEndsWith() {
    let c = e_movz(6, 0)                                            // [0] slen=0
    c = c + e_ldrbO(3, 1, 6) + e_cbz(3, 12) + e_addi(6, 6, 1) + e_b(0 - 12)  // [4] strlen(s)->x6
    c = c + e_movz(7, 0)                                            // [20] suflen=0
    c = c + e_ldrbO(3, 0, 7) + e_cbz(3, 12) + e_addi(7, 7, 1) + e_b(0 - 12)  // [24] strlen(suffix)->x7
    c = c + e_cmp(7, 6) + e_bgt(52)                                 // [40] suflen>slen -> .no (96)
    c = c + e_subr(8, 6, 7) + e_movz(3, 0)                          // [48] start=slen-suflen; i=0
    c = c + e_ldrbO(4, 0, 3) + e_cbz(4, 28)                         // [56] .cl: suf[i]; ==0 -> .yes (88)
    c = c + e_addr(5, 8, 3) + e_ldrbO(9, 1, 5) + e_cmp(4, 9) + e_bne(20)  // [64] s[start+i]; differ -> .no (96)
    c = c + e_addi(3, 3, 1) + e_b(0 - 28)                           // [80] i++; -> .cl (56)
    c = c + e_movz(0, 1) + e_ret()                                  // [88] .yes
    c = c + e_movz(0, 0) + e_ret()                                  // [96] .no
    emit c
}
func emitRepeat(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 1) + e_movr(11, 0)          // [0] lr; x10=s; x11=n
    c = c + e_movz(6, 0)                                            // [12] slen=0
    c = c + e_ldrbO(3, 10, 6) + e_cbz(3, 12) + e_addi(6, 6, 1) + e_b(0 - 12)  // [16] strlen(s)->x6
    c = c + e_mul(0, 6, 11) + e_addi(0, 0, 1)                       // [32] x0 = slen*n + 1
    c = c + e_bl(allocOff - (thisOff + 40))                         // [40] x0=buf
    c = c + e_movr(14, 0) + e_movr(1, 0) + e_movz(12, 0)            // [44] x14=buf; x1=cursor; k=0
    c = c + e_cmp(12, 11) + e_bge(44)                               // [56] .outer: k>=n -> .term (104)
    c = c + e_movz(3, 0)                                            // [64] j=0
    c = c + e_cmp(3, 6) + e_bge(24)                                 // [68] .inner: j>=slen -> .nextk (96)
    c = c + e_ldrbO(4, 10, 3) + e_strb(4, 1) + e_addi(1, 1, 1) + e_addi(3, 3, 1) + e_b(0 - 24)  // [76] copy s[j]
    c = c + e_addi(12, 12, 1) + e_b(0 - 44)                         // [96] .nextk: k++; -> .outer (56)
    c = c + e_strb(31, 1) + e_movr(0, 14) + e_movr(30, 26) + e_ret()  // [104] .term: *x1=0; return buf
    emit c
}
// emitRange: x1=start, x0=end (raw ints) -> fresh comma-string
// "start,...,end-1" (empty string when end <= start). Ported from the
// Linux aarch64 backend; uses sAlloc + sStrInt. 164 bytes.
func emitRange(allocOff, strIntOff, thisOff) { emit "xFAx03x1ExAAxF9x03x01xAAxEBx03x00xAAx02x00x01xCBx5Fx00x00xF1xEDx03x00x54x83x01x80xD2x40x7Cx03x9Bx00x08x00x91x77xE6xFFx97xECx03x00xAAxEDx03x00xAAx3Fx03x0BxEBx6Ax02x00x54xE0x03x19xAAx20xFBx7FxD3x00x00x40xB2xEFxE6xFFx97x04x00x40x39xA4x00x00xB4xA4x01x00x39x00x04x00x91xADx05x00x91xFBxFFxFFx17x25x07x00x91xBFx00x0BxEBx8Ax00x00x54x84x05x80xD2xA4x01x00x39xADx05x00x91x39x07x00x91xEDxFFxFFx17xBFx01x00x39xE0x03x0CxAAxFEx03x1AxAAxC0x03x5FxD6x20x00x80xD2x5BxE6xFFx97x1Fx00x00x39xFEx03x1AxAAxC0x03x5FxD6" }
// emitMkDirA: x0 = tagged path string -> CreateDirectoryA(path, NULL),
// result tagged as BOOL. CreateDirectoryA thunk = import idx 19.
func emitMkDirA(thisOff, thunkOff) {
    // NB: x0 arrives as a RAW string pointer (Scheme A strings are untagged
    // even pointers) — do NOT asr#1 it; that would halve the pointer.
    // LR (x30) MUST be saved/restored around the kernel32 call: the bl thunk
    // clobbers x30, and without the save the helper's ret jumps into the void
    // (the mkdir hang: CreateDirectoryA succeeded, the process never returned).
    let c = e_movr(24, 30)                       // [0] save lr in x24
    c = c + e_movz(1, 0)                         // [4] lpSecurityAttributes = NULL
    c = c + e_bl(thunkOff - (thisOff + 8))       // [8] bl CreateDirectoryA
    c = c + e_lsl1(0, 0) + e_orrImm1(0, 0)       // [12] tag BOOL 0/1
    c = c + e_movr(30, 24)                       // [16] restore lr
    c = c + e_ret()                              // [20]
    emit c
}
// emitPow: x0=exp (raw), x1=base (raw) -> x0 = base^exp. 32 bytes.
func emitPow() {
    let c = e_movz(2, 1)                                          // [0] result=1
    c = c + e_cmpi0(0) + e_beq(16)                                // [4] .lp: exp==0 -> .done (24)
    c = c + e_mul(2, 2, 1) + e_subi(0, 0, 1) + e_b(0 - 16)        // [12] result*=base; exp--; -> .lp (4)
    c = c + e_movr(0, 2) + e_ret()                                // [24] .done: x0=result
    emit c
}
func emitContains() {
    let c = e_movz(6, 0)                                            // [0] slen=0
    c = c + e_ldrbO(3, 1, 6) + e_cbz(3, 12) + e_addi(6, 6, 1) + e_b(0 - 12)  // [4] strlen(s)->x6
    c = c + e_movz(7, 0)                                            // [20] sublen=0
    c = c + e_ldrbO(3, 0, 7) + e_cbz(3, 12) + e_addi(7, 7, 1) + e_b(0 - 12)  // [24] strlen(sub)->x7
    c = c + e_movz(8, 0)                                            // [40] start=0
    c = c + e_addr(9, 8, 7) + e_cmp(9, 6) + e_bgt(60)               // [44] .outer: start+sublen>slen -> .no (112)
    c = c + e_movz(3, 0)                                            // [56] j=0
    c = c + e_cmp(3, 7) + e_bge(40)                                 // [60] .inner: j>=sublen -> .yes (104)
    c = c + e_addr(5, 8, 3) + e_ldrbO(4, 1, 5) + e_ldrbO(9, 0, 3) + e_cmp(4, 9) + e_bne(12)  // [68] s[start+j]!=sub[j] -> .nextstart (96)
    c = c + e_addi(3, 3, 1) + e_b(0 - 32)                           // [88] j++; -> .inner (60)
    c = c + e_addi(8, 8, 1) + e_b(0 - 56)                           // [96] .nextstart: start++; -> .outer (44)
    c = c + e_movz(0, 1) + e_ret()                                  // [104] .yes
    c = c + e_movz(0, 0) + e_ret()                                  // [112] .no
    emit c
}
func emitIndexOf() {
    let c = e_movz(6, 0)                                            // [0] slen=0
    c = c + e_ldrbO(3, 1, 6) + e_cbz(3, 12) + e_addi(6, 6, 1) + e_b(0 - 12)  // [4] strlen(s)->x6
    c = c + e_movz(7, 0)                                            // [20] sublen=0
    c = c + e_ldrbO(3, 0, 7) + e_cbz(3, 12) + e_addi(7, 7, 1) + e_b(0 - 12)  // [24] strlen(sub)->x7
    c = c + e_movz(8, 0)                                            // [40] start=0
    c = c + e_addr(9, 8, 7) + e_cmp(9, 6) + e_bgt(60)               // [44] .outer: start+sublen>slen -> .notfound (112)
    c = c + e_movz(3, 0)                                            // [56] j=0
    c = c + e_cmp(3, 7) + e_bge(40)                                 // [60] .inner: j>=sublen -> .found (104)
    c = c + e_addr(5, 8, 3) + e_ldrbO(4, 1, 5) + e_ldrbO(9, 0, 3) + e_cmp(4, 9) + e_bne(12)  // [68] mismatch -> .nextstart (96)
    c = c + e_addi(3, 3, 1) + e_b(0 - 32)                           // [88] j++; -> .inner (60)
    c = c + e_addi(8, 8, 1) + e_b(0 - 56)                           // [96] .nextstart: start++; -> .outer (44)
    c = c + e_movr(0, 8) + e_ret()                                  // [104] .found: return start
    c = c + e_movn(0, 0) + e_ret()                                  // [112] .notfound: return -1
    emit c
}
func emitToUpper(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 0) + e_movz(11, 0)          // [0] lr; x10=s; len=0
    c = c + e_ldrbO(3, 10, 11) + e_cbz(3, 12) + e_addi(11, 11, 1) + e_b(0 - 12)  // [12] .sl: strlen -> x11
    c = c + e_addi(0, 11, 1) + e_bl(allocOff - (thisOff + 32))      // [28] x0=alloc(len+1)
    c = c + e_movr(14, 0) + e_movz(3, 0)                            // [36] x14=buf; i=0
    c = c + e_cmp(3, 11) + e_bge(48)                                // [44] .cl: i>=len -> .done (92)
    c = c + e_ldrbO(4, 10, 3)                                       // [52] w4=s[i]
    c = c + e_subi(5, 4, 97) + e_cmpi0(5) + e_blt(20)               // [56] c<'a' -> .store (84)
    c = c + e_subi(5, 4, 123) + e_cmpi0(5) + e_bge(8)               // [68] c>'z' -> .store (84)
    c = c + e_subi(4, 4, 32)                                        // [80] c -= 32
    c = c + e_strbR(4, 14, 3) + e_addi(3, 3, 1) + e_b(0 - 48)       // [84] .store: buf[i]=c; i++; -> .cl (44)
    c = c + e_strbR(31, 14, 11) + e_movr(0, 14) + e_movr(30, 26) + e_ret()  // [96] .done: buf[len]=0; return buf
    emit c
}
func emitToLower(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 0) + e_movz(11, 0)          // [0]
    c = c + e_ldrbO(3, 10, 11) + e_cbz(3, 12) + e_addi(11, 11, 1) + e_b(0 - 12)  // [12] strlen
    c = c + e_addi(0, 11, 1) + e_bl(allocOff - (thisOff + 32))      // [28] alloc
    c = c + e_movr(14, 0) + e_movz(3, 0)                            // [36]
    c = c + e_cmp(3, 11) + e_bge(48)                                // [44] .cl
    c = c + e_ldrbO(4, 10, 3)                                       // [52]
    c = c + e_subi(5, 4, 65) + e_cmpi0(5) + e_blt(20)               // [56] c<'A' -> .store
    c = c + e_subi(5, 4, 91) + e_cmpi0(5) + e_bge(8)                // [68] c>'Z' -> .store
    c = c + e_addi(4, 4, 32)                                        // [80] c += 32
    c = c + e_strbR(4, 14, 3) + e_addi(3, 3, 1) + e_b(0 - 48)       // [84] .store
    c = c + e_strbR(31, 14, 11) + e_movr(0, 14) + e_movr(30, 26) + e_ret()  // [96] .done
    emit c
}
func emitReverse(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 0) + e_movz(11, 0)          // [0]
    c = c + e_ldrbO(3, 10, 11) + e_cbz(3, 12) + e_addi(11, 11, 1) + e_b(0 - 12)  // [12] strlen -> x11
    c = c + e_addi(0, 11, 1) + e_bl(allocOff - (thisOff + 32))      // [28] alloc
    c = c + e_movr(14, 0) + e_movz(3, 0)                            // [36] buf; i=0
    c = c + e_cmp(3, 11) + e_bge(28)                                // [44] .cl: i>=len -> .done (76)
    c = c + e_subr(5, 11, 3) + e_subi(5, 5, 1) + e_ldrbO(4, 10, 5)  // [52] x5=len-1-i; w4=s[x5]
    c = c + e_strbR(4, 14, 3) + e_addi(3, 3, 1) + e_b(0 - 28)       // [64] buf[i]=w4; i++; -> .cl (44)
    c = c + e_strbR(31, 14, 11) + e_movr(0, 14) + e_movr(30, 26) + e_ret()  // [76] .done
    emit c
}
func emitIndex(allocOff, cacheRva, thisOff) {
    // Cache (ptr, len, first_byte) in three BSS qwords so repeated indexing
    // into the same long string does not re-scan strlen on every access
    // (peChecksum over a 100KB+ hex PE image was O(n^2) otherwise).
    let c = sbNew()
    c = sbAppend(c, e_movr(26, 30))                                     // 0: save lr
    let pl = len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(9, thisOff + pl, cacheRva))                // 4,8: x9=&cache
    c = sbAppend(c, e_ldr0(2, 9))                                        // 12: cached ptr
    c = sbAppend(c, e_cmp(2, 1))                                         // 16
    c = sbAppend(c, e_bne(40))                                           // 20 -> miss (60)
    c = sbAppend(c, e_ldr8(4, 9, 1))                                     // 24: cached len
    c = sbAppend(c, e_ldrbO(3, 1, 4))                                    // 28: byte at cached len
    c = sbAppend(c, e_cbnz(3, 28))                                       // 32 -> miss (60)
    c = sbAppend(c, e_ldr8(3, 9, 2))                                     // 36: cached first byte
    c = sbAppend(c, e_ldrb0(5, 1))                                       // 40: current first byte
    c = sbAppend(c, e_cmp(3, 5))                                         // 44
    c = sbAppend(c, e_bne(12))                                           // 48 -> miss (60)
    c = sbAppend(c, e_movr(2, 4))                                        // 52: len for bounds
    c = sbAppend(c, e_b(40))                                             // 56 -> check (96)
    c = sbAppend(c, e_movz(2, 0))                                        // 60: miss: len=0
    c = sbAppend(c, e_ldrbO(3, 1, 2) + e_cbz(3, 12) + e_addi(2, 2, 1) + e_b(0 - 12)) // 64..76 scan -> 80
    c = sbAppend(c, e_ldrb0(3, 1))                                       // 80: first byte
    c = sbAppend(c, e_str0(1, 9) + e_str8(2, 9, 1) + e_str8(3, 9, 2))    // 84,88,92: store cache
    c = sbAppend(c, e_cmpi0(0) + e_blt(44))                              // 96,100 -> invalid (144)
    c = sbAppend(c, e_cmp(0, 2) + e_bhs(36))                             // 104,108 -> invalid (144)
    c = sbAppend(c, e_ldrbO(2, 1, 0) + e_movr(10, 2))                    // 112,116
    c = sbAppend(c, e_movz(0, 2))                                        // 120
    let pa = len(sbToString(c)) / 3
    c = sbAppend(c, e_bl(allocOff - (thisOff + pa)))                     // 124: alloc(2)
    c = sbAppend(c, e_strb(10, 0) + e_strbO(31, 0, 1))                   // 128,132
    c = sbAppend(c, e_movr(30, 26) + e_ret())                            // 136,140
    c = sbAppend(c, e_movz(0, 1))                                        // 144: invalid
    let pb = len(sbToString(c)) / 3
    c = sbAppend(c, e_bl(allocOff - (thisOff + pb)))                     // 148: alloc(1)
    c = sbAppend(c, e_strbO(31, 0, 0) + e_movr(30, 26) + e_ret())        // 152,156,160
    emit sbToString(c)
}
func emitSplit(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(11, 0) + e_movr(10, 1) + e_movz(9, 44)  // [0] lr; rem=idx; ptr=list; x9=','
    c = c + e_cmpi0(11) + e_beq(32)                                // [16] .skip: rem==0 -> .scan_setup (48)
    c = c + e_ldrb0(3, 10) + e_cbz(3, 112)                         // [24] c=[ptr]; c==0 -> .empty (140)
    c = c + e_addi(10, 10, 1) + e_cmp(3, 9) + e_bne(8)             // [32] ptr++; c!=',' -> .skipcont (48)
    c = c + e_subi(11, 11, 1)                                      // [44] rem--
    c = c + e_b(0 - 32)                                            // [48] .skipcont: -> .skip (16)
    c = c + e_movr(12, 10)                                         // [52] .scan_setup: elem start
    c = c + e_ldrb0(3, 10) + e_cbz(3, 20)                          // [56] .scan: c=[ptr]; c==0 -> .got_end (80)
    c = c + e_cmp(3, 9) + e_beq(12)                                // [64] c==',' -> .got_end (80)
    c = c + e_addi(10, 10, 1) + e_b(0 - 20)                        // [72] ptr++; -> .scan (56)
    c = c + e_subr(13, 10, 12) + e_addi(0, 13, 1)                  // [80] .got_end: len=ptr-start; x0=len+1
    c = c + e_bl(allocOff - (thisOff + 88))                        // [88] x0=buf
    c = c + e_movr(1, 0) + e_movz(5, 0)                            // [92] dst=buf; i=0
    c = c + e_cmp(5, 13) + e_bge(20)                               // [100] .cp: i>=len -> .cpdone (124)
    c = c + e_ldrbO(4, 12, 5) + e_strbR(4, 1, 5) + e_addi(5, 5, 1) + e_b(0 - 20)  // [108] dst[i]=start[i]
    c = c + e_strbR(31, 1, 13) + e_movr(0, 1) + e_movr(30, 26) + e_ret()  // [124] .cpdone: dst[len]=0; return
    c = c + e_movz(0, 1) + e_bl(allocOff - (thisOff + 144)) + e_strb(31, 0) + e_movr(30, 26) + e_ret()  // [140] .empty: ""
    emit c
}
func emitLinecount() {
    let c = e_movr(1, 0) + e_movz(0, 0) + e_ldrb0(2, 1) + e_cbz(2, 60)  // [0,4,8,12] x1=cur; cnt=0; empty -> .ret(72)
    c = c + e_movz(0, 1) + e_movz(3, 10)                          // [16,20] cnt=1; x3='\n'
    c = c + e_ldrb0(2, 1) + e_cbz(2, 24)                          // [24,28] .loop: c=[x1]; 0 -> .check(52)
    c = c + e_cmp(2, 3) + e_bne(8) + e_addi(0, 0, 1)              // [32,36,40] c=='\n' -> cnt++
    c = c + e_addi(1, 1, 1) + e_b(0 - 24)                         // [44,48] .skip: x1++; -> .loop(24)
    c = c + e_subi(4, 1, 1) + e_ldrb0(2, 4) + e_cmp(2, 3) + e_bne(8)  // [52,56,60,64] .check: last=='\n'?
    c = c + e_subi(0, 0, 1)                                       // [68] trailing \n -> cnt--
    c = c + e_ret()                                              // [72] .ret
    emit c
}
func emitGetline(allocOff, dataRva, thisOff) {
    let c = e_movr(26, 30) + e_movr(4, 0) + e_movr(3, 1) + e_movz(9, 10)  // [0,4,8,12] lr; idx=x4; s=x3; x9='\n'
    c = c + e_loadAbs(14, thisOff + 16, dataRva)  // [16,20] x14 = GB
    c = c + e_ldr8(7, 14, 20) + e_ldr8(8, 14, 21) + e_ldr8(15, 14, 22)  // [24,28,32] cache ptr/idx/off
    c = c + e_movr(11, 4) + e_movr(10, 3)                          // [36,40] MISS default: rem=idx; ptr=s
    c = c + e_cmp(7, 3) + e_bne(20)                                // [44,48] cache_ptr!=s -> .skip (68)
    c = c + e_cmp(8, 4) + e_bgt(12)                                // [52,56] cache_idx>idx -> .skip (68)
    c = c + e_subr(11, 4, 8) + e_movr(10, 15)                      // [60,64] HIT: rem=idx-cache_idx; ptr=cache_off
    c = c + e_cmpi0(11) + e_beq(32)                                // [68,72] .skip: rem==0 -> .scan_setup (104)
    c = c + e_ldrb0(6, 10) + e_cbz(6, 124)                         // [76,80] c=[ptr]; c==0 -> .empty (204)
    c = c + e_addi(10, 10, 1) + e_cmp(6, 9) + e_bne(8)             // [84,88,92] ptr++; c!='\n' -> .skipcont (100)
    c = c + e_subi(11, 11, 1)                                      // [96] rem--
    c = c + e_b(0 - 32)                                            // [100] .skipcont: -> .skip (68)
    c = c + e_str8(3, 14, 20) + e_str8(4, 14, 21) + e_str8(10, 14, 22)  // [104,108,112] .scan_setup: cache=(s,idx,linestart)
    c = c + e_movr(12, 10)                                         // [116] x12 = line start
    c = c + e_ldrb0(6, 10) + e_cbz(6, 20)                          // [120,124] .scan: c=[ptr]; c==0 -> .got_end (144)
    c = c + e_cmp(6, 9) + e_beq(12)                                // [128,132] c=='\n' -> .got_end (144)
    c = c + e_addi(10, 10, 1) + e_b(0 - 20)                        // [136,140] ptr++; -> .scan (120)
    c = c + e_subr(13, 10, 12) + e_addi(0, 13, 1)                  // [144,148] .got_end: len=ptr-start; x0=len+1
    c = c + e_bl(allocOff - (thisOff + 152))                       // [152] x0=buf
    c = c + e_movr(1, 0) + e_movz(5, 0)                            // [156,160] dst=buf; i=0
    c = c + e_cmp(5, 13) + e_bge(20)                               // [164,168] .cp: i>=len -> .cpdone (188)
    c = c + e_ldrbO(4, 12, 5) + e_strbR(4, 1, 5) + e_addi(5, 5, 1) + e_b(0 - 20)  // [172,176,180,184] dst[i]=start[i]
    c = c + e_strbR(31, 1, 13) + e_movr(0, 1) + e_movr(30, 26) + e_ret()  // [188,192,196,200] .cpdone: dst[len]=0; return
    c = c + e_movz(0, 1) + e_bl(allocOff - (thisOff + 208)) + e_strb(31, 0) + e_movr(30, 26) + e_ret()  // [204,208,212,216,220] .empty: ""
    emit c
}

func emitStrlen() {
    let c = e_movr(9, 0) + e_movz(0, 0)                       // [0,4] x9=ptr; len=0
    c = c + e_ldrb0(10, 9) + e_cbz(10, 16)                    // [8,12] .l: w10=[x9]; 0 -> .d(28)
    c = c + e_addi(9, 9, 1) + e_addi(0, 0, 1) + e_b(0 - 16)   // [16,20,24] x9++; len++; -> .l(8)
    c = c + e_ret()                                           // [28] .d
    emit c
}
func emitReplace(strlenOff, allocOff, thisOff) {
    let c = e_movr(21, 30)                                    // [0] save lr
    c = c + e_movr(23, 0) + e_movr(24, 1) + e_movr(25, 2)     // [4,8,12] s; find; rep
    c = c + e_movr(0, 24) + e_bl(strlenOff - (thisOff + 20)) + e_movr(26, 0)  // [16,20,24] lf = strlen(find)
    c = c + e_cbz(26, 188)                                    // [28] lf==0 -> .ret_s (216)
    c = c + e_movr(0, 25) + e_bl(strlenOff - (thisOff + 36)) + e_movr(27, 0)  // [32,36,40] lr = strlen(rep)
    c = c + e_movr(0, 23) + e_bl(strlenOff - (thisOff + 48)) + e_movr(11, 0)  // [44,48,52] ls = strlen(s)
    c = c + e_addi(0, 27, 1) + e_mul(0, 11, 0) + e_addi(0, 0, 1)              // [56,60,64] bufsize = ls*(lr+1)+1
    c = c + e_bl(allocOff - (thisOff + 68))                   // [68] x0 = buf
    c = c + e_movr(16, 0) + e_movr(28, 0)                     // [72,76] buf=x16; dst=x28 (src stays in x23=s)
    c = c + e_ldrb0(10, 23) + e_cbz(10, 116)                  // [80,84] .scan: *src; 0 -> .done (200)
    c = c + e_movr(9, 23) + e_movr(12, 24) + e_movr(13, 26)   // [88,92,96] p=src; q=find; n=lf
    c = c + e_cbz(13, 36)                                     // [100] .mc: n==0 -> .match (136)
    c = c + e_ldrb0(14, 9) + e_ldrb0(15, 12)                  // [104,108] *p, *q
    c = c + e_cmp(14, 15) + e_bne(64)                         // [112,116] differ -> .nomatch (180)
    c = c + e_addi(9, 9, 1) + e_addi(12, 12, 1) + e_subi(13, 13, 1) + e_b(0 - 32)  // [120,124,128,132] -> .mc (100)
    c = c + e_movr(12, 25) + e_movr(13, 27)                   // [136,140] .match: q=rep; n=lr
    c = c + e_cbz(13, 28)                                     // [144] .cprep: n==0 -> .cprepdone (172)
    c = c + e_ldrb0(14, 12) + e_strb(14, 28) + e_addi(12, 12, 1) + e_addi(28, 28, 1) + e_subi(13, 13, 1) + e_b(0 - 24)  // [148..168] dst[k]=rep[k] -> .cprep (144)
    c = c + e_addr(23, 23, 26) + e_b(0 - 96)                  // [172,176] .cprepdone: src += lf; -> .scan (80)
    c = c + e_ldrb0(14, 23) + e_strb(14, 28) + e_addi(23, 23, 1) + e_addi(28, 28, 1) + e_b(0 - 116)  // [180..196] .nomatch: *dst++=*src++; -> .scan (80)
    c = c + e_strb(31, 28) + e_movr(0, 16) + e_movr(30, 21) + e_ret()  // [200,204,208,212] .done: *dst=0; x0=buf; ret
    c = c + e_movr(0, 23) + e_movr(30, 21) + e_ret()          // [216,220,224] .ret_s: x0=s; ret
    emit c
}

func emitHasField() {
    let c = e_movr(11, 0) + e_movr(10, 1)                         // [0,4] name; cur=env
    c = c + e_cbz(10, 56)                                         // [8] .loop: cur==0 -> .no (64)
    c = c + e_ldr0(0, 10) + e_movz(2, 0)                          // [12,16] cur.name; i=0
    c = c + e_ldrbO(3, 0, 2) + e_ldrbO(4, 11, 2)                  // [20,24] .sc
    c = c + e_cmp(3, 4) + e_bne(16)                               // [28,32] differ -> .nomatch (48)
    c = c + e_cbz(3, 20) + e_addi(2, 2, 1)                        // [36,40] both 0 -> .yes (56); i++
    c = c + e_b(0 - 24)                                           // [44] -> .sc (20)
    c = c + e_ldr8(10, 10, 2) + e_b(0 - 44)                       // [48,52] .nomatch: cur=prev; -> .loop (8)
    c = c + e_movz(0, 1) + e_ret()                                // [56,60] .yes
    c = c + e_movz(0, 0) + e_ret()                                // [64,68] .no
    emit c
}
func emitStructFields(allocOff, plusOff, thisOff) {
    let c = e_movr(29, 30) + e_movr(26, 0)                        // [0,4] lr; cur=env
    c = c + e_movz(0, 2) + e_bl(allocOff - (thisOff + 12))        // [8,12] alloc(2) for ","
    c = c + e_movz(1, 44) + e_strb(1, 0)                          // [16,20] comma[0]=','
    c = c + e_strbO(31, 0, 1) + e_movr(28, 0)                     // [24,28] comma[1]=0; x28=comma
    c = c + e_movz(0, 1) + e_bl(allocOff - (thisOff + 36))        // [32,36] alloc(1) empty result
    c = c + e_strb(31, 0) + e_movr(27, 0)                         // [40,44] result[0]=0; result=""
    c = c + e_cbz(26, 44)                                         // [48] .loop: cur==0 -> .done (92)
    c = c + e_movr(0, 27) + e_ldr0(1, 26)                         // [52,56] a=result; b=cur.name
    c = c + e_bl(plusOff - (thisOff + 60)) + e_movr(27, 0)        // [60,64] result = result+name
    c = c + e_movr(0, 27) + e_movr(1, 28)                         // [68,72] a=result; b=","
    c = c + e_bl(plusOff - (thisOff + 76)) + e_movr(27, 0)        // [76,80] result = result+","
    c = c + e_ldr8(26, 26, 2) + e_b(0 - 40)                       // [84,88] cur=cur.prev; -> .loop (48)
    c = c + e_movr(0, 27) + e_movr(30, 29) + e_ret()             // [92,96,100] .done: return result
    emit c
}
// kr_exec (Windows): x0=cmd -> captured stdout string.
// Runs `cmd.exe /c <cmd>` with stdout+stderr on a pipe, reads until EOF.
// Frame 208: [0]sa(24) [24]hRead [32]hWrite [40]SI(104) [144]PI(24)
//             [176]nread [184]prefix(12) [200]cmd/cmdline
// Imports: CreatePipe@200, CreateProcessA@212, WaitForSingleObject@224,
// ReadFile@140, CloseHandle@152, alloc via sAlloc.
// kr_readline (Windows): x0=prompt (ignored) -> line without LF from stdin.
// Frame 16 for the ReadFile byte count. Uses GetStdHandle(-10) + ReadFile.
func emitReadline(allocOff, gshRva, rfRva, thisOff) {
    let c = e_stp(29, 30, 31, -2) + e_subi(31, 31, 16)
    c = c + e_movz(0, 4097) + e_bl(allocOff - (thisOff + 12))
    c = c + e_movr(25, 0) + e_movr(24, 0)
    c = c + e_movz(0, 65526) + e_movk16(0, 65535) + e_bl(gshRva - (thisOff + 32))
    c = c + e_movr(27, 0)
    // .loop@10
    c = c + e_movr(0, 27) + e_movr(1, 24) + e_movz(2, 1) + e_addi(3, 31, 0) + e_movz(4, 0)
    c = c + e_bl(rfRva - (thisOff + 60))
    c = c + e_cbz(0, 32) + e_ldr0(9, 31) + e_cbz(9, 24)
    c = c + e_ldrb0(10, 24) + e_subi(10, 10, 10) + e_cbz(10, 20) + e_subi(10, 10, 3) + e_cbz(10, 0 - 52) + e_addi(24, 24, 1) + e_b(0 - 60)
    // .done@25
    c = c + e_strb(31, 24) + e_movr(0, 25) + e_addi(31, 31, 16) + e_ldp(29, 30, 31, 2) + e_ret()
    emit c
}
func emitExec(allocOff, concatOff, thisOff, cpRva, cpaRva, wfsoRva, rfRva, chRva) {
    let c = e_stp(29, 30, 31, -2) + e_subi(31, 31, 208) + e_str8(0, 31, 25)
    c = c + e_movz(5, 24) + e_strw0(5, 31) + e_str8(31, 31, 1) + e_movz(5, 1) + e_addi(6, 31, 16) + e_strw0(5, 6)
    c = c + e_addi(0, 31, 24) + e_addi(1, 31, 32) + e_addi(2, 31, 0) + e_movz(3, 0) + e_bl(cpRva - (thisOff + 52))
    let k = 0
    while k < 13 { c = c + e_str8(31, 31, 5 + k)  k = k + 1 }
    c = c + e_movz(5, 104) + e_str8(5, 31, 5)
    c = c + e_movz(5, 256) + e_addi(6, 31, 100) + e_strw0(5, 6)
    c = c + e_ldr8(5, 31, 4) + e_str8(5, 31, 15) + e_str8(5, 31, 16) + e_str8(5, 31, 17)
    c = c + e_movz(5, 28003) + e_movk16(5, 11876) + e_movk32(5, 30821) + e_movk48(5, 8293)
    c = c + e_str8(5, 31, 23)
    c = c + e_movz(5, 25391) + e_addi(6, 31, 192) + e_strw0(5, 6)
    c = c + e_movz(5, 32) + e_strbO(5, 6, 2)
    c = c + e_ldr8(1, 31, 25) + e_addi(0, 31, 184) + e_bl(concatOff - (thisOff + 192))
    c = c + e_str8(0, 31, 25)
    c = c + e_movz(0, 0) + e_ldr8(1, 31, 25) + e_movz(2, 0) + e_movz(3, 0)
    c = c + e_movz(4, 1) + e_movz(5, 0) + e_movz(6, 0) + e_movz(7, 0)
    c = c + e_subi(31, 31, 16) + e_addi(9, 31, 56) + e_str8(9, 31, 0) + e_addi(9, 31, 160) + e_str8(9, 31, 1)
    c = c + e_bl(cpaRva - (thisOff + 252)) + e_addi(31, 31, 16)
    c = c + e_ldr8(0, 31, 4) + e_bl(chRva - (thisOff + 264))
    c = c + e_movz(0, 1) + e_movk16(0, 1) + e_bl(allocOff - (thisOff + 276))
    c = c + e_movr(23, 0) + e_movr(24, 0) + e_movz(25, 0) + e_movk16(25, 1)
    // .loop@73
    c = c + e_ldr8(0, 31, 3) + e_movr(1, 24) + e_movr(2, 25) + e_addi(3, 31, 176) + e_movz(4, 0)
    c = c + e_bl(rfRva - (thisOff + 316))
    c = c + e_cbz(0, 20) + e_ldrwI(9, 31, 176) + e_cbz(9, 12) + e_addr(24, 24, 9) + e_b(0 - 40)
    c = c + e_strb(31, 24) + e_ldr8(0, 31, 3) + e_bl(chRva - (thisOff + 348))
    c = c + e_ldr8(0, 31, 18) + e_movz(1, 65535) + e_movk16(1, 65535) + e_bl(wfsoRva - (thisOff + 364))
    c = c + e_ldr8(0, 31, 18) + e_bl(chRva - (thisOff + 372))
    c = c + e_ldr8(0, 31, 19) + e_bl(chRva - (thisOff + 380))
    c = c + e_movr(0, 23) + e_addi(31, 31, 208) + e_ldp(29, 30, 31, 2) + e_ret()
    emit c
}
func emitKpDisp(thisOff, siOff, prOff) {
    let c = e_movr(25, 30)
    c = c + e_tst1(0) + e_beq(8)
    c = c + e_bl(siOff - (thisOff + 12))
    c = c + e_bl(prOff - (thisOff + 16))
    c = c + e_movr(30, 25)
    c = c + e_ret()
    emit c
}

func e_ldrhO(wt, xn, xm) { let p = 26624 + xn * 32 + wt  emit wordHL(30816 + xm + p / 65536, p % 65536) }
func e_ldrhI(wt, xn, off) { let p = (off / 2) * 1024 + xn * 32 + wt  emit wordHL(31040 + p / 65536, p % 65536) }
// REV16/REV32 (32-bit form): byte-reverse within halves/word. 0x5AC00400 / 0x5AC00800.
func e_rev16(rd, rn) { let p = rn * 32 + rd  emit wordHL(23232, 1024 + p) }
func e_rev32(rd, rn) { let p = rn * 32 + rd  emit wordHL(23232, 2048 + p) }
func e_ldrwO(wt, xn, xm) { let p = 26624 + xn * 32 + wt  emit wordHL(47200 + xm + p / 65536, p % 65536) }
func e_strhR(wt, xn, xm) { let p = 26624 + xn * 32 + wt  emit wordHL(30752 + xm + p / 65536, p % 65536) }
func e_strw0(wt, xn) { let p = xn * 32 + wt  emit wordHL(47360, p) }
func e_lslImm(rd, rn, sh) { let immr = (64 - sh) % 64  let imms = 63 - sh  let p = immr * 65536 + imms * 1024 + rn * 32 + rd  emit wordHL(54080 + p / 65536, p % 65536) }
func e_lsrImm(rd, rn, sh) { let p = sh * 65536 + 63 * 1024 + rn * 32 + rd  emit wordHL(54080 + p / 65536, p % 65536) }
func e_yield() { emit wordHL(54531, 8255) }
func e_dmbIsh() { emit wordHL(54531, 15295) }
func e_dsbIsh() { emit wordHL(54531, 15263) }
func e_dmbIshld() { emit wordHL(54531, 14783) }
func e_dmbIshst() { emit wordHL(54531, 15039) }
// Windows argv init: parse PEB ProcessParameters.CommandLine (UTF-16) into
// a UTF-8 argv array; store count at GB+192, array ptr at GB+200 (elf slots).
// Insn indices in comments are instructions from helper start (disp = (t-i)*4).
func emitWinArgvInit(thisOff, allocRva, dataRva) {
    let c = e_stp(20, 21, 31, -2) + e_movr(26, 30) + e_ldr8(19, 18, 12) + e_ldr8(20, 19, 4) + e_ldr8(21, 20, 15) + e_ldrhI(11, 20, 112)   // i0-4 (+save x20/x21: x20 is the op-stack ptr, must survive)
    c = c + e_movz(23, 0) + e_movz(24, 0) + e_movz(25, 0) + e_movz(27, 0)                                          // i5-8
    c = c + e_cmp(23, 11) + e_bhs(84) + e_ldrhO(28, 21, 23) + e_addi(23, 23, 2)                                      // i9-12 .cnt@9 allocArr@31
    c = c + e_movz(30, 34) + e_cmp(28, 30) + e_beq(36) + e_movz(30, 32) + e_cmp(28, 30) + e_beq(36)                 // i13-18 .q@24 .sp@27
    c = c + e_cmpi0(27) + e_bne(0 - 44) + e_addi(24, 24, 1) + e_movz(27, 1) + e_b(0 - 56)                            // i19-23
    c = c + e_movz(30, 1) + e_eor(25, 25, 30) + e_b(0 - 68)                                                         // i24-26 .q
    c = c + e_cmpi0(25) + e_bne(0 - 76) + e_movz(27, 0) + e_b(0 - 84)                                                // i27-30 .sp
    c = c + e_movr(0, 24) + e_addi(0, 0, 1) + e_lslImm(0, 0, 3) + e_bl(allocRva - (thisOff + 140)) + e_movr(15, 0)  // i31-35 .allocArr (+1 for save insn)
    c = c + e_movz(23, 0) + e_movz(25, 0) + e_movz(27, 0) + e_movz(12, 0) + e_movz(29, 0) + e_cmpi0(24) + e_beq(520) // i36-42 .p2@43 .store@173
    c = c + e_cmp(23, 11) + e_bhs(500) + e_ldrhO(7, 21, 23) + e_movz(30, 34) + e_cmp(7, 30) + e_beq(36)             // i43-48 .q2@57
    c = c + e_movz(30, 32) + e_cmp(7, 30) + e_beq(52) + e_cmpi0(27) + e_bne(68) + e_movr(29, 23) + e_movz(27, 1) + e_b(56) // i49-56 .sp2@64 .adv@70
    c = c + e_movz(30, 1) + e_eor(25, 25, 30) + e_cmpi0(27) + e_bne(40) + e_movr(29, 23) + e_movz(27, 1) + e_b(28)  // i57-63 .q2
    c = c + e_cmpi0(25) + e_bne(20) + e_cmpi0(27) + e_beq(12) + e_movr(14, 23) + e_b(12)                             // i64-69 .sp2 -> .adv@70/.conv@72
    c = c + e_addi(23, 23, 2) + e_b(0 - 112)                                                                          // i70-71 .adv
    c = c + e_subr(0, 14, 29) + e_addr(0, 0, 0) + e_addi(0, 0, 1) + e_bl(allocRva - (thisOff + 304)) + e_movr(13, 0) // i72-76 .conv
    c = c + e_movr(16, 29) + e_movz(17, 0)                                                                             // i77-78
    c = c + e_cmp(16, 14) + e_bhs(328) + e_ldrhO(7, 21, 16) + e_addi(16, 16, 2) + e_movz(30, 34) + e_cmp(7, 30) + e_beq(0 - 24) // i79-85 .cploop@79 .cpdone@162
    c = c + e_movr(28, 7) + e_movz(29, 55296) + e_subr(29, 28, 29) + e_movz(30, 1024) + e_cmp(29, 30) + e_bhs(40)    // i86-91 .bmp@101
    c = c + e_addi(16, 16, 2) + e_ldrhO(7, 21, 16) + e_movz(30, 56320) + e_subr(7, 7, 30) + e_lslImm(29, 29, 10) + e_addr(28, 29, 7) + e_movzHi(30, 1) + e_addr(28, 28, 30) + e_b(4) // i92-100
    c = c + e_movz(30, 128) + e_cmp(28, 30) + e_bhs(16) + e_strbR(28, 13, 17) + e_addi(17, 17, 1) + e_b(220)          // i101-106 .enc .e2@107 .adv@161
    c = c + e_movz(30, 2048) + e_cmp(28, 30) + e_bhs(44) + e_lsrImm(30, 28, 6) + e_addi(30, 30, 192) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_movz(30, 63) + e_and(30, 28, 30) + e_addi(30, 30, 128) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_b(168) // i107-119 .e3@120
    c = c + e_movzHi(30, 1) + e_cmp(28, 30) + e_bhs(68) + e_lsrImm(30, 28, 12) + e_addi(30, 30, 224) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_lsrImm(30, 28, 6) + e_movz(29, 63) + e_and(30, 28, 29) + e_addi(30, 30, 128) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_movz(29, 63) + e_and(30, 28, 29) + e_addi(30, 30, 128) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_b(92) // i120-138 .e4@139
    c = c + e_lsrImm(30, 28, 18) + e_addi(30, 30, 240) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_lsrImm(30, 28, 12) + e_movz(29, 63) + e_and(30, 28, 29) + e_addi(30, 30, 128) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_lsrImm(30, 28, 6) + e_movz(29, 63) + e_and(30, 28, 29) + e_addi(30, 30, 128) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_movz(29, 63) + e_and(30, 28, 29) + e_addi(30, 30, 128) + e_strbR(30, 13, 17) + e_addi(17, 17, 1) + e_b(4) // i139-160
    c = c + e_b(0 - 328)                                                                                              // i161 .cpAdv -> .cploop@79
    c = c + e_strbR(31, 13, 17) + e_lslImm(30, 12, 3) + e_addr(30, 15, 30) + e_str0(13, 30) + e_addi(12, 12, 1) + e_movz(27, 0) + e_b(0 - 500) // i162-168 .cpdone
    // .flush: command line ended mid-token -> convert the final argument.
    c = c + e_cbz(27, 12) + e_movr(14, 11) + e_b(0 - 396)             // i169-171 .flush
    c = c + e_loadAbs(9, thisOff + 692, dataRva) + e_str8(24, 9, 24) + e_str8(15, 9, 25) + e_ldp(20, 21, 31, 2) + e_movr(30, 26) + e_ret() // i172-177 .store (+restore x20/x21)
    emit c
}
// kr_readfile (Windows): x0=path -> fresh NUL-terminated contents ("" on failure).
func emitReadFileWin(thisOff, allocRva, cfRva, gfsRva, rfRva, chRva) {
    let c = e_movr(26, 30) + e_movr(27, 0) + e_subi(31, 31, 32)                                                     // [0,4,8] lr; path; slots
    c = c + e_movr(0, 27) + e_movzHi(1, 32768) + e_movz(2, 3) + e_movz(3, 0) + e_movz(4, 3) + e_movz(5, 128) + e_movz(6, 0) // [12..32] CreateFileA args
    c = c + e_bl(cfRva - (thisOff + 40)) + e_addi(9, 0, 1) + e_cbz(9, 96)                                            // [40,44,48] handle; INVALID -> .err (144)
    c = c + e_movr(28, 0) + e_movr(0, 28) + e_addi(1, 31, 0) + e_bl(gfsRva - (thisOff + 64))                          // [48,52,56,60] GetFileSizeEx(h,&size@[sp])
    c = c + e_ldr0(0, 31) + e_addi(0, 0, 1) + e_bl(allocRva - (thisOff + 76)) + e_str8(0, 31, 1)                      // [64,68,72,76] buf=alloc(size+1); [sp+8]=buf
    c = c + e_movr(0, 28) + e_ldr8(1, 31, 1) + e_ldr8(2, 31, 0) + e_addi(3, 31, 16) + e_movz(4, 0) + e_bl(rfRva - (thisOff + 104)) // [84..104] ReadFile
    c = c + e_ldr8(1, 31, 1) + e_ldr8(2, 31, 0) + e_strbR(31, 1, 2) + e_movr(0, 28) + e_bl(chRva - (thisOff + 124))    // [108..124] buf[size]=0; CloseHandle
    c = c + e_ldr8(0, 31, 1) + e_addi(31, 31, 32) + e_movr(30, 26) + e_ret()                                          // [128..140] return buf
    c = c + e_movz(0, 1) + e_bl(allocRva - (thisOff + 148)) + e_strb(31, 0) + e_addi(31, 31, 32) + e_movr(30, 26) + e_ret() // [144..164] .err: ""
    emit c
}
// kr_writefile (Windows): x0=content, x1=path -> 0. CreateFileA(CREATE_ALWAYS)+WriteFile+Close.
func emitWriteFileWin(thisOff, cfRva, wfRva, chRva) {
    let c = e_movr(26, 30) + e_movr(27, 0) + e_movr(28, 1) + e_movz(29, 0)                                           // [0..12] lr; content; path; len
    c = c + e_ldrbO(3, 27, 29) + e_cbz(3, 12) + e_addi(29, 29, 1) + e_b(0 - 12)                                      // [16..28] strlen
    c = c + e_movr(0, 28) + e_movzHi(1, 16384) + e_movz(2, 0) + e_movz(3, 0) + e_movz(4, 2) + e_movz(5, 128) + e_movz(6, 0) // [32..52] CreateFileA args
    c = c + e_bl(cfRva - (thisOff + 60)) + e_addi(9, 0, 1) + e_cbz(9, 48)                                            // [60,64,68] handle; INVALID -> .done (116)
    c = c + e_movr(24, 0) + e_movr(0, 24) + e_movr(1, 27) + e_movr(2, 29) + e_subi(31, 31, 16) + e_movr(3, 31) + e_movz(4, 0) + e_bl(wfRva - (thisOff + 100)) + e_addi(31, 31, 16) // [68..100] WriteFile
    c = c + e_movr(0, 24) + e_bl(chRva - (thisOff + 112))                                                            // [104,108] CloseHandle
    c = c + e_movz(0, 0) + e_movr(30, 26) + e_ret()                                                                  // [112..120] .done: return 0
    emit c
}


func emitArgCountWin(dataRva, thisOff) {
    let c = e_loadAbs(9, thisOff, dataRva)  // x9 = GB
    c = c + e_ldr8(0, 9, 24)                      // x0 = argc (GB+192)
    c = c + e_subi(0, 0, 1)                        // argc - 1 (skip argv[0])
    c = c + e_ret()
    emit c
}
func emitArgWin(dataRva, allocRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_movr(26, 30))                 // save lr (sAlloc clobbers x30)
    c = sbAppend(c, e_loadAbs(9, thisOff + 4, dataRva)) // x9 = GB
    c = sbAppend(c, e_ldr8(1, 9, 25))               // x1 = argv ptr (GB+200)
    c = sbAppend(c, e_ldr8(2, 9, 24))               // x2 = argc (GB+192)
    c = sbAppend(c, e_addi(0, 0, 1))                // idx + 1
    c = sbAppend(c, e_cmp(0, 2))                    // idx+1 >= argc -> ""
    c = sbAppend(c, e_bhs(20))                      // -> .empty at 48
    c = sbAppend(c, e_lslImm(0, 0, 3))              // x0 = (idx+1) * 8
    c = sbAppend(c, e_addr(1, 1, 0))                // x1 = &argv[idx+1]
    c = sbAppend(c, e_ldr0(0, 1))                   // x0 = argv[idx+1]
    c = sbAppend(c, e_ret())                        // 44
    c = sbAppend(c, e_movz(0, 1))                   // 48: .empty alloc(1)
    let p = len(sbToString(c)) / 3
    c = sbAppend(c, e_bl(allocRva - (thisOff + p))) // 52
    c = sbAppend(c, e_strbO(31, 0, 0))              // 56
    c = sbAppend(c, e_movr(30, 26))                 // 60
    c = sbAppend(c, e_ret())                        // 64
    emit sbToString(c)
}

// kr_writebytes (Windows): x1=path, x0=content("xHH" hex text) -> 1 ok / 0 fail.
func emitWriteBytesWin(thisOff, allocRva, strlenRva, cfRva, wfRva, chRva) {
    let c = e_movr(26, 30) + e_movr(27, 0) + e_movr(28, 1) + e_movr(0, 27) + e_bl(strlenRva - (thisOff + 16)) + e_addi(0, 0, 1) + e_bl(allocRva - (thisOff + 24)) + e_movr(24, 0) + e_movr(25, 0) + e_movr(23, 27) // i0-9
    c = c + e_ldrb0(2, 23) + e_cbz(2, 116) + e_movz(3, 120) + e_cmp(2, 3) + e_bne(96) + e_addi(5, 23, 1) + e_ldrb0(2, 5) + e_movz(3, 65) + e_cmp(2, 3) + e_bhs(12) + e_subi(2, 2, 48) + e_b(8) + e_subi(2, 2, 55) + e_movz(5, 4) + e_lslv(2, 2, 5) + e_addi(6, 23, 2) + e_ldrb0(3, 6) + e_movz(4, 65) + e_cmp(3, 4) + e_bhs(12) + e_subi(3, 3, 48) + e_b(8) + e_subi(3, 3, 55) + e_orr(2, 2, 3) + e_strb(2, 25) + e_addi(25, 25, 1) + e_addi(23, 23, 3) + e_b(0 - 108) + e_addi(23, 23, 1) + e_b(0 - 116) // i10-39 .loop@10 .write@40
    c = c + e_movr(0, 28) + e_movzHi(1, 16384) + e_movz(2, 0) + e_movz(3, 0) + e_movz(4, 2) + e_movz(5, 128) + e_movz(6, 0) + e_bl(cfRva - (thisOff + 188)) + e_addi(9, 0, 1) + e_cbz(9, 60) + e_movr(29, 0) + e_subr(2, 25, 24) + e_movr(0, 29) + e_movr(1, 24) + e_subi(31, 31, 16) + e_movr(3, 31) + e_movz(4, 0) + e_bl(wfRva - (thisOff + 228)) + e_addi(31, 31, 16) + e_movr(0, 29) + e_bl(chRva - (thisOff + 240)) + e_movz(0, 1) + e_movr(30, 26) + e_ret() + e_movz(0, 0) + e_movr(30, 26) + e_ret() // i40-66 .err@64
    emit c
}


func emitCallArgs(argc, targetRva, off) {
    let kc = sbNew()
    let bp = argc - 1
    while bp >= 0 {
        kc = sbAppend(kc, e_ldr0(bp, 20) + e_addi(20, 20, 16))
        bp = bp - 1
    }
    kc = sbAppend(kc, e_bl(targetRva - (off + len(sbToString(kc)) / 3)) + c_push())
    emit sbToString(kc)
}
func e_ldaxr(rt, rn) { emit wordHL(51295, 64512 + rn * 32 + rt) }
func e_stlxr(rs, rt, rn) { emit wordHL(51200 + rs, 64512 + rn * 32 + rt) }

// ── Added 2.5.0 parity helpers ──────────────────────────────────────
func emitPadLeft(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 0) + e_movr(11, 1) + e_ldrb0(12, 2)
    c = c + e_movz(13, 0)
    c = c + e_ldrbO(3, 10, 13) + e_cbz(3, 12) + e_addi(13, 13, 1) + e_b(0 - 12)
    c = c + e_cmp(11, 13) + e_ble(84)
    c = c + e_addi(0, 11, 1) + e_bl(allocOff - (thisOff + 48))
    c = c + e_movr(14, 0) + e_movr(1, 0) + e_subr(2, 11, 13)
    c = c + e_cbz(2, 20) + e_strb(12, 1) + e_addi(1, 1, 1) + e_subi(2, 2, 1) + e_b(0 - 16)
    c = c + e_movz(3, 0)
    c = c + e_ldrbO(4, 10, 3) + e_strb(4, 1) + e_addi(1, 1, 1) + e_cbz(4, 12) + e_addi(3, 3, 1) + e_b(0 - 20)
    c = c + e_movr(0, 14) + e_movr(30, 26) + e_ret()
    c = c + e_movr(0, 10) + e_movr(30, 26) + e_ret()
    emit c
}
func emitPadRight(allocOff, thisOff) {
    let c = e_movr(26, 30) + e_movr(10, 0) + e_movr(11, 1) + e_ldrb0(12, 2)
    c = c + e_movz(13, 0)
    c = c + e_ldrbO(3, 10, 13) + e_cbz(3, 12) + e_addi(13, 13, 1) + e_b(0 - 12)
    c = c + e_cmp(11, 13) + e_ble(88)
    c = c + e_addi(0, 11, 1) + e_bl(allocOff - (thisOff + 48))
    c = c + e_movr(14, 0) + e_movr(1, 0)
    c = c + e_movz(3, 0)
    c = c + e_ldrbO(4, 10, 3) + e_cbz(4, 20) + e_strb(4, 1) + e_addi(1, 1, 1) + e_addi(3, 3, 1) + e_b(0 - 20)
    c = c + e_subr(2, 11, 13)
    c = c + e_cbz(2, 20) + e_strb(12, 1) + e_addi(1, 1, 1) + e_subi(2, 2, 1) + e_b(0 - 16)
    c = c + e_strb(31, 1)
    c = c + e_movr(0, 14) + e_movr(30, 26) + e_ret()
    c = c + e_movr(0, 10) + e_movr(30, 26) + e_ret()
    emit c
}
func emitHex(allocOff, thisOff) { emit "xF8x03x1ExAAxEAx03x00xAAx00x03x80xD2xFDxE4xFFx97x01x5Cx00x91xE0x03x0AxAAx04x02x80xD2x3Fx00x00x39x06x00x80xD2x1Fx00x00xF1x6Ax00x00x54xE0x03x00xCBx26x00x80xD2xA0x01x00xB4x03x08xC4x9Ax65x80x04x9BxA5xC0x00x91xA7xE8x00xD1xFFx00x00xF1x4Bx00x00x54xA5x9Cx00x91x21x04x00xD1x25x00x00x39xE0x03x03xAAxC0xFExFFxB5x04x00x00x14x21x04x00xD1x02x06x80xD2x22x00x00x39x86x00x00xB4x21x04x00xD1xA2x05x80xD2x22x00x00x39x3Fx00x40xF2x40x01x00x54xE5x03x01xAAx26x04x00xD1xA2x00x40x39xC2x00x00x39x82x00x00xB4xA5x04x00x91xC6x04x00x91xFBxFFxFFx17x21x04x00xD1xE0x03x01xAAxFEx03x18xAAxC0x03x5FxD6" }
func emitRandom() {
    let c = e_movr(10, 0)
    c = c + wordHL(54587, 57408)
    c = c + e_cmpi0(10) + e_ble(16)
    c = c + e_udiv(1, 0, 10) + e_msub(0, 1, 10, 0) + e_ret()
    c = c + e_movz(0, 0) + e_ret()
    emit c
}
func emitTimestamp(strIntOff, gsftRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2) + e_subi(31, 31, 16) + e_addi(0, 31, 0))
    c = sbAppend(c, e_bl(gsftRva - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_ldr0(0, 31))
    c = sbAppend(c, e_movz(1, 32768) + e_movk16(1, 54590) + e_movk32(1, 45534) + e_movk48(1, 413))
    c = sbAppend(c, e_subr(0, 0, 1))
    c = sbAppend(c, e_movz(1, 38528) + e_movk16(1, 152))
    c = sbAppend(c, e_udiv(0, 0, 1))
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_bl(strIntOff - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_addi(31, 31, 16) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitSleepUs(sleepRva, thisOff) {
    let c = e_stp(29, 30, 31, -2) + e_movz(1, 1000) + e_udiv(0, 0, 1)
    c = c + e_bl(sleepRva - (thisOff + 12))
    c = c + e_ldp(29, 30, 31, 2) + e_ret()
    emit c
}
func emitShellRun(concatOff, strIntOff, cmdPrefixRva, gshRva, cpRva, wfsoRva, gecRva, chRva, thisOff) {
    let h = sbNew()
    h = sbAppend(h, e_stp(29, 30, 31, -2) + e_subi(31, 31, 176))
    h = sbAppend(h, e_str8(0, 31, 17) + e_movr(1, 0))
    let hpos = thisOff + len(sbToString(h)) / 3
    h = sbAppend(h, e_loadAbs(0, hpos, cmdPrefixRva))
    h = sbAppend(h, e_bl(concatOff - (thisOff + len(sbToString(h)) / 3)))
    h = sbAppend(h, e_str8(0, 31, 18))
    let k = 0
    while k < 13 { h = sbAppend(h, e_str8(31, 31, k))  k = k + 1 }
    h = sbAppend(h, e_movz(5, 104) + e_strw0(5, 31))
    h = sbAppend(h, e_movz(5, 256) + e_addi(6, 31, 60) + e_strw0(5, 6))
    h = sbAppend(h, e_movz(0, 65526) + e_movk16(0, 65535))
    h = sbAppend(h, e_bl(gshRva - (thisOff + len(sbToString(h)) / 3)) + e_str8(0, 31, 10))
    h = sbAppend(h, e_movz(0, 65525) + e_movk16(0, 65535))
    h = sbAppend(h, e_bl(gshRva - (thisOff + len(sbToString(h)) / 3)) + e_str8(0, 31, 11))
    h = sbAppend(h, e_movz(0, 65524) + e_movk16(0, 65535))
    h = sbAppend(h, e_bl(gshRva - (thisOff + len(sbToString(h)) / 3)) + e_str8(0, 31, 12))
    h = sbAppend(h, e_movz(0, 0))
    h = sbAppend(h, e_ldr8(1, 31, 18))
    h = sbAppend(h, e_movz(2, 0) + e_movz(3, 0) + e_movz(4, 1) + e_movz(5, 0) + e_movz(6, 0) + e_movz(7, 0))
    h = sbAppend(h, e_subi(31, 31, 16) + e_addi(9, 31, 16) + e_str8(9, 31, 0) + e_addi(9, 31, 120) + e_str8(9, 31, 1))
    h = sbAppend(h, e_bl(cpRva - (thisOff + len(sbToString(h)) / 3)))
    h = sbAppend(h, e_addi(31, 31, 16))
    let H = len(sbToString(h)) / 3
    let sbBase = thisOff + H + 4
    let s = sbNew()
    s = sbAppend(s, e_ldr8(0, 31, 13) + e_movn(1, 0))
    s = sbAppend(s, e_bl(wfsoRva - (sbBase + len(sbToString(s)) / 3)))
    s = sbAppend(s, e_ldr8(0, 31, 13) + e_addi(1, 31, 128))
    s = sbAppend(s, e_bl(gecRva - (sbBase + len(sbToString(s)) / 3)))
    s = sbAppend(s, e_ldr8(0, 31, 13))
    s = sbAppend(s, e_bl(chRva - (sbBase + len(sbToString(s)) / 3)))
    s = sbAppend(s, e_ldr8(0, 31, 14))
    s = sbAppend(s, e_bl(chRva - (sbBase + len(sbToString(s)) / 3)))
    s = sbAppend(s, e_addi(9, 31, 128) + e_ldrw0(0, 9))
    s = sbAppend(s, e_lsl1(0, 0) + e_orrImm1(0, 0))
    s = sbAppend(s, e_bl(strIntOff - (sbBase + len(sbToString(s)) / 3)))
    let sLen = len(sbToString(s)) / 3
    let fbBase = sbBase + sLen + 4
    let fb = sbNew()
    fb = sbAppend(fb, e_movn(0, 0))
    fb = sbAppend(fb, e_bl(strIntOff - (fbBase + len(sbToString(fb)) / 3)))
    let fLen = len(sbToString(fb)) / 3
    h = sbAppend(h, e_cbz(0, 8 + sLen))
    h = sbAppend(h, sbToString(s))
    h = sbAppend(h, e_b(4 + fLen))
    h = sbAppend(h, sbToString(fb))
    h = sbAppend(h, e_addi(31, 31, 176) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(h)
}
func emitStructGet() {
    let c = e_ldrb0(3, 2)
    c = c + e_subi(4, 3, 99) + e_cbz(4, 112)
    c = c + e_subi(4, 3, 100) + e_cbz(4, 96)
    c = c + e_subi(4, 3, 118) + e_cbz(4, 88)
    c = c + e_subi(4, 3, 115) + e_cbnz(4, 108)
    c = c + e_addi(4, 2, 8) + e_ldrb0(3, 4)
    c = c + e_subi(4, 3, 76) + e_cbz(4, 32)
    c = c + e_subi(4, 3, 84) + e_cbz(4, 32)
    c = c + e_subi(4, 3, 82) + e_cbz(4, 32)
    c = c + e_subi(4, 3, 66) + e_cbz(4, 32)
    c = c + e_b(64)
    c = c + e_ldrhI(0, 0, 10) + e_b(44)
    c = c + e_ldrhI(0, 0, 12) + e_b(36)
    c = c + e_ldrhI(0, 0, 14) + e_b(28)
    c = c + e_ldrhI(0, 0, 16) + e_b(20)
    c = c + e_ldrw0(0, 0) + e_b(12)
    c = c + e_addi(0, 0, 44) + e_ret()
    c = c + e_lsl1(0, 0) + e_orrImm1(0, 0) + e_ret()
    c = c + e_movz(0, 1) + e_ret()
    emit c
}
func emitAtomicInc() {
    let c = e_movr(1, 0)
    c = c + e_ldaxr(0, 1)
    c = c + e_addi(0, 0, 1)
    c = c + e_stlxr(2, 0, 1)
    c = c + e_cbnz(2, 0 - 12)
    c = c + e_lsl1(0, 0) + e_orrImm1(0, 0)
    c = c + e_ret()
    emit c
}
func emitThreadSpawn(allocOff, createRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2))
    c = sbAppend(c, e_movr(4, 0) + e_movr(5, 1))
    c = sbAppend(c, e_movz(0, 16))
    c = sbAppend(c, e_bl(allocOff - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_movr(3, 0) + e_str0(5, 3) + e_str8(4, 3, 1))
    c = sbAppend(c, e_movz(0, 1024))
    c = sbAppend(c, e_bl(allocOff - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_addi(4, 0, 1024) + e_str8(4, 3, 2))
    c = sbAppend(c, e_movz(0, 0) + e_movz(1, 0))
    let epos = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(2, epos, thisOff + 160))
    c = sbAppend(c, e_movr(3, 3) + e_movz(4, 0) + e_movz(5, 0))
    c = sbAppend(c, e_bl(createRva - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_ldp(29, 30, 31, 2) + e_ret())
    while len(sbToString(c)) / 3 < 160 { c = sbAppend(c, e_nop()) }
    c = sbAppend(c, e_stp(29, 30, 31, -2))
    c = sbAppend(c, e_ldr0(1, 0) + e_ldr8(8, 0, 1) + e_ldr8(20, 0, 2))
    c = sbAppend(c, e_subi(20, 20, 16) + e_str0(8, 20) + e_blr(1))
    c = sbAppend(c, e_movz(0, 0) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitThreadJoin(wfsoRva, chRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2) + e_subi(31, 31, 16))
    c = sbAppend(c, e_str0(0, 31) + e_movn(1, 0))
    c = sbAppend(c, e_bl(wfsoRva - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_ldr0(0, 31))
    c = sbAppend(c, e_bl(chRva - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_addi(31, 31, 16) + e_movz(0, 1) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}


// ── Winsock / memfd fd helpers (lazy ws2_32 via LoadLibraryA+GetProcAddress) ──
func wsPrologue(argc, numCsv, frameSize, thisOff, wsInitRva, atoiRva) {
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2) + e_subi(31, 31, frameSize))
    let i = 0
    while i < argc {
        c = sbAppend(c, e_str8(i, 31, i))
        i = i + 1
    }
    c = sbAppend(c, e_bl(wsInitRva - (thisOff + len(sbToString(c)) / 3)))
    i = 0
    while i < argc {
        if indexOf("," + numCsv + ",", "," + (i + "") + ",") >= 0 {
            c = sbAppend(c, e_ldr8(0, 31, i))
            c = sbAppend(c, e_bl(atoiRva - (thisOff + len(sbToString(c)) / 3)))
            c = sbAppend(c, e_str8(0, 31, i))
        }
        i = i + 1
    }
    i = 0
    while i < argc {
        c = sbAppend(c, e_ldr8(i, 31, i))
        i = i + 1
    }
    emit sbToString(c)
}
func emitWsInit(wsDllRva, wsNamesCsv, wspRva, wsDataRva, flagRva, exitRva, loadLibRva, getProcRva, thisOff) {
    let body = sbNew()
    let base = thisOff + 32
    body = sbAppend(body, e_loadAbs(0, base + len(sbToString(body)) / 3, wsDllRva))
    body = sbAppend(body, e_bl(loadLibRva - (base + len(sbToString(body)) / 3)))
    let p1 = len(sbToString(body)) / 3
    body = sbAppend(body, e_cbz(0, 0 - 8 - p1))
    body = sbAppend(body, e_movr(25, 0))
    body = sbAppend(body, e_loadAbs(26, base + len(sbToString(body)) / 3, wspRva))
    let i = 0
    while i < 12 {
        let r = toInt(getLine(wsNamesCsv, i))
        body = sbAppend(body, e_loadAbs(1, base + len(sbToString(body)) / 3, r))
        body = sbAppend(body, e_movr(0, 25))
        body = sbAppend(body, e_bl(getProcRva - (base + len(sbToString(body)) / 3)))
        let p2 = len(sbToString(body)) / 3
        body = sbAppend(body, e_cbz(0, 0 - 8 - p2))
        body = sbAppend(body, e_str8(0, 26, i))
        i = i + 1
    }
    body = sbAppend(body, e_movz(0, 514))
    body = sbAppend(body, e_loadAbs(1, base + len(sbToString(body)) / 3, wsDataRva))
    body = sbAppend(body, e_ldr8(16, 26, 0) + e_blr(16))
    let p3 = len(sbToString(body)) / 3
    body = sbAppend(body, e_cbnz(0, 0 - 8 - p3))
    body = sbAppend(body, e_movz(0, 1))
    body = sbAppend(body, e_loadAbs(9, base + len(sbToString(body)) / 3, flagRva))
    body = sbAppend(body, e_strb(0, 9))
    let bodyLen = len(sbToString(body)) / 3
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2))
    c = sbAppend(c, e_loadAbs(9, thisOff + 4, flagRva))
    c = sbAppend(c, e_ldrb0(10, 9))
    c = sbAppend(c, e_cbnz(10, 16 + bodyLen))
    c = sbAppend(c, e_b(12) + e_movz(0, 3) + e_bl(exitRva - (thisOff + 28)))
    c = sbAppend(c, sbToString(body))
    c = sbAppend(c, e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitWsNumCall(argc, numCsv, wsIdx, thisOff, wspRva, wsInitRva, atoiRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(argc, numCsv, 64, thisOff, wsInitRva, atoiRva))
    if wsIdx == 1 { c = sbAppend(c, e_movz(0, 2) + e_movz(1, 1) + e_movz(2, 6)) }
    if wsIdx == 8 { c = sbAppend(c, e_movz(1, 0) + e_movz(2, 0)) }
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + wsIdx * 8) + e_ldr0(16, 16) + e_blr(16))
    // SOCKET handles (socket/accept) stay 64-bit; int-returning APIs
    // (listen/closesocket) return -1 zero-extended in w0 -> sign-extend.
    if wsIdx != 1 && wsIdx != 8 { c = sbAppend(c, e_sxtw(0, 0)) }
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 64) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitWsIoCall(argc, numCsv, wsIdx, zeroFdSlot, thisOff, wspRva, wsInitRva, atoiRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(argc, numCsv, 64, thisOff, wsInitRva, atoiRva))
    c = sbAppend(c, e_ldr8(0, 31, 0) + e_ldr8(1, 31, 1) + e_ldr8(2, 31, 2) + e_movz(3, 0))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + wsIdx * 8) + e_ldr0(16, 16) + e_blr(16))
    if zeroFdSlot >= 0 {
        c = sbAppend(c, e_ldr8(11, 31, zeroFdSlot) + e_cbz(11, 8) + e_str0(31, 11))
    }
    c = sbAppend(c, e_sxtw(0, 0))
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 64) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitSockBind(thisOff, wspRva, wsInitRva, atoiRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(3, "0,1,2", 48, thisOff, wsInitRva, atoiRva))
    c = sbAppend(c, e_str8(31, 31, 3) + e_str8(31, 31, 4))
    c = sbAppend(c, e_movz(9, 2) + e_addi(10, 31, 24) + e_strbO(9, 10, 0))
    c = sbAppend(c, e_ldr8(11, 31, 1) + e_ldr8(12, 31, 2) + e_strbO(11, 10, 2) + e_strbO(12, 10, 3))
    c = sbAppend(c, e_ldr8(0, 31, 0) + e_addi(1, 31, 24) + e_movz(2, 16))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 6 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_sxtw(0, 0))
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 48) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitSockRecvStr(thisOff, wspRva, wsInitRva, atoiRva, allocRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(1, "0", 32, thisOff, wsInitRva, atoiRva))
    c = sbAppend(c, e_movz(0, 1) + e_movk16(0, 1))
    c = sbAppend(c, e_bl(allocRva - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_str8(0, 31, 1))
    c = sbAppend(c, e_ldr8(0, 31, 0) + e_ldr8(1, 31, 1) + e_movz(2, 0) + e_movk16(2, 1) + e_movz(3, 0))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 4 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_sxtw(0, 0))
    c = sbAppend(c, e_cmpi0(0) + e_bge(8) + e_movz(0, 0))
    c = sbAppend(c, e_movr(12, 0) + e_ldr8(11, 31, 1) + e_strbR(31, 11, 12) + e_movr(0, 11))
    c = sbAppend(c, e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitSockConnect(thisOff, wspRva, wsInitRva, atoiRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(7, "0,1,2,3,4,5,6", 96, thisOff, wsInitRva, atoiRva))
    c = sbAppend(c, e_str8(31, 31, 8) + e_str8(31, 31, 9))
    c = sbAppend(c, e_movz(9, 2) + e_addi(10, 31, 64) + e_strbO(9, 10, 0))
    c = sbAppend(c, e_ldr8(11, 31, 5) + e_ldr8(12, 31, 6) + e_strbO(11, 10, 2) + e_strbO(12, 10, 3))
    c = sbAppend(c, e_ldr8(11, 31, 1) + e_strbO(11, 10, 4))
    c = sbAppend(c, e_ldr8(11, 31, 2) + e_strbO(11, 10, 5))
    c = sbAppend(c, e_ldr8(11, 31, 3) + e_strbO(11, 10, 6))
    c = sbAppend(c, e_ldr8(11, 31, 4) + e_strbO(11, 10, 7))
    c = sbAppend(c, e_ldr8(0, 31, 0) + e_addi(1, 31, 64) + e_movz(2, 16))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 2 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_sxtw(0, 0))
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 96) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitUnixConnect(thisOff, wspRva, wsInitRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(1, "", 144, thisOff, wsInitRva, 0))
    c = sbAppend(c, e_ldr8(11, 31, 0))
    c = sbAppend(c, e_movz(9, 1) + e_addi(10, 31, 16) + e_strbO(9, 10, 0) + e_addi(12, 31, 18))
    c = sbAppend(c, e_movz(13, 0))
    let loopBase = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_ldrbO(14, 11, 13) + e_strbR(14, 12, 13) + e_cbz(14, 20))
    c = sbAppend(c, e_addi(13, 13, 1) + e_movz(9, 108) + e_cmp(13, 9))
    c = sbAppend(c, e_blt(loopBase - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_movz(0, 1) + e_movz(1, 1) + e_movz(2, 0))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 1 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_str8(0, 31, 1))
    c = sbAppend(c, e_ldr8(0, 31, 1) + e_addi(1, 31, 16) + e_movz(2, 110))
    cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 2 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_cmpi0(0) + e_beq(20) + e_movn(0, 2) + e_addi(31, 31, 144) + e_ldp(29, 30, 31, 2) + e_ret())
    c = sbAppend(c, e_ldr8(0, 31, 1) + e_lsl1(0, 0) + e_orrImm1(0, 0) + e_addi(31, 31, 144) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func memfdFindChunk(baseRva, tableRva, fdReg) {
    let c = sbNew()
    c = sbAppend(c, e_loadAbs(9, baseRva, tableRva))
    c = sbAppend(c, e_movz(10, 0) + e_movz(13, 5) + e_lslv(13, 10, 13) + e_addr(11, 9, 13))
    c = sbAppend(c, e_ldr0(12, 11))
    c = sbAppend(c, e_cbz(12, 12) + e_cmp(12, fdReg) + e_beq(24))
    c = sbAppend(c, e_addi(10, 10, 1) + e_movz(12, 16) + e_cmp(10, 12) + e_blt(0 - 40))
    c = sbAppend(c, e_movz(11, 0))
    emit sbToString(c)
}
func emitMemfdCreate(thisOff, wsInitRva, atoiRva, allocRva, memfdRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(1, "0", 32, thisOff, wsInitRva, atoiRva))
    c = sbAppend(c, e_loadAbs(9, thisOff + len(sbToString(c)) / 3, memfdRva))
    c = sbAppend(c, e_loadAbs(10, thisOff + len(sbToString(c)) / 3, memfdRva + 512))
    c = sbAppend(c, e_ldr0(11, 10) + e_movz(12, 16) + e_cmp(11, 12) + e_blt(20))
    c = sbAppend(c, e_movn(0, 0) + e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    c = sbAppend(c, e_addi(12, 11, 1) + e_str0(12, 10))
    c = sbAppend(c, e_movz(13, 5) + e_lslv(13, 11, 13) + e_addr(13, 9, 13))
    c = sbAppend(c, e_movz(14, 0) + e_movk16(14, 16384) + e_addr(14, 14, 11))
    c = sbAppend(c, e_str0(14, 13))
    c = sbAppend(c, e_ldr8(0, 31, 0))
    c = sbAppend(c, e_bl(allocRva - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_str8(0, 13, 1))
    c = sbAppend(c, e_ldr8(12, 31, 0) + e_str8(12, 13, 2) + e_str8(31, 13, 3))
    c = sbAppend(c, e_movr(0, 14) + e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitMmapShared(thisOff, wsInitRva, atoiRva, memfdRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(2, "0,1", 32, thisOff, wsInitRva, atoiRva))
    c = sbAppend(c, memfdFindChunk(thisOff + len(sbToString(c)) / 3, memfdRva, 0))
    c = sbAppend(c, e_movz(0, 0) + e_cbz(11, 8) + e_ldr8(0, 11, 1))
    c = sbAppend(c, e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitFdWrite(thisOff, wspRva, wsInitRva, atoiRva, memfdRva, ptyRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(3, "0,2", 48, thisOff, wsInitRva, atoiRva))
    let ckStart = thisOff + len(sbToString(c)) / 3
    let actStart = ckStart + 40
    let act = sbNew()
    act = sbAppend(act, e_ldr8(0, 9, 3) + e_ldr8(1, 31, 1) + e_ldr8(2, 31, 2) + e_addi(3, 31, 24) + e_movz(4, 0))
    act = sbAppend(act, e_bl(0x1068 - (actStart + len(sbToString(act)) / 3)))
    act = sbAppend(act, e_ldr8(0, 31, 2) + e_lsl1(0, 0) + e_orrImm1(0, 0) + e_addi(31, 31, 48) + e_ldp(29, 30, 31, 2) + e_ret())
    let actLen = len(sbToString(act)) / 3
    let ck = sbNew()
    ck = sbAppend(ck, e_movz(9, 16) + e_cmp(0, 9) + e_bhs(32 + actLen))
    ck = sbAppend(ck, e_loadAbs(9, ckStart + 12, ptyRva) + e_movz(10, 6) + e_lslv(10, 0, 10) + e_addr(9, 9, 10) + e_ldr0(11, 9) + e_cbz(11, 4 + actLen))
    c = sbAppend(c, sbToString(ck) + sbToString(act))
    c = sbAppend(c, memfdFindChunk(thisOff + len(sbToString(c)) / 3, memfdRva, 0))
    let bodyBase = thisOff + len(sbToString(c)) / 3 + 4
    let body = sbNew()
    body = sbAppend(body, e_ldr8(12, 11, 2) + e_ldr8(13, 11, 3) + e_ldr8(14, 11, 1))
    body = sbAppend(body, e_subr(15, 12, 13) + e_cmp(2, 15) + e_ble(8) + e_movr(2, 15))
    body = sbAppend(body, e_movz(16, 0))
    let loopBase = bodyBase + len(sbToString(body)) / 3
    body = sbAppend(body, e_cmp(16, 2) + e_bge(24))
    body = sbAppend(body, e_ldrbO(3, 1, 16) + e_addr(4, 14, 13) + e_strbR(3, 4, 16) + e_addi(16, 16, 1))
    body = sbAppend(body, e_b(loopBase - (bodyBase + len(sbToString(body)) / 3)))
    body = sbAppend(body, e_addr(13, 13, 2) + e_str8(13, 11, 3))
    body = sbAppend(body, e_movr(0, 2) + e_lsl1(0, 0) + e_orrImm1(0, 0))
    body = sbAppend(body, e_addi(31, 31, 48) + e_ldp(29, 30, 31, 2) + e_ret())
    let bodyLen = len(sbToString(body)) / 3
    c = sbAppend(c, e_cbz(11, 4 + bodyLen))
    c = sbAppend(c, sbToString(body))
    c = sbAppend(c, e_movz(3, 0))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 3 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_sxtw(0, 0))
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 48) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitFdReadN(thisOff, wspRva, wsInitRva, atoiRva, memfdRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(3, "0,2", 48, thisOff, wsInitRva, atoiRva))
    c = sbAppend(c, memfdFindChunk(thisOff + len(sbToString(c)) / 3, memfdRva, 0))
    let bodyBase = thisOff + len(sbToString(c)) / 3 + 4
    let body = sbNew()
    body = sbAppend(body, e_ldr8(12, 11, 2) + e_ldr8(13, 11, 3) + e_ldr8(14, 11, 1))
    body = sbAppend(body, e_subr(15, 12, 13) + e_cmp(2, 15) + e_ble(8) + e_movr(2, 15))
    body = sbAppend(body, e_movz(16, 0) + e_addr(4, 14, 13))
    let loopBase = bodyBase + len(sbToString(body)) / 3
    body = sbAppend(body, e_cmp(16, 2) + e_bge(20))
    body = sbAppend(body, e_ldrbO(3, 4, 16) + e_strbR(3, 1, 16) + e_addi(16, 16, 1))
    body = sbAppend(body, e_b(loopBase - (bodyBase + len(sbToString(body)) / 3)))
    body = sbAppend(body, e_addr(13, 13, 2) + e_str8(13, 11, 3))
    body = sbAppend(body, e_movr(0, 2) + e_lsl1(0, 0) + e_orrImm1(0, 0))
    body = sbAppend(body, e_addi(31, 31, 48) + e_ldp(29, 30, 31, 2) + e_ret())
    let bodyLen = len(sbToString(body)) / 3
    c = sbAppend(c, e_cbz(11, 4 + bodyLen))
    c = sbAppend(c, sbToString(body))
    c = sbAppend(c, e_movz(3, 0))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 4 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_sxtw(0, 0))
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 48) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitFdRead(thisOff, wspRva, wsInitRva, atoiRva, allocRva, memfdRva, ptyRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(2, "0,1", 32, thisOff, wsInitRva, atoiRva))
    let ckStart = thisOff + len(sbToString(c)) / 3
    let actStart = ckStart + 40
    let act = sbNew()
    act = sbAppend(act, e_ldr8(0, 9, 4) + e_str8(0, 31, 3))
    act = sbAppend(act, e_ldr8(0, 31, 1) + e_addi(0, 0, 1))
    act = sbAppend(act, e_bl(allocRva - (actStart + len(sbToString(act)) / 3)))
    act = sbAppend(act, e_str8(0, 31, 2) + e_str8(31, 31, 0))
    act = sbAppend(act, e_ldr8(0, 31, 3) + e_movz(1, 0) + e_movz(2, 0) + e_movz(3, 0) + e_addi(4, 31, 0) + e_movz(5, 0))
    act = sbAppend(act, e_bl(0x11e8 - (actStart + len(sbToString(act)) / 3)))
    act = sbAppend(act, e_ldrw0(9, 31) + e_ldr8(10, 31, 1) + e_cmp(9, 10) + e_ble(8) + e_movr(9, 10))
    act = sbAppend(act, e_str8(31, 31, 0) + e_ldr8(0, 31, 3) + e_ldr8(1, 31, 2) + e_movr(2, 9) + e_addi(3, 31, 0) + e_movz(4, 0))
    act = sbAppend(act, e_bl(0x108c - (actStart + len(sbToString(act)) / 3)))
    act = sbAppend(act, e_ldrw0(9, 31) + e_ldr8(10, 31, 2) + e_strbR(31, 10, 9) + e_movr(0, 10))
    act = sbAppend(act, e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    let actLen = len(sbToString(act)) / 3
    let ck = sbNew()
    ck = sbAppend(ck, e_movz(9, 16) + e_cmp(0, 9) + e_bhs(32 + actLen))
    ck = sbAppend(ck, e_loadAbs(9, ckStart + 12, ptyRva) + e_movz(10, 6) + e_lslv(10, 0, 10) + e_addr(9, 9, 10) + e_ldr0(11, 9) + e_cbz(11, 4 + actLen))
    c = sbAppend(c, sbToString(ck) + sbToString(act))
    c = sbAppend(c, e_ldr8(0, 31, 1) + e_addi(0, 0, 1))
    c = sbAppend(c, e_bl(allocRva - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_str8(0, 31, 2))
    c = sbAppend(c, e_ldr8(0, 31, 0))
    c = sbAppend(c, memfdFindChunk(thisOff + len(sbToString(c)) / 3, memfdRva, 0))
    let bodyBase = thisOff + len(sbToString(c)) / 3 + 4
    let body = sbNew()
    body = sbAppend(body, e_ldr8(12, 11, 2) + e_ldr8(13, 11, 3) + e_ldr8(14, 11, 1))
    body = sbAppend(body, e_ldr8(15, 31, 2) + e_ldr8(2, 31, 1))
    body = sbAppend(body, e_subr(16, 12, 13) + e_cmp(2, 16) + e_ble(8) + e_movr(2, 16))
    body = sbAppend(body, e_movz(16, 0) + e_addr(4, 14, 13))
    let loopBase = bodyBase + len(sbToString(body)) / 3
    body = sbAppend(body, e_cmp(16, 2) + e_bge(20))
    body = sbAppend(body, e_ldrbO(3, 4, 16) + e_strbR(3, 15, 16) + e_addi(16, 16, 1))
    body = sbAppend(body, e_b(loopBase - (bodyBase + len(sbToString(body)) / 3)))
    body = sbAppend(body, e_addr(13, 13, 2) + e_str8(13, 11, 3))
    body = sbAppend(body, e_strbR(31, 15, 2) + e_movr(0, 15))
    body = sbAppend(body, e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    let bodyLen = len(sbToString(body)) / 3
    c = sbAppend(c, e_cbz(11, 4 + bodyLen))
    c = sbAppend(c, sbToString(body))
    c = sbAppend(c, e_ldr8(0, 31, 0) + e_ldr8(1, 31, 2) + e_ldr8(2, 31, 1) + e_movz(3, 0))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 4 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_sxtw(0, 0))
    c = sbAppend(c, e_cmpi0(0) + e_bge(8) + e_movz(0, 0))
    c = sbAppend(c, e_ldr8(11, 31, 2) + e_movr(12, 0) + e_strbR(31, 11, 12) + e_movr(0, 11))
    c = sbAppend(c, e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitFdClose(thisOff, wspRva, wsInitRva, atoiRva, memfdRva, ptyRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(1, "0", 32, thisOff, wsInitRva, atoiRva))
    let ckStart = thisOff + len(sbToString(c)) / 3
    let actStart = ckStart + 40
    let act = sbNew()
    act = sbAppend(act, e_str8(9, 31, 1))
    act = sbAppend(act, e_ldr8(0, 9, 3))
    act = sbAppend(act, e_bl(0x1098 - (actStart + len(sbToString(act)) / 3)))
    act = sbAppend(act, e_ldr8(9, 31, 1) + e_ldr8(0, 9, 4))
    act = sbAppend(act, e_bl(0x1098 - (actStart + len(sbToString(act)) / 3)))
    act = sbAppend(act, e_ldr8(9, 31, 1) + e_ldr8(0, 9, 2))
    act = sbAppend(act, e_bl(0x1098 - (actStart + len(sbToString(act)) / 3)))
    act = sbAppend(act, e_ldr8(9, 31, 1) + e_str8(31, 9, 0) + e_str8(31, 9, 1))
    act = sbAppend(act, e_movz(0, 1) + e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    let actLen = len(sbToString(act)) / 3
    let ck = sbNew()
    ck = sbAppend(ck, e_movz(9, 16) + e_cmp(0, 9) + e_bhs(32 + actLen))
    ck = sbAppend(ck, e_loadAbs(9, ckStart + 12, ptyRva) + e_movz(10, 6) + e_lslv(10, 0, 10) + e_addr(9, 9, 10) + e_ldr0(11, 9) + e_cbz(11, 4 + actLen))
    c = sbAppend(c, sbToString(ck) + sbToString(act))
    c = sbAppend(c, memfdFindChunk(thisOff + len(sbToString(c)) / 3, memfdRva, 0))
    c = sbAppend(c, e_cbz(11, 24))
    c = sbAppend(c, e_str0(31, 11) + e_movz(0, 1) + e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 5 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitFdSetNonblock(thisOff, wspRva, wsInitRva, atoiRva, memfdRva) {
    let c = sbNew()
    c = sbAppend(c, wsPrologue(1, "0", 32, thisOff, wsInitRva, atoiRva))
    c = sbAppend(c, memfdFindChunk(thisOff + len(sbToString(c)) / 3, memfdRva, 0))
    c = sbAppend(c, e_cbz(11, 20))
    c = sbAppend(c, e_movz(0, 1) + e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    c = sbAppend(c, e_movz(9, 1) + e_str8(9, 31, 1))
    c = sbAppend(c, e_ldr8(0, 31, 0) + e_movz(1, 26238) + e_movk16(1, 32772) + e_addi(2, 31, 8))
    let cp = thisOff + len(sbToString(c)) / 3
    c = sbAppend(c, e_loadAbs(16, cp, wspRva + 10 * 8) + e_ldr0(16, 16) + e_blr(16))
    c = sbAppend(c, e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 32) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}


func emitVkResolve(vkDllRva, vkModRva, loadLibRva, getProcRva, thisOff) {
    let rb = thisOff + 28
    let res = sbNew()
    res = sbAppend(res, e_loadAbs(27, rb + len(sbToString(res)) / 3, vkModRva))
    res = sbAppend(res, e_ldr0(11, 27))
    res = sbAppend(res, e_cbnz(11, 28))
    res = sbAppend(res, e_loadAbs(0, rb + len(sbToString(res)) / 3, vkDllRva))
    res = sbAppend(res, e_bl(loadLibRva - (rb + len(sbToString(res)) / 3)))
    res = sbAppend(res, e_str0(0, 27))
    res = sbAppend(res, e_cbz(0, 28))
    res = sbAppend(res, e_movr(11, 0))
    res = sbAppend(res, e_movr(0, 11) + e_movr(1, 25))
    res = sbAppend(res, e_bl(getProcRva - (rb + len(sbToString(res)) / 3)))
    res = sbAppend(res, e_cbz(0, 8))
    res = sbAppend(res, e_str0(0, 26))
    let resLen = len(sbToString(res)) / 3
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2) + e_stp(25, 26, 31, -2) + e_stp(27, 28, 31, -2))
    c = sbAppend(c, e_movr(25, 0) + e_movr(26, 1))
    c = sbAppend(c, e_ldr0(9, 26))
    c = sbAppend(c, e_cbnz(9, 8 + resLen))
    c = sbAppend(c, sbToString(res))
    c = sbAppend(c, e_b(8))
    c = sbAppend(c, e_movr(0, 9))
    c = sbAppend(c, e_ldp(28, 27, 31, 2) + e_ldp(26, 25, 31, 2) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitVkCall(argc, nameRva, slotRva, off, resRva) {
    let c = sbNew()
    c = sbAppend(c, e_loadAbs(0, off, nameRva))
    c = sbAppend(c, e_loadAbs(1, off + 8, slotRva))
    c = sbAppend(c, e_bl(resRva - (off + 16)))
    let succBase = off + 24
    let succ = sbNew()
    let bp = argc - 1
    while bp >= 0 {
        succ = sbAppend(succ, e_ldr0(bp, 20) + e_addi(20, 20, 16))
        bp = bp - 1
    }
    let ui = 0
    while ui < argc {
        succ = sbAppend(succ, e_tst1(ui) + e_beq(8) + e_asrImm1(ui, ui))
        ui = ui + 1
    }
    let sp = succBase + len(sbToString(succ)) / 3
    succ = sbAppend(succ, e_loadAbs(16, sp, slotRva) + e_ldr0(16, 16) + e_blr(16))
    succ = sbAppend(succ, e_sxtw(0, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())
    succ = sbAppend(succ, e_b(20))
    let succLen = len(sbToString(succ)) / 3
    c = sbAppend(c, e_cbz(0, 4 + succLen))
    c = sbAppend(c, sbToString(succ))
    c = sbAppend(c, e_addi(20, 20, argc * 16) + e_movn(0, 0) + c_push())
    emit sbToString(c)
}

// Safe Win32 arg converter helper (placed after sAtoi in its 512B slot).
func emitWinArg() {
    emit "xECx03x1ExAAx1Fx00x40xF2xC1x01x00x54xE0x01x00xB4x09x00xA8xD2x1Fx00x09xEBx42x00x00x54x0Bx00x00x14xEAx03x00xAAx47x00x00x94x80x00x00xB4xE0x03x0AxAAxC4xFFxFFx97x05x00x00x14xE0x03x0AxAAx03x00x00x14x00xFCx41x93x01x00x00x14xFEx03x0CxAAxC0x03x5FxD6"
}
func win32IntArgs(name) {
    let t = "|Sleep|0|ExitProcess|0|GetStdHandle|0|WriteFile|0,2,4|CreateFileA|1,2,3,4,5,6|GetFileSizeEx|0|ReadFile|0,2,4|CloseHandle|0|GetEnvironmentVariableA|2|CreatePipe|2,3|CreateProcessA|2,3,4,5,6|WaitForSingleObject|0,1|GetConsoleMode|0|GetTempPathA|0|SetConsoleMode|0,1|GetCurrentDirectoryA|0|CopyFileA|2|FindNextFileA|0|FindClose|0|CreateProcessW|0,1,2,3,4,5,6,7|GetExitCodeProcess|0|AssignProcessToJobObject|0,1|CreateJobObjectW|0,1|PeekNamedPipe|0,2|ResumeThread|0|TerminateJobObject|0,1|TerminateProcess|0,1|SetHandleInformation|0,1,2|CreatePseudoConsole|0,1,2,3|DeleteProcThreadAttributeList|0|InitializeProcThreadAttributeList|0,1,2|ResizePseudoConsole|1|UpdateProcThreadAttribute|0,1,2,4,5,6|"
    let k = "|" + name + "|"
    let p = indexOf(t, k)
    if p < 0 { emit "" }
    let r = substring(t, p + len(k), len(t))
    let e = indexOf(r, "|")
    if e < 0 { emit "" }
    emit replace(substring(r, 0, e), ",", "\n")
}
func win32RawReturn(name) {
    if name == "GetEnvironmentStringsW" { emit "1" }
    if name == "LoadLibraryA" { emit "1" }
    if name == "GetProcAddress" { emit "1" }
    emit "0"
}
func isLinuxPtyBuiltin(b) {
    let key = "," + b + ","
    if indexOf(",ptyMaster 1,ptySlaveName 1,ptySetSize 3,ioctl 3,ptyForkExec 2,waitChild 1,procAlive 1,", key) >= 0 { emit "1" }
    emit "0"
}
func emitPtyStub(n, b, off, emptyRva) {
    let c = sbNew()
    c = sbAppend(c, e_addi(20, 20, n * 16))
    if startsWith(b, "ptySlaveName") {
        c = sbAppend(c, e_loadAbs(0, off + 4, emptyRva))
    } else {
        if startsWith(b, "procAlive") { c = sbAppend(c, e_movz(0, 1)) } else { c = sbAppend(c, e_movn(0, 0)) }
    }
    c = sbAppend(c, c_push())
    emit sbToString(c)
}

func emitPtyMaster(ptyRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_loadAbs(9, thisOff + len(sbToString(c)) / 3, ptyRva))
    c = sbAppend(c, e_movz(10, 0) + e_movz(15, 4))
    c = sbAppend(c, e_cmp(10, 15) + e_bge(32))
    c = sbAppend(c, e_movz(11, 6) + e_lslv(11, 10, 11) + e_addr(11, 9, 11))
    c = sbAppend(c, e_ldr0(12, 11) + e_cbz(12, 20))
    c = sbAppend(c, e_addi(10, 10, 1) + e_b(0 - 32))
    c = sbAppend(c, e_movn(0, 0) + e_ret())
    c = sbAppend(c, e_movz(12, 1) + e_str8(12, 11, 0))
    c = sbAppend(c, e_movz(12, 24) + e_str8(12, 11, 5))
    c = sbAppend(c, e_movz(12, 80) + e_str8(12, 11, 6))
    c = sbAppend(c, e_str8(11, 9, 32))
    c = sbAppend(c, e_lsl1(0, 10) + e_orrImm1(0, 0) + e_ret())
    emit sbToString(c)
}
func emitPtySlaveName(allocRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2) + e_movz(0, 12))
    c = sbAppend(c, e_bl(allocRva - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_movr(9, 0) + e_movz(10, 25647) + e_movk16(10, 30309) + e_movk32(10, 28719) + e_movk48(10, 29556))
    c = sbAppend(c, e_str0(10, 9) + e_movz(11, 12335) + e_str8(11, 9, 1))
    c = sbAppend(c, e_movr(0, 9) + e_ldp(29, 30, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitPtySetSize(ptyRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_loadAbs(9, thisOff + len(sbToString(c)) / 3, ptyRva))
    c = sbAppend(c, e_asrImm1(0, 0) + e_asrImm1(1, 1) + e_asrImm1(2, 2))
    c = sbAppend(c, e_movz(11, 6) + e_lslv(11, 0, 11) + e_addr(10, 9, 11))
    c = sbAppend(c, e_str8(1, 10, 5) + e_str8(2, 10, 6))
    c = sbAppend(c, e_movz(0, 1) + e_ret())
    emit sbToString(c)
}
func emitPtyIoctl(ptyRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_loadAbs(9, thisOff + len(sbToString(c)) / 3, ptyRva))
    c = sbAppend(c, e_asrImm1(0, 0))
    c = sbAppend(c, e_movz(11, 6) + e_lslv(11, 0, 11) + e_addr(10, 9, 11))
    c = sbAppend(c, e_ldr8(12, 10, 5) + e_ldr8(13, 10, 6))
    c = sbAppend(c, e_movz(11, 0) + e_strhR(12, 2, 11) + e_movz(11, 2) + e_strhR(13, 2, 11))
    c = sbAppend(c, e_movz(0, 1) + e_ret())
    emit sbToString(c)
}
func emitPtyForkExec(ptyRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_stp(19, 20, 31, -2) + e_stp(29, 30, 31, -2) + e_subi(31, 31, 208))
    c = sbAppend(c, e_loadAbs(9, thisOff + len(sbToString(c)) / 3, ptyRva + 256) + e_ldr0(19, 9))
    c = sbAppend(c, e_movz(5, 24) + e_strw0(5, 31) + e_str8(31, 31, 1) + e_str8(31, 31, 2) + e_movz(5, 1) + e_addi(6, 31, 16) + e_strw0(5, 6))
    c = sbAppend(c, e_addi(0, 31, 24) + e_addi(1, 31, 32) + e_addi(2, 31, 0) + e_movz(3, 0))
    c = sbAppend(c, e_bl(0x10c8 - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_addi(0, 31, 40) + e_addi(1, 31, 48) + e_addi(2, 31, 0) + e_movz(3, 0))
    c = sbAppend(c, e_bl(0x10c8 - (thisOff + len(sbToString(c)) / 3)))
    let k = 0
    while k < 13 { c = sbAppend(c, e_str8(31, 31, 7 + k))  k = k + 1 }
    c = sbAppend(c, e_movz(5, 104) + e_addi(6, 31, 56) + e_strw0(5, 6))
    c = sbAppend(c, e_movz(5, 256) + e_addi(6, 31, 116) + e_strw0(5, 6))
    c = sbAppend(c, e_ldr8(5, 31, 3) + e_str8(5, 31, 17) + e_ldr8(5, 31, 6) + e_str8(5, 31, 18) + e_str8(5, 31, 19))
    c = sbAppend(c, e_movz(5, 28003) + e_movk16(5, 11876) + e_movk32(5, 30821) + e_movk48(5, 101) + e_str8(5, 31, 23))
    c = sbAppend(c, e_str8(31, 31, 20) + e_str8(31, 31, 21) + e_str8(31, 31, 22))
    c = sbAppend(c, e_movz(0, 0) + e_addi(1, 31, 184) + e_movz(2, 0) + e_movz(3, 0) + e_movz(4, 1) + e_movz(5, 0) + e_movk16(5, 2048) + e_movz(6, 0) + e_movz(7, 0))
    c = sbAppend(c, e_subi(31, 31, 16) + e_addi(9, 31, 72) + e_str8(9, 31, 0) + e_addi(9, 31, 176) + e_str8(9, 31, 1))
    c = sbAppend(c, e_bl(0x10d4 - (thisOff + len(sbToString(c)) / 3)) + e_addi(31, 31, 16))
    c = sbAppend(c, e_ldr8(0, 31, 3))
    c = sbAppend(c, e_bl(0x1098 - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_ldr8(0, 31, 6))
    c = sbAppend(c, e_bl(0x1098 - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_ldr8(5, 31, 20) + e_str8(5, 19, 2) + e_ldrwI(5, 31, 176) + e_str8(5, 19, 1))
    c = sbAppend(c, e_ldr8(5, 31, 4) + e_str8(5, 19, 3) + e_ldr8(5, 31, 5) + e_str8(5, 19, 4))
    c = sbAppend(c, e_ldr8(0, 31, 21))
    c = sbAppend(c, e_bl(0x1098 - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_ldr8(0, 19, 1) + e_lsl1(0, 0) + e_orrImm1(0, 0))
    c = sbAppend(c, e_addi(31, 31, 208) + e_ldp(29, 30, 31, 2) + e_ldp(19, 20, 31, 2) + e_ret())
    emit sbToString(c)
}
func emitWaitChild(ptyRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2) + e_asrImm1(0, 0))
    c = sbAppend(c, e_loadAbs(9, thisOff + len(sbToString(c)) / 3, ptyRva) + e_movz(10, 0) + e_movz(15, 4))
    c = sbAppend(c, e_cmp(10, 15) + e_bge(76))
    c = sbAppend(c, e_movz(11, 6) + e_lslv(11, 10, 11) + e_addr(11, 9, 11) + e_ldr8(12, 11, 1))
    c = sbAppend(c, e_cmp(12, 0) + e_beq(12) + e_addi(10, 10, 1) + e_b(0 - 36))
    c = sbAppend(c, e_ldr8(0, 11, 2) + e_movz(1, 0))
    c = sbAppend(c, e_bl(0x10e0 - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_cmpi0(0) + e_cbz(0, 12) + e_movz(0, 1) + e_b(8) + e_movz(0, 3))
    c = sbAppend(c, e_ldp(29, 30, 31, 2) + e_ret())
    c = sbAppend(c, e_movz(0, 1) + e_b(0 - 12))
    emit sbToString(c)
}
func emitProcAlive(ptyRva, thisOff) {
    let c = sbNew()
    c = sbAppend(c, e_stp(29, 30, 31, -2) + e_asrImm1(0, 0))
    c = sbAppend(c, e_loadAbs(9, thisOff + len(sbToString(c)) / 3, ptyRva) + e_movz(10, 0) + e_movz(15, 4))
    c = sbAppend(c, e_cmp(10, 15) + e_bge(72))
    c = sbAppend(c, e_movz(11, 6) + e_lslv(11, 10, 11) + e_addr(11, 9, 11) + e_ldr8(12, 11, 1))
    c = sbAppend(c, e_cmp(12, 0) + e_beq(12) + e_addi(10, 10, 1) + e_b(0 - 36))
    c = sbAppend(c, e_ldr8(0, 11, 2) + e_movz(1, 0))
    c = sbAppend(c, e_bl(0x10e0 - (thisOff + len(sbToString(c)) / 3)))
    c = sbAppend(c, e_cbz(0, 12) + e_movz(0, 3) + e_b(8) + e_movz(0, 1))
    c = sbAppend(c, e_ldp(29, 30, 31, 2) + e_ret())
    c = sbAppend(c, e_movz(0, 1) + e_b(0 - 12))
    emit sbToString(c)
}
func emitPE1(csum, textHx, rdataHx, dataHx, textVa, entryRva, rdataVa, pdataVa, relocVa, dataVa, dataVsize, impRva, lcRva, relocHx2, exportRva, exportSize, isDll) {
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
    let coffChar = 0x0022
    if isDll == "1" { coffChar = 0x2022 }
    let coff = asc("PE") + "x00" + "x00"
        + w16le(0xAA64) + w16le(5) + w32le(0) + w32le(0) + w32le(0)
        + w16le(240) + w16le(coffChar)
    let opt = w16le(0x20B) + hb(14) + hb(38)
        + w32le(sizeCode) + w32le(sizeInit) + w32le(0)
        + w32le(entryRva) + w32le(textVa)
        + w64le(0x40000000, 1)
        + w32le(0x1000) + w32le(0x200)
        + w16le(10) + w16le(0) + w16le(10) + w16le(0) + w16le(10) + w16le(0)
        + w32le(0)
        + w32le(sizeImage) + w32le(1024) + w32le(csum)
        + w16le(3) + w16le(0x8160)
        + w64le(0x100000, 0) + w64le(0x100000, 0) + w64le(0x100000, 0) + w64le(0x1000, 0)
        + w32le(0) + w32le(16)
        + w32le(exportRva) + w32le(exportSize)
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
        + w32le(0) + w32le(0) + w16le(0) + w16le(0) + w32le(7 * 536870912 + 32)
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

// rawRealloc(ptr, n): allocate new GC-managed block via sAlloc(n), copy
// min(old capacity, n) bytes from ptr, return new pointer. The old sAlloc
// block remains GC-managed (rawFree is a GC-safe no-op release hook).
// 108 bytes: pop n/ptr, derive capacity from [ptr-8] GC header, csel min,
// bl sAlloc, byte-copy loop, push newptr.
func emitRawReallocInline(allocOff, thisOff) {
    let c = sbNew()
    c = sbAppend(c, c_pop1() + c_pop0())                       // [0..15] x1=n(tagged), x0=ptr
    c = sbAppend(c, e_movr(10, 0) + e_asrImm1(11, 1))          // [16,20] x10=oldptr; x11=n raw
    c = sbAppend(c, e_cbz(10, 28))                             // [24] null ptr -> Lnocap at 52
    c = sbAppend(c, e_subi(12, 10, 8) + e_ldr0(12, 12) + e_subi(12, 12, 16))  // [28..39] oldcap=[ptr-8]-16
    c = sbAppend(c, e_cmp(11, 12) + e_csel(13, 11, 12, 11) + e_b(8))  // [40..51] x13=min(n,oldcap); -> Laftercap 56
    c = sbAppend(c, e_movz(13, 0))                             // [52] Lnocap: len=0
    c = sbAppend(c, e_movr(0, 11) + e_bl(allocOff - (thisOff + 60)))  // [56,60] Laftercap: x0=n raw; alloc
    c = sbAppend(c, e_movr(14, 0) + e_movz(15, 0))             // [64,68] x14=newptr; x15=i=0
    c = sbAppend(c, e_cmp(15, 13) + e_bge(20))                 // [72,76] Lloop: i>=len -> Ldone 96
    c = sbAppend(c, e_ldrbO(3, 10, 15) + e_strbR(3, 14, 15) + e_addi(15, 15, 1) + e_b(0 - 20))  // [80..95] copy byte; -> Lloop 72
    c = sbAppend(c, e_movr(0, 14) + c_push())                  // [96..107] Ldone: push newptr
    emit sbToString(c)
}
func runIR(inFile, outFile) {
    let irRaw = readFile(inFile)
    let nRaw = toInt(lineCount(irRaw))
    let cleanB = sbNew()
    let ci = 0
    while ci < nRaw {
        let cl = getLine(irRaw, ci)
        if !(startsWith(cl, ";") || cl == "") { cleanB = sbAppend(cleanB, cl + "\n") }
        ci = ci + 1
    }
    let ir = sbToString(cleanB)
    let nlines = toInt(lineCount(ir))

    // DLL mode by output extension; export names for the PE export directory.
    let isDll = "0"
    if endsWith(outFile, ".dll") { isDll = "1" }
    let exportNames = ""
    let ei = 0
    while ei < nlines {
        let le = getLine(ir, ei)
        if opcode(le) == "EXPORT" { exportNames = exportNames + "\n" + operand(le) }
        ei = ei + 1
    }
    if len(exportNames) > 0 { exportNames = substring(exportNames, 1, len(exportNames)) }
    let exportCount = 0
    if len(exportNames) > 0 { exportCount = toInt(lineCount(exportNames)) }

    // Layout (image-relative RVAs).
    let RVA_TEXT = 4096
    let DATA_VSIZE = 1879048192  // 0x70000000, 1.75 GB — parity with macho_arm64_self.k DATA_VMSIZE()
    let OPTOP_OFF = 268435200

    // Pass 1: code size + label/func tables (mirrors elf.k sizing pass).
    // Imported kernel32 functions, in IAT/thunk order (offsets are computed
    // from this list; never hardcode them). New entries are APPENDED so the
    // existing thunk offsets (+80, +92, ... +224 and CreateDirectoryA @19) stay
    // valid.
    let impNameList = "ExitProcess\nGetStdHandle\nWriteFile\nCreateFileA\nGetFileSizeEx\nReadFile\nCloseHandle\nLoadLibraryA\nGetProcAddress\nGetEnvironmentVariableA\nCreatePipe\nCreateProcessA\nWaitForSingleObject\nDeleteFileA\nFindFirstFileA\nGetConsoleMode\nGetTempPathA\nGetFileAttributesA\nSetConsoleMode\nCreateDirectoryA\nRemoveDirectoryA\nSetCurrentDirectoryA\nGetCurrentDirectoryA\nMoveFileA\nCopyFileA\nFindNextFileA\nFindClose\nCreateProcessW\nGetLastError\nGetExitCodeProcess\nAssignProcessToJobObject\nCreateJobObjectW\nFreeEnvironmentStringsW\nGetEnvironmentStringsW\nPeekNamedPipe\nResumeThread\nTerminateJobObject\nTerminateProcess\nSetHandleInformation\nClosePseudoConsole\nCreatePseudoConsole\nDeleteProcThreadAttributeList\nInitializeProcThreadAttributeList\nResizePseudoConsole\nUpdateProcThreadAttribute\nSetEnvironmentVariableA\nGetSystemTimeAsFileTime\nSleep\nCreateThread"
    let nImp = toInt(lineCount(impNameList))
    let STUB = 80 + nImp * 12
    // Thunk RVAs for the appended imports (index in impNameList).
    let tGetExitCodeProcess = RVA_TEXT + 80 + 29 * 12
    let tSetEnvironmentVariableA = RVA_TEXT + 80 + 45 * 12
    let tGetSystemTimeAsFileTime = RVA_TEXT + 80 + 46 * 12
    let tSleep = RVA_TEXT + 80 + 47 * 12
    let tCreateThread = RVA_TEXT + 80 + 48 * 12

    let mainStart = 0 - 1
    let allFuncs = ""
    let i = 0
    while i < nlines {
        let ml = getLine(ir, i)
        if opcode(ml) == "FUNC" {
            allFuncs = allFuncs + "\n" + headName(ml) + " "
            if headName(ml) == "__main__" { mainStart = i }
        }
        i = i + 1
    }
    let globalTab = ""
    if mainStart >= 0 { globalTab = buildSlots(ir, mainStart, "", "1") }

    let labelTabB = sbNew()
    let funcTabB = sbNew()
    let aoff = RVA_TEXT + STUB
    let scope = ""
    let declared = ""
    let curChunks = 1
    let mainRVA = 0
    let codeSize = 0
    i = 0
    while i < nlines {
        let ln0 = getLine(ir, i)
        let op0 = opcode(ln0)
        if op0 == "FUNC" && headName(ln0) == "__main__" { mainRVA = aoff }
        if op0 == "FUNC" {
            scope = headName(ln0)  declared = ""
            let isMs = "0"
            if headName(ln0) == "__main__" { isMs = "1" }
            let lc0 = toInt(countLocals(ir, i, globalTab, isMs))
            curChunks = (lc0 * 16 + 4079) / 4080
            if curChunks < 1 { curChunks = 1 }
        }
        if op0 == "PARAM" || op0 == "LOCAL" { declared = declared + "\n" + operand(ln0) + " " }
        if op0 == "LABEL" { labelTabB = sbAppend(labelTabB, "\n" + scope + ":" + operand(ln0) + " " + (aoff + "")) }
        if op0 == "FUNC"  { funcTabB = sbAppend(funcTabB, "\n" + headName(ln0) + " " + (aoff + "")) }
        let bs = toInt(opBytes1(ir, i, scope, globalTab, declared, curChunks, allFuncs, impNameList))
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
        if isStrPush(l0) == "1" { strBytes = strBytes + toInt(spanEven(len(quoted(l0)) + 1)) }
        i = i + 1
    }

    // Field-name table (for SETFIELD/GETFIELD immediates), after strings.
    let fieldBytes = 0
    i = 0
    while i < nlines {
        let lf = getLine(ir, i)
        let opf = opcode(lf)
        if opf == "SETFIELD" || opf == "GETFIELD" { fieldBytes = fieldBytes + toInt(spanEven(len(operand(lf)) + 1)) }
        i = i + 1
    }

    // Section RVAs (must match emitPE1's layout math).
    let helperBaseRVA = RVA_TEXT + STUB + codeSize
    let gcRva = helperBaseRVA + 46592   // 91 x 512B slots (adds 7 PTY helpers)
    let sAlloc = helperBaseRVA
    let sStrInt = helperBaseRVA + 512
    let sPlus = helperBaseRVA + 1024
    let sAtoi = helperBaseRVA + 1536
    let sWinArg = sAtoi + 192
    let sIsnum = helperBaseRVA + 2048
    let sEq = helperBaseRVA + 2560
    let sCmp = helperBaseRVA + 3072
    let sConcat = helperBaseRVA + 3584
    let sIsTruthy = helperBaseRVA + 4096
    let sSetField = helperBaseRVA + 4608
    let sGetField = helperBaseRVA + 5120
    let sFLoad1 = helperBaseRVA + 5632
    let sFLoad2 = helperBaseRVA + 6144
    let sFBox = helperBaseRVA + 6656
    let sFFormat = helperBaseRVA + 7168
    let sSbNew = helperBaseRVA + 7680
    let sSbAppend = helperBaseRVA + 8192
    let sSbToString = helperBaseRVA + 8704
    let sCount = helperBaseRVA + 9216
    let sSubstr = helperBaseRVA + 9728
    let sTrim = helperBaseRVA + 10240
    let sStartsWith = helperBaseRVA + 10752
    let sEndsWith = helperBaseRVA + 11264
    let sRepeat = helperBaseRVA + 11776
    let sContains = helperBaseRVA + 12288
    let sIndexOf = helperBaseRVA + 12800
    let sToUpper = helperBaseRVA + 13312
    let sToLower = helperBaseRVA + 13824
    let sReverse = helperBaseRVA + 14336
    let sIndex = helperBaseRVA + 14848
    let sSplit = helperBaseRVA + 15360
    let sLinecount = helperBaseRVA + 15872
    let sGetline = helperBaseRVA + 16384
    let sPrintErr = helperBaseRVA + 16896
    let sStrlen = helperBaseRVA + 17408
    let sReplace = helperBaseRVA + 17920
    let sPrint = helperBaseRVA + 18432
    let sKpDisp = helperBaseRVA + 18944
    let sArgCount = helperBaseRVA + 19456
    let sArg = helperBaseRVA + 19968
    let sReadFile = helperBaseRVA + 20480
    let sWriteFile = helperBaseRVA + 20992
    let sHasField = helperBaseRVA + 21504
    let sStructFields = helperBaseRVA + 22016
    let sExec = helperBaseRVA + 22528
    let sReadLine = helperBaseRVA + 24576
    let sWinArgvInit = helperBaseRVA + 23040
    let sWriteBytes = helperBaseRVA + 24064
    let sPow = helperBaseRVA + 25088
    let sMkDirA = helperBaseRVA + 25600
    let sRange = helperBaseRVA + 26112
    let sPadLeft = helperBaseRVA + 26624
    let sPadRight = helperBaseRVA + 27136
    let sHex = helperBaseRVA + 27648
    let sRandom = helperBaseRVA + 28160
    let sTimestamp = helperBaseRVA + 28672
    let sSleepUs = helperBaseRVA + 29184
    let sShellRun = helperBaseRVA + 29696
    let sStructGet = helperBaseRVA + 30208
    let sAtomicInc = helperBaseRVA + 30720
    let sThreadSpawn = helperBaseRVA + 31232
    let sThreadJoin = helperBaseRVA + 31744
    let sWsInit = helperBaseRVA + 32256
    let sSockMake = helperBaseRVA + 32768
    let sSockBind = helperBaseRVA + 33280
    let sSockListen = helperBaseRVA + 33792
    let sSockAccept = helperBaseRVA + 34304
    let sSockRecv = helperBaseRVA + 34816
    let sSockSend = helperBaseRVA + 35328
    let sSockClose = helperBaseRVA + 35840
    let sSockRecvStr = helperBaseRVA + 36352
    let sSockConnect = helperBaseRVA + 36864
    let sSockSendFd = helperBaseRVA + 37376
    let sSockRecvFd = helperBaseRVA + 37888
    let sUnixConnect = helperBaseRVA + 38400
    let sFdReadN = helperBaseRVA + 38912
    let sFdRead = helperBaseRVA + 39424
    let sFdWrite = helperBaseRVA + 39936
    let sFdClose = helperBaseRVA + 40448
    let sFdSetNonblock = helperBaseRVA + 40960
    let sMemfdCreate = helperBaseRVA + 41472
    let sMmapShared = helperBaseRVA + 41984
    let sVkResolve = helperBaseRVA + 42496
    let sPtyMaster = helperBaseRVA + 43008
    let sPtySlaveName = helperBaseRVA + 43520
    let sPtySetSize = helperBaseRVA + 44032
    let sPtyIoctl = helperBaseRVA + 44544
    let sPtyForkExec = helperBaseRVA + 45056
    let sWaitChild = helperBaseRVA + 45568
    let sProcAlive = helperBaseRVA + 46080
    let gcSlotRva = gcRva + 864
    let textRaw = roundUpN(STUB + codeSize + 46592 + 1280, 512)
    let RVA_RDATA = RVA_TEXT + roundUpN(textRaw, 4096)
    let relStr = (nImp + 1) * 16 + 40
    let relDll = relStr
    let k2 = 0
    while k2 < nImp { relDll = relDll + 2 + len(getLine(impNameList, k2)) + 1  k2 = k2 + 1 }
    let relNl = relDll + 13
    let relCmd = relNl + 1
    let cmdPad = ""
    if relCmd % 2 > 0 { relCmd = relCmd + 1  cmdPad = "x00" }
    let wsDll = "ws2_32.dll"
    let wsStartup = "WSAStartup"
    let wsSocket = "socket"
    let wsConnect = "connect"
    let wsSend = "send"
    let wsRecv = "recv"
    let wsClose = "closesocket"
    let wsBind = "bind"
    let wsListen = "listen"
    let wsAccept = "accept"
    let wsOpt = "setsockopt"
    let wsIoctl = "ioctlsocket"
    let wsErr = "WSAGetLastError"
    let wsDllOff = relCmd + 12
    let wsStartupOff = wsDllOff + len(wsDll) + 1
    let wsSocketOff = wsStartupOff + len(wsStartup) + 1
    let wsConnectOff = wsSocketOff + len(wsSocket) + 1
    let wsSendOff = wsConnectOff + len(wsConnect) + 1
    let wsRecvOff = wsSendOff + len(wsSend) + 1
    let wsCloseOff = wsRecvOff + len(wsRecv) + 1
    let wsBindOff = wsCloseOff + len(wsClose) + 1
    let wsListenOff = wsBindOff + len(wsBind) + 1
    let wsAcceptOff = wsListenOff + len(wsListen) + 1
    let wsOptOff = wsAcceptOff + len(wsAccept) + 1
    let wsIoctlOff = wsOptOff + len(wsOpt) + 1
    let wsErrOff = wsIoctlOff + len(wsIoctl) + 1
    let vkDll = "vulkan-1.dll"
    let vkEnumVer = "vkEnumerateInstanceVersion"
    let vkCreate = "vkCreateInstance"
    let vkDestroy = "vkDestroyInstance"
    let vkEnumExt = "vkEnumerateInstanceExtensionProperties"
    let vkEnumPhys = "vkEnumeratePhysicalDevices"
    let vkGetProps = "vkGetPhysicalDeviceProperties"
    let vkDllOff = wsErrOff + len(wsErr) + 1
    let vkEnumVerOff = vkDllOff + len(vkDll) + 1
    let vkCreateOff = vkEnumVerOff + len(vkEnumVer) + 1
    let vkDestroyOff = vkCreateOff + len(vkCreate) + 1
    let vkEnumExtOff = vkDestroyOff + len(vkDestroy) + 1
    let vkEnumPhysOff = vkEnumExtOff + len(vkEnumExt) + 1
    let vkGetPropsOff = vkEnumPhysOff + len(vkEnumPhys) + 1
    let relLc = vkGetPropsOff + len(vkGetProps) + 1
    if relLc % 8 > 0 { relLc = relLc + (8 - relLc % 8) }
    let impOff = strBytes + fieldBytes
    if impOff % 8 > 0 { impOff = impOff + (8 - impOff % 8) }
    if impOff % 4096 > (4096 - relLc - 160) { impOff = impOff + (4096 - impOff % 4096) }
    let lcOff = impOff + relLc
    let rdataContent = lcOff + 160
    // Export directory (DLL exports) after the load config.
    let dllBaseName = outFile
    let dbi = len(dllBaseName) - 1
    while dbi >= 0 && dllBaseName[dbi] != "\\" && dllBaseName[dbi] != "/" { dbi = dbi - 1 }
    dllBaseName = substring(dllBaseName, dbi + 1, len(dllBaseName))
    let exportRva = 0
    let exportSize = 0
    let exportHx = ""
    if exportCount > 0 {
        exportRva = RVA_RDATA + rdataContent
        let dummy = buildExportTable(exportNames, exportCount, funcTab, RVA_RDATA, rdataContent, dllBaseName, "")
        exportSize = len(dummy) / 3
        rdataContent = rdataContent + exportSize
    }
    let rdataRaw = roundUpN(rdataContent, 512)
    let RVA_PDATA = RVA_RDATA + roundUpN(rdataRaw, 4096)
    let RVA_RELOC = RVA_PDATA + 4096
    let RVA_DATA = RVA_RELOC + 4096
    let WSPTR_RVA = RVA_DATA + 1024
    let WSADATA_RVA = RVA_DATA + 1536
    let MEMFD_RVA = RVA_DATA + 2048
    let VKPTR_RVA = RVA_DATA + 2560
    let VKMOD_RVA = RVA_DATA + 2624
    let PTY_RVA = RVA_DATA + 3072
    let IDX_CACHE_RVA = RVA_DATA + 512
    let impRva = RVA_RDATA + impOff
    let emptyRva = RVA_RDATA + impOff + (nImp + 1) * 16 + 20
    let lcRva = RVA_RDATA + lcOff
    let iatRva = impRva + (nImp + 1) * 8
    let nlRva = RVA_RDATA + impOff + relNl
    let cmdPrefixRva = RVA_RDATA + impOff + relCmd
    let wsDllRva = RVA_RDATA + impOff + wsDllOff
    let wsStartupRva = RVA_RDATA + impOff + wsStartupOff
    let wsSocketRva = RVA_RDATA + impOff + wsSocketOff
    let wsConnectRva = RVA_RDATA + impOff + wsConnectOff
    let wsSendRva = RVA_RDATA + impOff + wsSendOff
    let wsRecvRva = RVA_RDATA + impOff + wsRecvOff
    let wsCloseRva = RVA_RDATA + impOff + wsCloseOff
    let wsBindRva = RVA_RDATA + impOff + wsBindOff
    let wsListenRva = RVA_RDATA + impOff + wsListenOff
    let wsAcceptRva = RVA_RDATA + impOff + wsAcceptOff
    let wsOptRva = RVA_RDATA + impOff + wsOptOff
    let wsIoctlRva = RVA_RDATA + impOff + wsIoctlOff
    let wsErrRva = RVA_RDATA + impOff + wsErrOff
    let vkDllRva = RVA_RDATA + impOff + vkDllOff
    let vkEnumVerRva = RVA_RDATA + impOff + vkEnumVerOff
    let vkCreateRva = RVA_RDATA + impOff + vkCreateOff
    let vkDestroyRva = RVA_RDATA + impOff + vkDestroyOff
    let vkEnumExtRva = RVA_RDATA + impOff + vkEnumExtOff
    let vkEnumPhysRva = RVA_RDATA + impOff + vkEnumPhysOff
    let vkGetPropsRva = RVA_RDATA + impOff + vkGetPropsOff
    let wsNamesCsv = (wsStartupRva + "") + "\n" + (wsSocketRva + "") + "\n" + (wsConnectRva + "") + "\n" + (wsSendRva + "") + "\n" + (wsRecvRva + "") + "\n" + (wsCloseRva + "") + "\n" + (wsBindRva + "") + "\n" + (wsListenRva + "") + "\n" + (wsAcceptRva + "") + "\n" + (wsOptRva + "") + "\n" + (wsIoctlRva + "") + "\n" + (wsErrRva + "")
    let opTopRva = RVA_DATA + OPTOP_OFF

    // Pass 2: emit code.
    let code = sbNew()
    let off = RVA_TEXT + STUB
    let curFName = ""
    let curDeclared = ""
    let frame = 0
    let curSlots = ""
    let strCursor = 0
    let fieldCursor = strBytes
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
            frame = localCount * 16
            code = sbAppend(code, e_subi(31, 31, 16) + e_str0(19, 31) + e_str8(30, 31, 1))
            if frame == 0 {
                code = sbAppend(code, e_subi(31, 31, 0) + e_addi(19, 31, 0))
            } else {
                let rem = frame
                while rem > 0 {
                    let chn = rem
                    if chn > 4080 { chn = 4080 }
                    code = sbAppend(code, e_subi(31, 31, chn))
                    rem = rem - chn
                }
                code = sbAppend(code, e_addi(19, 31, 0))
            }
            if isMain == "1" {
                code = sbAppend(code, e_loadAbs(9, off + 20, RVA_DATA) + e_str8(19, 9, 27))
            }
            let p = 0
            while p < argc {
                code = sbAppend(code, e_ldr0(0, 20) + e_addi(20, 20, 16) + e_strIdx(0, 19, argc - 1 - p))
                p = p + 1
            }
            let fch = (frame + 4079) / 4080
            if fch < 1 { fch = 1 }
            off = off + (4 + fch + 3 * argc) * 4
            if isMain == "1" { off = off + 12 }
        }
        if op == "PUSH" {
            if isStrPush(ln) == "1" {
                code = sbAppend(code, e_loadAbs(0, off, RVA_RDATA + strCursor) + c_push())
                strCursor = strCursor + toInt(spanEven(len(quoted(ln)) + 1))
                off = off + 16
            } else if indexOf(operand(ln), ".") >= 0 {
                let lit = operand(ln)
                let neg = 0  let p = 0
                if lit[0] == "-" { neg = 1  p = 1 }
                let m = 0  let frac = 0  let dotted = 0
                while p < len(lit) {
                    let ch = lit[p]
                    if ch == "." { dotted = 1 }
                    else { m = m * 10 + toInt(ch)  if dotted == 1 { frac = frac + 1 } }
                    p = p + 1
                }
                let scale = 1  let si = 0
                while si < frac { scale = scale * 10  si = si + 1 }
                code = sbAppend(code, c_load64(0, m) + e_scvtf(0, 0) + c_load64(0, scale) + e_scvtf(1, 0) + e_fdiv(0, 0, 1))
                if neg == 1 { code = sbAppend(code, e_fneg(0, 0)) } else { code = sbAppend(code, e_nop()) }
                code = sbAppend(code, e_bl(sFBox - (off + 48)) + c_push())
                off = off + 60
            } else {
                code = sbAppend(code, c_loadImmStr(operand(ln)) + c_push())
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
        if op == "ADD" { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sPlus - (off + 16)) + c_push())  off = off + 28 }
        if op == "CAT" { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sConcat - (off + 16)) + c_push())  off = off + 28 }
        if op == "SUB" { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_subr(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 60 }
        if op == "MUL" { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_mul(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())   off = off + 60 }
        if op == "DIV" { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_sdiv(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 60 }
        if op == "MOD" { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_sdiv(2, 10, 0) + e_msub(0, 2, 0, 10) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 64 }
        if op == "LT"  { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sCmp - (off + 16)) + e_cmpi0(0) + e_cset(0, 10) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 44 }
        if op == "GT"  { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sCmp - (off + 16)) + e_cmpi0(0) + e_cset(0, 13) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 44 }
        if op == "LTE" { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sCmp - (off + 16)) + e_cmpi0(0) + e_cset(0, 12) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 44 }
        if op == "GTE" { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sCmp - (off + 16)) + e_cmpi0(0) + e_cset(0, 11) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 44 }
        if op == "EQ"  { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sEq - (off + 16)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
        if op == "NEQ" { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sEq - (off + 16)) + e_cmpi0(0) + e_cset(0, 1) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 44 }
        if op == "NOT" { code = sbAppend(code, c_pop0() + e_bl(sIsTruthy - (off + 8)) + e_movz(1, 1) + e_eor(0, 0, 1) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
        if op == "NEG" {
            let kc = sbNew()
            kc = sbAppend(kc, c_pop0() + e_tst1(0) + e_beq(16))
            kc = sbAppend(kc, e_subr(0, 31, 0) + e_addi(0, 0, 2) + e_b(16))
            kc = sbAppend(kc, e_bl(sFLoad1 - (off + 28)) + e_fneg(0, 0) + e_bl(sFBox - (off + 36)))
            kc = sbAppend(kc, c_push())
            code = sbAppend(code, sbToString(kc))
            off = off + 48
        }
        if op == "INDEX" { code = sbAppend(code, c_pop0() + c_pop1() + e_movr(11, 1) + e_bl(sAtoi - (off + 20)) + e_movr(1, 11) + e_bl(sIndex - (off + 28)) + c_push())  off = off + 40 }
        if op == "STRUCTNEW" { code = sbAppend(code, e_movz(0, 0) + c_push())  off = off + 12 }
        if op == "SETFIELD" {
            code = sbAppend(code, e_ldr0(2, 20) + e_addi(20, 20, 16))
            code = sbAppend(code, e_ldr0(0, 20) + e_addi(20, 20, 16))
            code = sbAppend(code, e_loadAbs(1, off + 16, RVA_RDATA + fieldCursor))
            code = sbAppend(code, e_bl(sSetField - (off + 24)) + c_push())
            fieldCursor = fieldCursor + toInt(spanEven(len(operand(ln)) + 1))
            off = off + 36
        }
        if op == "GETFIELD" {
            code = sbAppend(code, e_ldr0(1, 20) + e_addi(20, 20, 16))
            code = sbAppend(code, e_loadAbs(0, off + 8, RVA_RDATA + fieldCursor))
            code = sbAppend(code, e_bl(sGetField - (off + 16)) + c_push())
            fieldCursor = fieldCursor + toInt(spanEven(len(operand(ln)) + 1))
            off = off + 28
        }
        if op == "POP" { code = sbAppend(code, e_addi(20, 20, 16))  off = off + 4 }
        if op == "JUMP" { code = sbAppend(code, e_b(toInt(labelAbsOffset(labelTab, curFName + ":" + operand(ln))) - off))  off = off + 4 }
        if op == "JUMPIFNOT" { code = sbAppend(code, c_pop0() + e_bl(sIsTruthy - (off + 8)) + e_cbz(0, toInt(labelAbsOffset(labelTab, curFName + ":" + operand(ln))) - (off + 12)))  off = off + 16 }
        if op == "JUMPIF" { code = sbAppend(code, c_pop0() + e_bl(sIsTruthy - (off + 8)) + e_cbnz(0, toInt(labelAbsOffset(labelTab, curFName + ":" + operand(ln))) - (off + 12)))  off = off + 16 }
        if op == "CALL" {
            let cn = headName(ln)
            if cn == "bitAnd" { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_and(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 60 }
            else if cn == "bitOr"  { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_orr(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 60 }
            else if cn == "bitXor" { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_eor(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 60 }
            else if cn == "bitNot" { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + e_orn(0, 31, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 32 }
            else if cn == "shl" { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_lslv(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 60 }
            else if cn == "shr" { code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_lsrv(0, 10, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 60 }
            else if cn == "hex" { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + e_bl(sHex - (off + 12)) + c_push())  off = off + 24 }
            else if cn == "rawAlloc" { code = sbAppend(code, c_pop0() + e_bl(sAlloc - (off + 8)) + c_push())  off = off + 20 }
            else if cn == "rawFree" { code = sbAppend(code, c_pop0() + c_push())  off = off + 16 }
            else if cn == "rawRealloc" { code = sbAppend(code, emitRawReallocInline(sAlloc, off))  off = off + 108 }
            else if cn == "rawReadQword" {
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0())
                kc = sbAppend(kc, e_tst1(0) + e_beq(8) + e_asrImm1(0, 0))
                kc = sbAppend(kc, c_pop1() + e_addr(0, 1, 0) + e_ldr0(0, 0))
                kc = sbAppend(kc, e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 52
            }
            else if cn == "rawWriteQword" {
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0() + e_movr(3, 0))
                kc = sbAppend(kc, e_tst1(0) + e_beq(8) + e_asrImm1(0, 0))
                kc = sbAppend(kc, c_pop1())
                kc = sbAppend(kc, e_tst1(1) + e_beq(8) + e_asrImm1(1, 1))
                kc = sbAppend(kc, e_ldr0(2, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_addr(2, 2, 1) + e_str0(0, 2))
                kc = sbAppend(kc, e_movr(0, 3) + c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 72
            }
            else if cn == "ptrEq" { code = sbAppend(code, c_pop0() + c_pop1() + e_cmp(0, 1) + e_cset(0, 1) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 40 }
            else if cn == "setenv" {
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0() + c_pop1())
                kc = sbAppend(kc, e_movr(2, 0) + e_movr(0, 1) + e_movr(1, 2))
                kc = sbAppend(kc, e_bl(tSetEnvironmentVariableA - (off + 28)))
                kc = sbAppend(kc, e_movz(9, 2) + e_cmp(0, 9) + e_bhs(8) + e_lsl1(0, 0) + e_orrImm1(0, 0))
                kc = sbAppend(kc, c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 60
            }
            else if cn == "structGet" {
                let kc = sbNew()
                kc = sbAppend(kc, e_ldr0(2, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_ldr0(1, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_ldr0(0, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_bl(sStructGet - (off + 24)) + c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 36
            }
            else if cn == "atomicInc" { code = sbAppend(code, c_pop0() + e_bl(sAtomicInc - (off + 8)) + c_push())  off = off + 20 }
            else if cn == "scThreadSpawn" { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sThreadSpawn - (off + 16)) + c_push())  off = off + 28 }
            else if cn == "scThreadJoin" { code = sbAppend(code, c_pop0() + e_bl(sThreadJoin - (off + 8)) + c_push())  off = off + 20 }
            else if cn == "repeat" { code = sbAppend(code, c_pop0() + c_pop1() + e_movr(11, 1) + e_bl(sAtoi - (off + 20)) + e_movr(1, 11) + e_bl(sRepeat - (off + 28)) + c_push())  off = off + 40 }
            else if cn == "ptrAdd" { code = sbAppend(code, c_pop0() + c_pop1() + e_movr(11, 1) + e_bl(sAtoi - (off + 20)) + e_movr(1, 11) + e_addr(0, 1, 0) + c_push())  off = off + 40 }
            else if cn == "ptrToInt" { code = sbAppend(code, c_pop0() + e_lsl1(0, 0) + e_orrImm1(0, 0) + e_bl(sStrInt - (off + 16)) + c_push())  off = off + 28 }
            else if cn == "loadLibrary" { code = sbAppend(code, c_pop0() + e_bl((RVA_TEXT + 164) - (off + 8)) + c_push())  off = off + 20 }
            else if cn == "getProcAddress" { code = sbAppend(code, c_pop0() + c_pop1() + e_movr(2, 0) + e_movr(0, 1) + e_movr(1, 2) + e_bl((RVA_TEXT + 176) - (off + 28)) + c_push())  off = off + 40 }
            else if cn == "callDll0" { code = sbAppend(code, e_ldr0(16, 20) + e_addi(20, 20, 16) + e_blr(16) + e_subi(20, 20, 16) + e_str0(0, 20))  off = off + 20 }
            else if cn == "callDll1" { code = sbAppend(code, e_ldr0(0, 20) + e_addi(20, 20, 16) + e_ldr0(16, 20) + e_addi(20, 20, 16) + e_blr(16) + e_subi(20, 20, 16) + e_str0(0, 20))  off = off + 28 }
            else if cn == "writeBytes" { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sWriteBytes - (off + 16)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
            else if cn == "vkEnumerateInstanceVersion" {
                let va = toInt(callArgc(ln))
                code = sbAppend(code, emitVkCall(va, vkEnumVerRva, VKPTR_RVA, off, sVkResolve))
                off = off + va * 20 + 80
            }
            else if cn == "vkCreateInstance" {
                let va = toInt(callArgc(ln))
                code = sbAppend(code, emitVkCall(va, vkCreateRva, VKPTR_RVA + 8, off, sVkResolve))
                off = off + va * 20 + 80
            }
            else if cn == "vkDestroyInstance" {
                let va = toInt(callArgc(ln))
                code = sbAppend(code, emitVkCall(va, vkDestroyRva, VKPTR_RVA + 16, off, sVkResolve))
                off = off + va * 20 + 80
            }
            else if cn == "vkEnumerateInstanceExtensionProperties" {
                let va = toInt(callArgc(ln))
                code = sbAppend(code, emitVkCall(va, vkEnumExtRva, VKPTR_RVA + 24, off, sVkResolve))
                off = off + va * 20 + 80
            }
            else if cn == "vkEnumeratePhysicalDevices" {
                let va = toInt(callArgc(ln))
                code = sbAppend(code, emitVkCall(va, vkEnumPhysRva, VKPTR_RVA + 32, off, sVkResolve))
                off = off + va * 20 + 80
            }
            else if cn == "vkGetPhysicalDeviceProperties" {
                let va = toInt(callArgc(ln))
                code = sbAppend(code, emitVkCall(va, vkGetPropsRva, VKPTR_RVA + 40, off, sVkResolve))
                off = off + va * 20 + 80
            }
            else if cn == "CreateDirectoryA" {
                // Route through sMkDirA: lpSecurityAttributes must be a real
                // NULL, not the literal "0" string the stdlib passes. Stack:
                // [path] at argc==1 or [path, sa(top)] at argc==2 — pop the
                // top as the path, discard the rest. NB: declare argc HERE —
                // the branch previously read the outer (stale) variable.
                let argc = toInt(callArgc(ln))
                let kc = sbNew()
                if argc == 2 {
                    kc = sbAppend(kc, e_ldrIdx(1, 20, 0) + e_addi(20, 20, 16))
                }
                kc = sbAppend(kc, e_ldrIdx(0, 20, 0) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_bl(sMkDirA - (off + argc * 8)))
                kc = sbAppend(kc, e_subi(20, 20, 16) + e_str0(0, 20))
                code = sbAppend(code, sbToString(kc))
                off = off + argc * 8 + 12
            }
            else if indexOf("\n" + impNameList + "\n", "\n" + cn + "\n") >= 0 {
                // Win32 call: last pushed arg is last parameter. Args 0-7 go in
                // x0-x7; args 8+ go on the stack at [sp+0], [sp+8], ... (Windows
                // ARM64 has no home space). Stack is 16-byte aligned.
                let argc = toInt(callArgc(ln))
                let nstack = argc - 8
                if nstack < 0 { nstack = 0 }
                let impIdx = 0
                let kk = 0
                while kk < nImp {
                    if getLine(impNameList, kk) == cn { impIdx = kk }
                    kk = kk + 1
                }
                let kc = sbNew()
                let ia = win32IntArgs(cn)
                if ia != "" {
                    let aj = 0
                    while aj < argc {
                        if indexOf("\n" + ia + "\n", "\n" + (aj + "") + "\n") >= 0 {
                            let slot = argc - 1 - aj
                            kc = sbAppend(kc, e_ldrIdx(0, 20, slot))
                            kc = sbAppend(kc, e_bl(sWinArg - (off + len(sbToString(kc)) / 3)))
                            kc = sbAppend(kc, e_strIdx(0, 20, slot))
                        }
                        aj = aj + 1
                    }
                }
                let stkBytes = 0
                if nstack > 0 {
                    stkBytes = nstack * 8
                    if stkBytes % 16 > 0 { stkBytes = stkBytes + (16 - stkBytes % 16) }
                    kc = sbAppend(kc, e_subi(31, 31, stkBytes))
                    let si = argc - 1
                    while si >= 8 {
                        kc = sbAppend(kc, e_ldr0(16, 20) + e_addi(20, 20, 16) + e_str8(16, 31, si - 8))
                        si = si - 1
                    }
                }
                let ai = argc - 1
                if ai > 7 { ai = 7 }
                while ai >= 0 {
                    kc = sbAppend(kc, e_ldr0(ai, 20) + e_addi(20, 20, 16))
                    ai = ai - 1
                }
                kc = sbAppend(kc, e_bl((RVA_TEXT + 80 + impIdx * 12) - (off + len(sbToString(kc)) / 3)))
                if stkBytes > 0 { kc = sbAppend(kc, e_addi(31, 31, stkBytes)) }
                if cn == "GetFileAttributesA" {
                    kc = sbAppend(kc, e_lsl1(0, 0) + e_orrImm1(0, 0))
                    kc = sbAppend(kc, e_bl(sStrInt - (off + len(sbToString(kc)) / 3)))
                } else if win32RawReturn(cn) == "0" {
                    kc = sbAppend(kc, e_lsl1(0, 0) + e_orrImm1(0, 0))
                }
                kc = sbAppend(kc, e_subi(20, 20, 16) + e_str0(0, 20))
                code = sbAppend(code, sbToString(kc))
                let extra = 0
                if nstack > 0 { extra = 8 + nstack * 4 }
                let conv = 0
                if ia != "" { conv = lineCount(ia) * 12 }
                let res = 20
                if cn == "GetFileAttributesA" { res = 24 } else { if win32RawReturn(cn) == "1" { res = 12 } }
                off = off + argc * 8 + res + conv + extra
            }
            else if tabHas(funcTab, cn) == "0" {
                if tabHas(curSlots, cn) == "0" { printErr("windows_arm64: CALL to unknown function (M1): " + cn + "\n")  exit(1) }
                // Indirect closure call: f is an env struct; insert it under the
                // args, then call its __fp__ entry (head entry) with env+args.
                let argc = toInt(callArgc(ln))
                let envSlot = toInt(tabLookup(curSlots, cn))
                let kc = sbNew()
                kc = sbAppend(kc, e_subi(20, 20, 16))
                if argc > 0 {
                    kc = sbAppend(kc, e_movr(10, 20) + e_movz(11, argc))
                    kc = sbAppend(kc, e_ldr8(12, 10, 2) + e_str0(12, 10) + e_addi(10, 10, 16) + e_subi(11, 11, 1) + e_cbnz(11, 0 - 16))
                }
                kc = sbAppend(kc, e_ldrIdx(16, 19, envSlot) + e_str8(16, 20, argc * 2) + e_ldr8(16, 16, 1) + e_blr(16))
                code = sbAppend(code, sbToString(kc))
                if argc == 0 { off = off + 20 }
                else { off = off + 48 }
            }
            else {
                code = sbAppend(code, e_bl(toInt(funcVaddrOf(funcTab, cn)) - off))  off = off + 4
            }
        }
        if op == "BUILTIN" {
            let b = operand(ln)
            if startsWith(b, "strReverse") { code = sbAppend(code, c_pop0() + e_bl(sReverse - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "padLeft") {
                let kc = sbNew()
                kc = sbAppend(kc, e_ldr0(2, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_ldr0(1, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_movr(12, 2) + e_movr(0, 1))
                kc = sbAppend(kc, e_bl(sAtoi - (off + 24)))
                kc = sbAppend(kc, e_movr(1, 0) + e_movr(2, 12))
                kc = sbAppend(kc, e_ldr0(0, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_tst1(0) + e_beq(24))
                kc = sbAppend(kc, e_movr(11, 1) + e_movr(12, 2))
                kc = sbAppend(kc, e_bl(sStrInt - (off + 60)))
                kc = sbAppend(kc, e_movr(1, 11) + e_movr(2, 12))
                kc = sbAppend(kc, e_bl(sPadLeft - (off + 72)) + c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 84
            }
            if startsWith(b, "padRight") {
                let kc = sbNew()
                kc = sbAppend(kc, e_ldr0(2, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_ldr0(1, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_movr(12, 2) + e_movr(0, 1))
                kc = sbAppend(kc, e_bl(sAtoi - (off + 24)))
                kc = sbAppend(kc, e_movr(1, 0) + e_movr(2, 12))
                kc = sbAppend(kc, e_ldr0(0, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_tst1(0) + e_beq(24))
                kc = sbAppend(kc, e_movr(11, 1) + e_movr(12, 2))
                kc = sbAppend(kc, e_bl(sStrInt - (off + 60)))
                kc = sbAppend(kc, e_movr(1, 11) + e_movr(2, 12))
                kc = sbAppend(kc, e_bl(sPadRight - (off + 72)) + c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 84
            }
            if startsWith(b, "handleOut") { code = sbAppend(code, e_movz(0, 8) + e_bl(sAlloc - (off + 4)) + c_push())  off = off + 16 }
            if startsWith(b, "handleGet") { code = sbAppend(code, c_pop0() + e_ldr0(0, 0) + c_push())  off = off + 20 }
            if startsWith(b, "handleInt") { code = sbAppend(code, c_pop0() + e_lsl1(0, 0) + e_orrImm1(0, 0) + e_bl(sStrInt - (off + 16)) + c_push())  off = off + 28 }
            if startsWith(b, "toHandle") { code = sbAppend(code, c_pop0() + e_bl(sWinArg - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "ptrDeref") { code = sbAppend(code, c_pop0() + e_ldr0(0, 0) + c_push())  off = off + 20 }
            if startsWith(b, "ptrIndex") { code = sbAppend(code, c_pop0() + c_pop1() + e_movr(11, 1) + e_bl(sAtoi - (off + 20)) + e_movr(1, 11) + e_movz(2, 3) + e_lslv(0, 0, 2) + e_addr(0, 1, 0) + c_push())  off = off + 48 }
            if startsWith(b, "gcCheckpoint") { code = sbAppend(code, e_loadAbs(10, off, RVA_DATA) + e_ldr8(0, 10, 5) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "gcRestore") { code = sbAppend(code, c_pop0() + e_asrImm1(0, 0) + e_loadAbs(9, off + 12, RVA_DATA) + e_str8(0, 9, 5) + e_movz(0, 1) + c_push())  off = off + 36 }
            if startsWith(b, "gcReset") { code = sbAppend(code, e_movz(0, 1) + c_push())  off = off + 12 }
            if startsWith(b, "gcSlabCount") { code = sbAppend(code, e_movz(0, 1) + c_push())  off = off + 12 }
            if startsWith(b, "gcSlabBytes") { code = sbAppend(code, e_movz(0, 1) + c_push())  off = off + 12 }
            if startsWith(b, "random") { code = sbAppend(code, c_pop0() + e_asrImm1(0, 0) + e_bl(sRandom - (off + 12)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 32 }
            if startsWith(b, "timestamp") { code = sbAppend(code, e_bl(sTimestamp - off) + c_push())  off = off + 12 }
            if startsWith(b, "sleepUs") { code = sbAppend(code, c_pop0() + e_asrImm1(0, 0) + e_addi(20, 20, 16) + e_bl(sSleepUs - (off + 16)) + e_movz(0, 1) + c_push())  off = off + 32 }
            if startsWith(b, "shellRun") { code = sbAppend(code, c_pop0() + e_bl(sShellRun - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "sockMake") { code = sbAppend(code, emitCallArgs(0, sSockMake, off))  off = off + 12 }
            if startsWith(b, "sockBind") { code = sbAppend(code, emitCallArgs(3, sSockBind, off))  off = off + 36 }
            if startsWith(b, "sockListen") { code = sbAppend(code, emitCallArgs(2, sSockListen, off))  off = off + 28 }
            if startsWith(b, "sockAccept") { code = sbAppend(code, emitCallArgs(1, sSockAccept, off))  off = off + 20 }
            if startsWith(b, "sockRecvStr") { code = sbAppend(code, emitCallArgs(1, sSockRecvStr, off))  off = off + 20 }
            if startsWith(b, "sockRecvFd") { code = sbAppend(code, emitCallArgs(4, sSockRecvFd, off))  off = off + 44 }
            if startsWith(b, "sockRecv ") { code = sbAppend(code, emitCallArgs(3, sSockRecv, off))  off = off + 36 }
            if startsWith(b, "sockSendFd") { code = sbAppend(code, emitCallArgs(4, sSockSendFd, off))  off = off + 44 }
            if startsWith(b, "sockSend ") { code = sbAppend(code, emitCallArgs(3, sSockSend, off))  off = off + 36 }
            if startsWith(b, "sockClose") { code = sbAppend(code, emitCallArgs(1, sSockClose, off))  off = off + 20 }
            if startsWith(b, "sockConnect") { code = sbAppend(code, emitCallArgs(7, sSockConnect, off))  off = off + 68 }
            if startsWith(b, "unixConnect") { code = sbAppend(code, emitCallArgs(1, sUnixConnect, off))  off = off + 20 }
            if startsWith(b, "fdReadN") { code = sbAppend(code, emitCallArgs(3, sFdReadN, off))  off = off + 36 }
            if startsWith(b, "fdRead ") { code = sbAppend(code, emitCallArgs(2, sFdRead, off))  off = off + 28 }
            if startsWith(b, "fdWrite") { code = sbAppend(code, emitCallArgs(3, sFdWrite, off))  off = off + 36 }
            if startsWith(b, "fdClose") { code = sbAppend(code, emitCallArgs(1, sFdClose, off))  off = off + 20 }
            if startsWith(b, "fdSetNonblock") { code = sbAppend(code, emitCallArgs(1, sFdSetNonblock, off))  off = off + 20 }
            if startsWith(b, "memfdCreate") { code = sbAppend(code, emitCallArgs(1, sMemfdCreate, off))  off = off + 20 }
            if startsWith(b, "mmapShared") { code = sbAppend(code, emitCallArgs(2, sMmapShared, off))  off = off + 28 }
            if startsWith(b, "ptyMaster") { code = sbAppend(code, emitCallArgs(1, sPtyMaster, off))  off = off + 20 }
            if startsWith(b, "ptySlaveName") { code = sbAppend(code, emitCallArgs(1, sPtySlaveName, off))  off = off + 20 }
            if startsWith(b, "ptySetSize") { code = sbAppend(code, emitCallArgs(3, sPtySetSize, off))  off = off + 36 }
            if startsWith(b, "ioctl") { code = sbAppend(code, emitCallArgs(3, sPtyIoctl, off))  off = off + 36 }
            if startsWith(b, "ptyForkExec") { code = sbAppend(code, emitCallArgs(2, sPtyForkExec, off))  off = off + 28 }
            if startsWith(b, "waitChild") { code = sbAppend(code, emitCallArgs(1, sWaitChild, off))  off = off + 20 }
            if startsWith(b, "procAlive") { code = sbAppend(code, emitCallArgs(1, sProcAlive, off))  off = off + 20 }
            if startsWith(b, "exit") { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + e_bl((RVA_TEXT + 80) - (off + 12)))  off = off + 16 }
            if startsWith(b, "bufNew ") { code = sbAppend(code, c_pop0() + e_asrImm1(0, 0) + e_bl(sAlloc - (off + 12)) + c_push())  off = off + 24 }
            if startsWith(b, "bufSetQwordAt ") {
                code = sbAppend(code, e_ldr0(2, 20) + e_addi(20, 20, 16) + e_ldr0(1, 20) + e_addi(20, 20, 16) + e_ldr0(0, 20) + e_addi(20, 20, 16) + e_asrImm1(1, 1))
                code = sbAppend(code, e_addr(0, 0, 1) + e_str0(2, 0) + e_movr(0, 2) + c_push())
                off = off + 48
            }
            if startsWith(b, "bufGetQwordAt ") { code = sbAppend(code, c_pop0() + c_pop1() + e_asrImm1(0, 0) + e_addr(0, 1, 0) + e_ldr0(0, 0) + c_push())  off = off + 36 }
            if startsWith(b, "bufSetByte ") { code = sbAppend(code, e_ldr0(2, 20) + e_addi(20, 20, 16) + e_ldr0(1, 20) + e_addi(20, 20, 16) + e_ldr0(0, 20) + e_addi(20, 20, 16) + e_asrImm1(1, 1) + e_asrImm1(3, 2) + e_strbR(3, 0, 1) + c_push())  off = off + 44 }
            if startsWith(b, "bufGetByte ") { code = sbAppend(code, c_pop0() + c_pop1() + e_asrImm1(0, 0) + e_ldrbO(0, 1, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 40 }
            if startsWith(b, "bufStr ") { code = sbAppend(code, c_pop0() + c_push())  off = off + 16 }
            if startsWith(b, "bufSetWordAt ") { code = sbAppend(code, e_ldr0(2, 20) + e_addi(20, 20, 16) + e_ldr0(1, 20) + e_addi(20, 20, 16) + e_ldr0(0, 20) + e_addi(20, 20, 16) + e_asrImm1(1, 1) + e_asrImm1(3, 2) + e_strhR(3, 0, 1) + c_push())  off = off + 44 }
            if startsWith(b, "bufGetWordAt ") { code = sbAppend(code, c_pop0() + c_pop1() + e_asrImm1(0, 0) + e_ldrhO(0, 1, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 40 }
            if startsWith(b, "bufGetWordAtBE ") { code = sbAppend(code, c_pop0() + c_pop1() + e_asrImm1(0, 0) + e_ldrhO(0, 1, 0) + e_rev16(0, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 44 }
            if startsWith(b, "bufSetDwordAt ") { code = sbAppend(code, e_ldr0(2, 20) + e_addi(20, 20, 16) + e_ldr0(1, 20) + e_addi(20, 20, 16) + e_ldr0(0, 20) + e_addi(20, 20, 16) + e_asrImm1(1, 1) + e_asrImm1(3, 2) + e_addr(0, 0, 1) + e_strw0(3, 0) + c_push())  off = off + 48 }
            if startsWith(b, "bufGetDwordAt ") { code = sbAppend(code, c_pop0() + c_pop1() + e_asrImm1(0, 0) + e_ldrwO(0, 1, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 40 }
            if startsWith(b, "bufGetDwordAtBE ") { code = sbAppend(code, c_pop0() + c_pop1() + e_asrImm1(0, 0) + e_ldrwO(0, 1, 0) + e_rev32(0, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 44 }
            if startsWith(b, "isDigit") { code = sbAppend(code, c_pop0() + e_ldrb0(1, 0) + e_subi(1, 1, 48) + e_movz(2, 10) + e_cmp(1, 2) + e_cset(0, 2) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 44 }
            if startsWith(b, "ptrToInt") { code = sbAppend(code, c_pop0() + e_lsl1(0, 0) + e_orrImm1(0, 0) + e_bl(sStrInt - (off + 16)) + c_push())  off = off + 28 }
            if startsWith(b, "gcMark") { code = sbAppend(code, e_movz(0, 1) + c_push())  off = off + 12 }
            if startsWith(b, "gcSweep") { code = sbAppend(code, e_movz(0, 1) + c_push())  off = off + 12 }
            if startsWith(b, "intToPtr") { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "callPtr") {
                let csp = toInt(indexOf(b, " "))
                let cargc = toInt(substring(b, csp + 1, len(b)))
                let kc = sbNew()
                kc = sbAppend(kc, e_addi(17, 20, (cargc - 1) * 16))
                kc = sbAppend(kc, e_ldr0(16, 17) + e_blr(16))
                // callee (argc-1 params) left its result at [x20]; move it up one
                // slot so it sits directly under the pending values.
                kc = sbAppend(kc, e_ldr0(0, 20) + e_addi(20, 20, 16) + e_str0(0, 20))
                code = sbAppend(code, sbToString(kc))
                off = off + 24
            }
            if startsWith(b, "gcShadowCount") { code = sbAppend(code, e_loadAbs(10, off, RVA_DATA) + e_ldr8(0, 10, 5) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "gcShadowPush") { code = sbAppend(code, c_pop0() + e_loadAbs(9, off + 8, RVA_DATA) + e_ldr8(10, 9, 5) + e_addi(10, 10, 1) + e_str8(10, 9, 5) + c_push())  off = off + 36 }
            if startsWith(b, "gcShadowPop") { code = sbAppend(code, c_pop0() + e_asrImm1(0, 0) + e_loadAbs(9, off + 12, RVA_DATA) + e_ldr8(10, 9, 5) + e_subr(10, 10, 0) + e_str8(10, 9, 5) + c_push())  off = off + 40 }
            if startsWith(b, "fadd") || startsWith(b, "fsub") || startsWith(b, "fmul") || startsWith(b, "fdiv") {
                code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sFLoad1 - (off + 16)) + e_bl(sFLoad2 - (off + 20)))
                if startsWith(b, "fadd") { code = sbAppend(code, e_fadd(0, 0, 1)) }
                else if startsWith(b, "fsub") { code = sbAppend(code, e_fsub(0, 0, 1)) }
                else if startsWith(b, "fmul") { code = sbAppend(code, e_fmul(0, 0, 1)) }
                else { code = sbAppend(code, e_fdiv(0, 0, 1)) }
                code = sbAppend(code, e_bl(sFBox - (off + 28)) + c_push())
                off = off + 40
            }
            if startsWith(b, "feq") || startsWith(b, "flt") || startsWith(b, "fgt") {
                code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sFLoad1 - (off + 16)) + e_bl(sFLoad2 - (off + 20)) + e_fcmp(0, 1))
                code = sbAppend(code, e_cset(2, 6))
                if startsWith(b, "flt") { code = sbAppend(code, e_cset(0, 10)) }
                else if startsWith(b, "fgt") { code = sbAppend(code, e_cset(0, 13)) }
                else { code = sbAppend(code, e_cset(0, 1)) }
                code = sbAppend(code, e_and(0, 0, 2) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())
                off = off + 56
            }
            if startsWith(b, "fsqrt") || startsWith(b, "ffloor") || startsWith(b, "fceil") {
                code = sbAppend(code, c_pop0() + e_bl(sFLoad1 - (off + 8)))
                if startsWith(b, "fsqrt") { code = sbAppend(code, e_fsqrt(0, 0)) }
                else if startsWith(b, "ffloor") { code = sbAppend(code, e_frintm(0, 0)) }
                else { code = sbAppend(code, e_frintp(0, 0)) }
                code = sbAppend(code, e_bl(sFBox - (off + 16)) + c_push())
                off = off + 28
            }
            if startsWith(b, "pow") {
                // stack: [base, exp(top)]. Coerce both via sAtoi; after coerce2
                // x10=base raw, x0=exp raw -> x1=base, bl sPow; tag; push. 64 bytes.
                code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_movr(1, 10) + e_bl(sPow - (off + 44)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())
                off = off + 64
            }
            if startsWith(b, "intToFloat") { code = sbAppend(code, c_pop0() + e_asrImm1(0, 0) + e_scvtf(0, 0) + e_bl(sFBox - (off + 16)) + c_push())  off = off + 28 }
            if startsWith(b, "floatToInt") { code = sbAppend(code, c_pop0() + e_bl(sFLoad1 - (off + 8)) + e_fcvtzs(0, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 32 }
            if startsWith(b, "fformat") { code = sbAppend(code, c_pop1() + c_pop0() + e_bl(sFFormat - (off + 16)) + c_push())  off = off + 28 }
            if startsWith(b, "length") { code = sbAppend(code, c_pop0() + e_bl(sCount - (off + 8)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "len ") {
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0())
                kc = sbAppend(kc, e_tst1(0) + e_beq(8))
                kc = sbAppend(kc, e_bl(sStrInt - (off + 16)))
                kc = sbAppend(kc, e_movz(1, 0))
                kc = sbAppend(kc, e_ldrbO(2, 0, 1))
                kc = sbAppend(kc, e_cbz(2, 12))
                kc = sbAppend(kc, e_addi(1, 1, 1))
                kc = sbAppend(kc, e_b(0 - 12))
                kc = sbAppend(kc, e_movr(0, 1))
                kc = sbAppend(kc, e_lsl1(0, 0) + e_orrImm1(0, 0))
                kc = sbAppend(kc, c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 60
            }
            if startsWith(b, "toStr") || startsWith(b, "kr_str") {
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0())
                kc = sbAppend(kc, e_tst1(0))
                kc = sbAppend(kc, e_beq(8))
                kc = sbAppend(kc, e_bl(sStrInt - (off + 16)))
                kc = sbAppend(kc, c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 28
            }
            if startsWith(b, "toInt") {
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0())
                kc = sbAppend(kc, e_bl(sAtoi - (off + 8)))
                kc = sbAppend(kc, e_lsl1(0, 0) + e_orrImm1(0, 0))
                kc = sbAppend(kc, c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 28
            }
            if startsWith(b, "fromCharCode") {
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0())
                kc = sbAppend(kc, e_bl(sAtoi - (off + 8)))
                kc = sbAppend(kc, e_movr(10, 0))
                kc = sbAppend(kc, e_movz(0, 2))
                kc = sbAppend(kc, e_bl(sAlloc - (off + 20)))
                kc = sbAppend(kc, e_strb(10, 0))
                kc = sbAppend(kc, e_strbO(31, 0, 1))
                kc = sbAppend(kc, c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 40
            }
            if startsWith(b, "isTruthy") { code = sbAppend(code, c_pop0() + e_bl(sIsTruthy - (off + 8)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "charCode") { code = sbAppend(code, c_pop0() + e_ldrb0(0, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "charAt") { code = sbAppend(code, c_pop0() + c_pop1() + e_movr(11, 1) + e_bl(sAtoi - (off + 20)) + e_movr(1, 11) + e_bl(sIndex - (off + 28)) + c_push())  off = off + 40 }
            if startsWith(b, "substring") {
                let kc = sbNew()
                kc = sbAppend(kc, e_ldr0(2, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_ldr0(1, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_ldr0(0, 20) + e_addi(20, 20, 16))
                kc = sbAppend(kc, e_movr(10, 0) + e_movr(11, 1) + e_movr(12, 2))
                kc = sbAppend(kc, e_movr(0, 1) + e_bl(sAtoi - (off + 40)))
                kc = sbAppend(kc, e_movr(13, 0) + e_movr(0, 12))
                kc = sbAppend(kc, e_bl(sAtoi - (off + 52)) + e_movr(2, 0))
                kc = sbAppend(kc, e_movr(1, 13) + e_movr(0, 10) + e_bl(sSubstr - (off + 68)))
                kc = sbAppend(kc, c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 80
            }
            if startsWith(b, "trim") { code = sbAppend(code, c_pop0() + e_bl(sTrim - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "startsWith") { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sStartsWith - (off + 16)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
            if startsWith(b, "endsWith")   { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sEndsWith - (off + 16)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
            if startsWith(b, "repeat")     { code = sbAppend(code, c_pop0() + c_pop1() + e_movr(11, 1) + e_bl(sAtoi - (off + 20)) + e_movr(1, 11) + e_bl(sRepeat - (off + 28)) + c_push())  off = off + 40 }
            if startsWith(b, "contains")   { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sContains - (off + 16)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
            if startsWith(b, "indexOf")    { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sIndexOf - (off + 16)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
            if startsWith(b, "toUpper") { code = sbAppend(code, c_pop0() + e_bl(sToUpper - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "toLower") { code = sbAppend(code, c_pop0() + e_bl(sToLower - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "reverse") { code = sbAppend(code, c_pop0() + e_bl(sReverse - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "count")      { code = sbAppend(code, c_pop0() + e_bl(sCount - (off + 8)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "split")      { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + c_pop1() + e_bl(sSplit - (off + 20)) + c_push())  off = off + 32 }
            if startsWith(b, "lineCount")  { code = sbAppend(code, c_pop0() + e_bl(sLinecount - (off + 8)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "getLine")    { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + c_pop1() + e_bl(sGetline - (off + 20)) + c_push())  off = off + 32 }
            if startsWith(b, "sbNew")      { code = sbAppend(code, e_bl(sSbNew - off) + c_push())  off = off + 12 }
            if startsWith(b, "sbAppend")   { code = sbAppend(code, c_pop0() + c_pop1() + e_tst1(0) + e_beq(16) + e_movr(11, 1) + e_bl(sStrInt - (off + 28)) + e_movr(1, 11) + e_bl(sSbAppend - (off + 36)) + c_push())  off = off + 48 }
            if startsWith(b, "sbToString") { code = sbAppend(code, c_pop0() + e_bl(sSbToString - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "printErr")   { code = sbAppend(code, c_pop0() + e_bl(sPrintErr - (off + 8)) + e_movz(0, 3) + c_push())  off = off + 24 }
            if startsWith(b, "replace")    { code = sbAppend(code, e_ldr0(2, 20) + e_addi(20, 20, 16) + e_ldr0(1, 20) + e_addi(20, 20, 16) + e_ldr0(0, 20) + e_addi(20, 20, 16) + e_bl(sReplace - (off + 24)) + c_push())  off = off + 36 }
            if startsWith(b, "argCount") { code = sbAppend(code, e_bl(sArgCount - off) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 20 }
            if startsWith(b, "arg") && !startsWith(b, "argCount") { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + e_bl(sArg - (off + 12)) + c_push())  off = off + 24 }
            if startsWith(b, "readFile")   { code = sbAppend(code, c_pop0() + e_bl(sReadFile - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "writeFile")  { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sWriteFile - (off + 16)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
            if startsWith(b, "kp") {
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0())
                kc = sbAppend(kc, e_bl(sKpDisp - (off + 8)))
                kc = sbAppend(kc, e_movz(0, 3))
                kc = sbAppend(kc, c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 24
            }
            if startsWith(b, "gcCollect")    { code = sbAppend(code, e_bl((gcRva + 436) - off) + e_movz(0, 3) + c_push())  off = off + 16 }
            if startsWith(b, "gcAllocCount") { code = sbAppend(code, e_loadAbs(11, off, RVA_DATA) + e_ldr8(0, 11, 1) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "gcAllocated")  { code = sbAppend(code, e_loadAbs(11, off, RVA_DATA) + e_ldr8(0, 11, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "gcLimit")      { code = sbAppend(code, e_loadAbs(11, off, RVA_DATA) + e_ldr8(0, 11, 6) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "gcSetLimit")   { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + e_loadAbs(10, off + 12, RVA_DATA) + e_str8(0, 10, 6) + e_movz(0, 3) + c_push())  off = off + 36 }
            if startsWith(b, "gcSetThreshold") { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + e_loadAbs(10, off + 12, RVA_DATA) + e_str8(0, 10, 6) + e_movz(0, 3) + c_push())  off = off + 36 }
            if startsWith(b, "exec") { code = sbAppend(code, c_pop0() + e_bl(sExec - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "readLine") { code = sbAppend(code, c_pop0() + e_bl(sReadLine - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "gcFreelistCount") { code = sbAppend(code, e_loadAbs(10, off, RVA_DATA) + e_ldr8(1, 10, 4) + e_movz(0, 0) + e_cbz(1, 16) + e_addi(0, 0, 1) + e_ldr0(1, 1) + e_b(0 - 12) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 48 }
            if startsWith(b, "gcWalkAllocs") { code = sbAppend(code, e_loadAbs(10, off, RVA_DATA) + e_ldr8(0, 10, 16) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "pause") { code = sbAppend(code, e_yield() + e_movz(0, 1) + c_push())  off = off + 16 }
            if startsWith(b, "mfence") { code = sbAppend(code, e_dmbIsh() + e_dsbIsh() + e_movz(0, 1) + c_push())  off = off + 20 }
            if startsWith(b, "lfence") { code = sbAppend(code, e_dmbIshld() + e_dsbIsh() + e_movz(0, 1) + c_push())  off = off + 20 }
            if startsWith(b, "sfence") { code = sbAppend(code, e_dmbIshst() + e_dsbIsh() + e_movz(0, 1) + c_push())  off = off + 20 }
            if startsWith(b, "rdtsc")        { code = sbAppend(code, wordHL(54587, 57408) + e_movz(1, 34) + e_lslv(0, 0, 1) + e_lsrv(0, 0, 1) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 32 }
            if startsWith(b, "structNew 1") { code = sbAppend(code, c_pop0() + e_movz(0, 640) + e_bl(sAlloc - (off + 12)) + c_push())  off = off + 24 }
            if startsWith(b, "structNew 0") { code = sbAppend(code, e_movz(0, 0) + c_push())  off = off + 12 }
            if startsWith(b, "envNew")     { code = sbAppend(code, e_movz(0, 0) + c_push())  off = off + 12 }
            if startsWith(b, "setField")   { code = sbAppend(code, e_ldr0(2, 20) + e_addi(20, 20, 16) + e_ldr0(1, 20) + e_addi(20, 20, 16) + e_ldr0(0, 20) + e_addi(20, 20, 16) + e_bl(sSetField - (off + 24)) + c_push())  off = off + 36 }
            if startsWith(b, "envSet")     { code = sbAppend(code, e_ldr0(2, 20) + e_addi(20, 20, 16) + e_ldr0(1, 20) + e_addi(20, 20, 16) + e_ldr0(0, 20) + e_addi(20, 20, 16) + e_bl(sSetField - (off + 24)) + c_push())  off = off + 36 }
            if startsWith(b, "getField")   { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sGetField - (off + 16)) + c_push())  off = off + 28 }
            if startsWith(b, "envGet")     { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sGetField - (off + 16)) + c_push())  off = off + 28 }
            if startsWith(b, "hasField")   { code = sbAppend(code, c_pop0() + c_pop1() + e_bl(sHasField - (off + 16)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 36 }
            if startsWith(b, "structFields") { code = sbAppend(code, c_pop0() + e_bl(sStructFields - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "isSpace") { code = sbAppend(code, c_pop0() + e_ldrb0(1, 0) + e_subi(2, 1, 9) + e_movz(3, 4) + e_cmp(2, 3) + e_cset(2, 8) + e_movz(4, 32) + e_cmp(1, 4) + e_cset(0, 1) + e_orr(0, 0, 2) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 60 }
            if startsWith(b, "bufGetQword ") { code = sbAppend(code, c_pop1() + e_movz(0, 0) + e_ldr0(0, 1) + c_push())  off = off + 24 }
            if startsWith(b, "min ") || startsWith(b, "max ") {
                // stack [a, b(top)]; coerce both via sAtoi (x10=a raw, x0=b raw);
                // e_csel picks rn when cc is true: min a<b?a:b, max a>b?a:b. 64 bytes.
                code = sbAppend(code, c_pop1() + c_pop0() + emitCoerce2(sAtoi, off + 16) + e_cmp(10, 0))
                if startsWith(b, "min ") { code = sbAppend(code, e_csel(0, 10, 0, 11)) }
                else { code = sbAppend(code, e_csel(0, 10, 0, 12)) }
                code = sbAppend(code, e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())
                off = off + 64
            }
            if startsWith(b, "range ") {
                // stack [start, end(top)]; coerce both via sAtoi; sRange(x1=start, x0=end). 60 bytes.
                code = sbAppend(code, c_pop0() + c_pop1() + emitCoerce2(sAtoi, off + 16) + e_movr(1, 0) + e_movr(0, 10) + e_bl(sRange - (off + 48)) + c_push())
                off = off + 60
            }
            if startsWith(b, "parseInt") { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 28 }
            if startsWith(b, "fround") {
                code = sbAppend(code, c_pop0() + e_bl(sFLoad1 - (off + 8)))
                code = sbAppend(code, e_fcmp0(0) + e_cset(6, 5) + e_fabs(0, 0))
                code = sbAppend(code, e_movz(1, 1) + e_scvtf(1, 1) + e_movz(2, 2))
                code = sbAppend(code, e_scvtf(2, 2) + e_fdiv(1, 1, 2))
                code = sbAppend(code, e_fadd(0, 0, 1) + e_frintm(0, 0))
                code = sbAppend(code, e_cbz(6, 8) + e_fneg(0, 0))
                code = sbAppend(code, e_bl(sFBox - (off + 60)) + c_push())
                off = off + 72
            }
            if startsWith(b, "bufGetDword ") { code = sbAppend(code, c_pop1() + e_movz(0, 0) + e_ldrwO(0, 1, 31) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 32 }
            if startsWith(b, "bufGetWord ") { code = sbAppend(code, c_pop1() + e_movz(0, 0) + e_ldrhO(0, 1, 31) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 32 }
            if startsWith(b, "bufSetDword ") { code = sbAppend(code, c_pop0() + c_pop1() + e_asrImm1(0, 0) + e_strw0(0, 1) + e_movr(0, 1) + c_push())  off = off + 36 }
            if startsWith(b, "bufSetWord ") { code = sbAppend(code, c_pop0() + c_pop1() + e_asrImm1(0, 0) + e_strhR(0, 1, 31) + e_movr(0, 1) + c_push())  off = off + 36 }
            if startsWith(b, "abs") { code = sbAppend(code, c_pop0() + e_bl(sAtoi - (off + 8)) + e_cmpi0(0) + e_bge(8) + e_subr(0, 31, 0) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())  off = off + 40 }
            if startsWith(b, "environ") {
                // GetEnvironmentVariableA(name, alloc(4096), 4096); "" if unset.
                // The buffer lives in callee-saved x25 across the API call.
                code = sbAppend(code, c_pop0() + e_movr(12, 0) + e_movz(0, 4096) + e_bl(sAlloc - (off + 16)))
                code = sbAppend(code, e_movr(25, 0) + e_movr(1, 25) + e_movr(0, 12) + e_movz(2, 4096) + e_bl((RVA_TEXT + 188) - (off + 36)))
                code = sbAppend(code, e_cbz(0, 12) + e_movr(0, 25) + e_b(12) + e_strb(31, 25) + e_movr(0, 25) + c_push())
                off = off + 68
            }
            if startsWith(b, "loadLibrary") { code = sbAppend(code, c_pop0() + e_bl((RVA_TEXT + 164) - (off + 8)) + c_push())  off = off + 20 }
            if startsWith(b, "getProcAddress") { code = sbAppend(code, c_pop0() + c_pop1() + e_movr(2, 0) + e_movr(0, 1) + e_movr(1, 2) + e_bl((RVA_TEXT + 176) - (off + 28)) + c_push())  off = off + 40 }
            if startsWith(b, "callDll0") { code = sbAppend(code, e_ldr0(16, 20) + e_addi(20, 20, 16) + e_blr(16) + e_subi(20, 20, 16) + e_str0(0, 20))  off = off + 24 }
            if startsWith(b, "callDll1") { code = sbAppend(code, e_ldr0(0, 20) + e_addi(20, 20, 16) + e_ldr0(16, 20) + e_addi(20, 20, 16) + e_blr(16) + e_subi(20, 20, 16) + e_str0(0, 20))  off = off + 28 }
            if startsWith(b, "print ") {
                // pop str->x12; handle=GetStdHandle(-11)->x13; len loop in x2;
                // WriteFile(handle,str,len,&written,0); WriteFile(handle,"\n",1,...);
                // x0=len; push. 136 bytes (34 insns) — sizing table must match.
                let kc = sbNew()
                kc = sbAppend(kc, c_pop0() + e_movr(12, 0))
                kc = sbAppend(kc, e_movz(0, 65525) + e_movk16(0, 65535))
                kc = sbAppend(kc, e_bl((RVA_TEXT + 92) - (off + 20)))
                // Handle/len in callee-saved regs: WriteFile clobbers x13/x14.
                kc = sbAppend(kc, e_movr(27, 0) + e_movz(2, 0))
                kc = sbAppend(kc, e_ldrbO(3, 12, 2) + e_cbz(3, 12) + e_addi(2, 2, 1) + e_b(0 - 12))
                kc = sbAppend(kc, e_movr(24, 2) + e_movr(0, 27) + e_movr(1, 12))
                kc = sbAppend(kc, e_subi(31, 31, 16) + e_addi(3, 31, 0) + e_movz(4, 0))
                kc = sbAppend(kc, e_bl((RVA_TEXT + 104) - (off + 72)))
                kc = sbAppend(kc, e_addi(31, 31, 16) + e_movr(0, 27))
                kc = sbAppend(kc, e_loadAbs(1, off + 84, nlRva) + e_movz(2, 1))
                kc = sbAppend(kc, e_subi(31, 31, 16) + e_addi(3, 31, 0) + e_movz(4, 0))
                kc = sbAppend(kc, e_bl((RVA_TEXT + 104) - (off + 108)))
                kc = sbAppend(kc, e_addi(31, 31, 16) + e_movr(0, 24) + e_lsl1(0, 0) + e_orrImm1(0, 0) + c_push())
                code = sbAppend(code, sbToString(kc))
                off = off + 136
            }
        }
        if op == "TRY" {
            let target = toInt(labelAbsOffset(labelTab, curFName + ":" + operand(ln)))
            let kc = sbNew()
            kc = sbAppend(kc, e_loadAbs(9, off, target))
            kc = sbAppend(kc, e_loadAbs(1, off + 8, RVA_DATA + 256))
            kc = sbAppend(kc, e_ldr0(2, 1) + e_movz(5, 32) + e_mul(3, 2, 5) + e_addr(4, 1, 3))
            kc = sbAppend(kc, e_str8(9, 4, 1) + e_str8(20, 4, 2) + e_str8(19, 4, 3))
            kc = sbAppend(kc, e_addi(14, 31, 0) + e_str8(14, 4, 4))
            kc = sbAppend(kc, e_addi(2, 2, 1) + e_str0(2, 1))
            code = sbAppend(code, sbToString(kc))
            off = off + 60
        }
        if op == "ENDTRY" {
            let kc = sbNew()
            kc = sbAppend(kc, e_loadAbs(9, off, RVA_DATA + 256))
            kc = sbAppend(kc, e_ldr0(2, 9) + e_cbz(2, 12) + e_subi(2, 2, 1) + e_str0(2, 9))
            code = sbAppend(code, sbToString(kc))
            off = off + 24
        }
        if op == "THROW" {
            let kc = sbNew()
            kc = sbAppend(kc, c_pop0() + e_movr(12, 0))
            kc = sbAppend(kc, e_loadAbs(9, off + 12, RVA_DATA + 256))
            kc = sbAppend(kc, e_ldr0(10, 9) + e_cbz(10, 64) + e_subi(10, 10, 1) + e_str0(10, 9))
            kc = sbAppend(kc, e_movz(11, 5) + e_lslv(11, 10, 11) + e_addr(11, 9, 11) + e_addi(11, 11, 8))
            kc = sbAppend(kc, e_ldr0(13, 11) + e_ldr8(20, 11, 1) + e_ldr8(19, 11, 2) + e_ldr8(14, 11, 3))
            kc = sbAppend(kc, e_addi(31, 14, 0) + e_movr(0, 12) + c_push() + e_br(13))
            kc = sbAppend(kc, e_movz(0, 1) + e_bl((RVA_TEXT + 80) - (off + 92)))
            code = sbAppend(code, sbToString(kc))
            off = off + 96
        }
        if op == "RETURN" || op == "END" {
            if op == "END" { code = sbAppend(code, e_movz(0, 1) + c_push()) }
            if frame == 0 {
                code = sbAppend(code, e_addi(31, 31, 0))
            } else {
                let rem2 = frame
                while rem2 > 0 {
                    let ch2 = rem2
                    if ch2 > 4080 { ch2 = 4080 }
                    code = sbAppend(code, e_addi(31, 31, ch2))
                    rem2 = rem2 - ch2
                }
            }
            code = sbAppend(code, e_ldr0(19, 31) + e_ldr8(30, 31, 1) + e_addi(31, 31, 16) + e_ret())
            let fch2 = (frame + 4079) / 4080
            if fch2 < 1 { fch2 = 1 }
            if op == "RETURN" { off = off + 16 + fch2 * 4 } else { off = off + 28 + fch2 * 4 }
        }
        i = i + 1
    }
    if off != RVA_TEXT + STUB + codeSize { printErr("windows_arm64 code size mismatch: " + (off + "") + " != " + ((RVA_TEXT + STUB + codeSize) + "") + "\n")  exit(1) }
    let codeHx = sbToString(code)
    // Invariant: the emitted bytes must match the sizing pass exactly; a drift
    // silently misplaces every helper address (the counter check alone misses
    // ops whose emission disagrees with their opBytes1 entry).
    if len(codeHx) / 3 != codeSize { printErr("windows_arm64: emitted code " + ((len(codeHx) / 3) + "") + " != sizing " + (codeSize + "") + "\n")  exit(1) }

    // Entry stub (164B): x20=&opTop; GC/heap init (GB slots + gc_base_slot);
    // bl winArgvInit; bl __main__; w0=[x20]; bl thunk0; thunks 0..6 at
    // +80/+92/+104/+116/+128/+140/+152 (ExitProcess, GetStdHandle, WriteFile,
    // CreateFileA, GetFileSizeEx, ReadFile, CloseHandle).
    let stub = e_adrp(20, RVA_TEXT, opTopRva) + e_addi(20, 20, opTopRva % 4096)
    stub = stub + e_loadAbs(22, RVA_TEXT + 8, RVA_DATA + 4096)
    stub = stub + e_loadAbs(9, RVA_TEXT + 16, RVA_DATA)
    stub = stub + e_str8(22, 9, 8) + e_str8(22, 9, 9) + e_str8(20, 9, 10) + e_str8(22, 9, 15)
    stub = stub + e_addi(12, 31, 0) + e_str8(12, 9, 12) + e_str8(20, 9, 18)
    stub = stub + e_loadAbs(10, RVA_TEXT + 52, gcSlotRva) + e_str0(9, 10)
    stub = stub + e_bl(sWinArgvInit - (RVA_TEXT + 64))
    if mainRVA > 0 {
        stub = stub + e_bl(mainRVA - (RVA_TEXT + 68)) + e_movz(0, 0)
    } else {
        stub = stub + e_movz(0, 0) + e_nop()
    }
    stub = stub + e_bl(4)
    let ti = 0
    while ti < nImp {
        stub = stub + e_adrp(16, RVA_TEXT + 80 + ti * 12, iatRva) + e_ldrOff(16, (iatRva % 4096) + ti * 8) + e_br(16)
        ti = ti + 1
    }
    if len(stub) / 3 != STUB { printErr("windows_arm64 stub size mismatch\n")  exit(1) }

    // Runtime helpers (9 slots x 512B) + GC blob (1280B) after main code.
    let helpersHx = padTo(emitAlloc(gcRva + 128, sAlloc), 512)
    helpersHx = helpersHx + padTo(emitStrInt(sAlloc, sStrInt), 512)
    helpersHx = helpersHx + padTo(emitPlus(sStrInt, sAlloc, sAtoi, sIsnum, sPlus), 512)
    helpersHx = helpersHx + padTo(emitAtoi() + zeros(60) + emitWinArg(), 512)
    helpersHx = helpersHx + padTo(emitIsnum(), 512)
    helpersHx = helpersHx + padTo(emitEq(sAtoi, sIsnum, sEq), 512)
    helpersHx = helpersHx + padTo(emitCmp(sAtoi, sIsnum, sCmp), 512)
    helpersHx = helpersHx + padTo(emitConcat(sStrInt, sAlloc, sConcat), 512)
    helpersHx = helpersHx + padTo(emitIsTruthy(), 512)
    helpersHx = helpersHx + padTo(emitSetField(sAlloc, sSetField), 512)
    helpersHx = helpersHx + padTo(emitGetField(sAlloc, sGetField), 512)
    helpersHx = helpersHx + padTo(emitFLoad1(), 512)
    helpersHx = helpersHx + padTo(emitFLoad2(), 512)
    helpersHx = helpersHx + padTo(emitFBox(sAlloc, sFBox), 512)
    helpersHx = helpersHx + padTo(emitFFormat(sAlloc, sFFormat), 512)
    helpersHx = helpersHx + padTo(emitSbNew(sAlloc, sSbNew), 512)
    helpersHx = helpersHx + padTo(emitSbAppend(sAlloc, sSbAppend), 512)
    helpersHx = helpersHx + padTo(emitSbToString(), 512)
    helpersHx = helpersHx + padTo(emitCount(), 512)
    helpersHx = helpersHx + padTo(emitSubstr(sAlloc, sSubstr), 512)
    helpersHx = helpersHx + padTo(emitTrim(sAlloc, sTrim), 512)
    helpersHx = helpersHx + padTo(emitStartsWith(), 512)
    helpersHx = helpersHx + padTo(emitEndsWith(), 512)
    helpersHx = helpersHx + padTo(emitRepeat(sAlloc, sRepeat), 512)
    helpersHx = helpersHx + padTo(emitContains(), 512)
    helpersHx = helpersHx + padTo(emitIndexOf(), 512)
    helpersHx = helpersHx + padTo(emitToUpper(sAlloc, sToUpper), 512)
    helpersHx = helpersHx + padTo(emitToLower(sAlloc, sToLower), 512)
    helpersHx = helpersHx + padTo(emitReverse(sAlloc, sReverse), 512)
    helpersHx = helpersHx + padTo(emitIndex(sAlloc, IDX_CACHE_RVA, sIndex), 512)
    helpersHx = helpersHx + padTo(emitSplit(sAlloc, sSplit), 512)
    helpersHx = helpersHx + padTo(emitLinecount(), 512)
    helpersHx = helpersHx + padTo(emitGetline(sAlloc, RVA_DATA, sGetline), 512)
    helpersHx = helpersHx + padTo(emitPrintWin(sPrintErr, RVA_TEXT + 92, RVA_TEXT + 104, nlRva, 11), 512)
    helpersHx = helpersHx + padTo(emitStrlen(), 512)
    helpersHx = helpersHx + padTo(emitReplace(sStrlen, sAlloc, sReplace), 512)
    helpersHx = helpersHx + padTo(emitPrintWin(sPrint, RVA_TEXT + 92, RVA_TEXT + 104, nlRva, 10), 512)
    helpersHx = helpersHx + padTo(emitKpDisp(sKpDisp, sStrInt, sPrint), 512)
    helpersHx = helpersHx + padTo(emitArgCountWin(RVA_DATA, sArgCount), 512)
    helpersHx = helpersHx + padTo(emitArgWin(RVA_DATA, sAlloc, sArg), 512)
    helpersHx = helpersHx + padTo(emitReadFileWin(sReadFile, sAlloc, RVA_TEXT + 116, RVA_TEXT + 128, RVA_TEXT + 140, RVA_TEXT + 152), 512)
    helpersHx = helpersHx + padTo(emitWriteFileWin(sWriteFile, RVA_TEXT + 116, RVA_TEXT + 104, RVA_TEXT + 152), 512)
    helpersHx = helpersHx + padTo(emitHasField(), 512)
    helpersHx = helpersHx + padTo(emitStructFields(sAlloc, sPlus, sStructFields), 512)
    helpersHx = helpersHx + padTo(emitExec(sAlloc, sConcat, sExec, RVA_TEXT + 200, RVA_TEXT + 212, RVA_TEXT + 224, RVA_TEXT + 140, RVA_TEXT + 152), 512)
    helpersHx = helpersHx + padTo(emitWinArgvInit(sWinArgvInit, sAlloc, RVA_DATA), 1024)
    helpersHx = helpersHx + padTo(emitWriteBytesWin(sWriteBytes, sAlloc, sStrlen, RVA_TEXT + 116, RVA_TEXT + 104, RVA_TEXT + 152), 512)
    helpersHx = helpersHx + padTo(emitReadline(sAlloc, RVA_TEXT + 92, RVA_TEXT + 140, sReadLine), 512)
    helpersHx = helpersHx + padTo(emitPow(), 512)
    helpersHx = helpersHx + padTo(emitMkDirA(sMkDirA, RVA_TEXT + 80 + 19 * 12), 512)
    helpersHx = helpersHx + padTo(emitRange(sAlloc, sStrInt, sRange), 512)
    helpersHx = helpersHx + padTo(emitPadLeft(sAlloc, sPadLeft), 512)
    helpersHx = helpersHx + padTo(emitPadRight(sAlloc, sPadRight), 512)
    helpersHx = helpersHx + padTo(emitHex(sAlloc, sHex), 512)
    helpersHx = helpersHx + padTo(emitRandom(), 512)
    helpersHx = helpersHx + padTo(emitTimestamp(sStrInt, tGetSystemTimeAsFileTime, sTimestamp), 512)
    helpersHx = helpersHx + padTo(emitSleepUs(tSleep, sSleepUs), 512)
    helpersHx = helpersHx + padTo(emitShellRun(sConcat, sStrInt, cmdPrefixRva, RVA_TEXT + 92, RVA_TEXT + 212, RVA_TEXT + 224, tGetExitCodeProcess, RVA_TEXT + 152, sShellRun), 512)
    helpersHx = helpersHx + padTo(emitStructGet(), 512)
    helpersHx = helpersHx + padTo(emitAtomicInc(), 512)
    helpersHx = helpersHx + padTo(emitThreadSpawn(sAlloc, tCreateThread, sThreadSpawn), 512)
    helpersHx = helpersHx + padTo(emitThreadJoin(RVA_TEXT + 224, RVA_TEXT + 152, sThreadJoin), 512)
    helpersHx = helpersHx + padTo(emitWsInit(wsDllRva, wsNamesCsv, WSPTR_RVA, WSADATA_RVA, RVA_DATA + 208, RVA_TEXT + 80, RVA_TEXT + 164, RVA_TEXT + 176, sWsInit), 512)
    helpersHx = helpersHx + padTo(emitWsNumCall(0, "", 1, sSockMake, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitSockBind(sSockBind, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitWsNumCall(2, "0,1", 7, sSockListen, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitWsNumCall(1, "0", 8, sSockAccept, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitWsIoCall(3, "0,2", 4, 0 - 1, sSockRecv, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitWsIoCall(3, "0,2", 3, 0 - 1, sSockSend, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitWsNumCall(1, "0", 5, sSockClose, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitSockRecvStr(sSockRecvStr, WSPTR_RVA, sWsInit, sAtoi, sAlloc), 512)
    helpersHx = helpersHx + padTo(emitSockConnect(sSockConnect, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitWsIoCall(4, "0,2,3", 3, 0 - 1, sSockSendFd, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitWsIoCall(4, "0,2", 4, 3, sSockRecvFd, WSPTR_RVA, sWsInit, sAtoi), 512)
    helpersHx = helpersHx + padTo(emitUnixConnect(sUnixConnect, WSPTR_RVA, sWsInit), 512)
    helpersHx = helpersHx + padTo(emitFdReadN(sFdReadN, WSPTR_RVA, sWsInit, sAtoi, MEMFD_RVA), 512)
    helpersHx = helpersHx + padTo(emitFdRead(sFdRead, WSPTR_RVA, sWsInit, sAtoi, sAlloc, MEMFD_RVA, PTY_RVA), 512)
    helpersHx = helpersHx + padTo(emitFdWrite(sFdWrite, WSPTR_RVA, sWsInit, sAtoi, MEMFD_RVA, PTY_RVA), 512)
    helpersHx = helpersHx + padTo(emitFdClose(sFdClose, WSPTR_RVA, sWsInit, sAtoi, MEMFD_RVA, PTY_RVA), 512)
    helpersHx = helpersHx + padTo(emitFdSetNonblock(sFdSetNonblock, WSPTR_RVA, sWsInit, sAtoi, MEMFD_RVA), 512)
    helpersHx = helpersHx + padTo(emitMemfdCreate(sMemfdCreate, sWsInit, sAtoi, sAlloc, MEMFD_RVA), 512)
    helpersHx = helpersHx + padTo(emitMmapShared(sMmapShared, sWsInit, sAtoi, MEMFD_RVA), 512)
    helpersHx = helpersHx + padTo(emitVkResolve(vkDllRva, VKMOD_RVA, RVA_TEXT + 164, RVA_TEXT + 176, sVkResolve), 512)
    helpersHx = helpersHx + padTo(emitPtyMaster(PTY_RVA, sPtyMaster), 512)
    helpersHx = helpersHx + padTo(emitPtySlaveName(sAlloc, sPtySlaveName), 512)
    helpersHx = helpersHx + padTo(emitPtySetSize(PTY_RVA, sPtySetSize), 512)
    helpersHx = helpersHx + padTo(emitPtyIoctl(PTY_RVA, sPtyIoctl), 512)
    helpersHx = helpersHx + padTo(emitPtyForkExec(PTY_RVA, sPtyForkExec), 512)
    helpersHx = helpersHx + padTo(emitWaitChild(PTY_RVA, sWaitChild), 512)
    helpersHx = helpersHx + padTo(emitProcAlive(PTY_RVA, sProcAlive), 512)
    let textHx = stub + codeHx + helpersHx + emitGcBlob()
    // Full-layout invariant: the GC blob must land exactly at gcRva, or every
    // helper address baked into the code is wrong.
    if RVA_TEXT + len(textHx) / 3 - 1280 != gcRva { printErr("windows_arm64: text layout drift: blob at " + ((RVA_TEXT + len(textHx) / 3 - 1280) + "") + " != gcRva " + (gcRva + "") + "\n")  exit(1) }
    // DLL mode: DllMain at the end of .text initializes GB/GC state, restores
    // the loader's x20/x22, and returns TRUE. Exported code reads x20 from GB.
    let entryRva = RVA_TEXT
    let wrapperTab = ""
    if isDll == "1" {
        let dmRva = RVA_TEXT + len(textHx) / 3
        let dm = e_stp(20, 22, 31, -2)
        dm = dm + e_adrp(20, dmRva + 4, opTopRva) + e_addi(20, 20, opTopRva % 4096)
        dm = dm + e_adrp(22, dmRva + 12, RVA_DATA + 4096) + e_addi(22, 22, (RVA_DATA + 4096) % 4096)
        dm = dm + e_adrp(9, dmRva + 20, RVA_DATA) + e_addi(9, 9, RVA_DATA % 4096)
        dm = dm + e_str8(22, 9, 8) + e_str8(22, 9, 9) + e_str8(20, 9, 10) + e_str8(22, 9, 15)
        dm = dm + e_movr(12, 31) + e_str8(12, 9, 12) + e_str8(20, 9, 18)
        dm = dm + e_adrp(10, dmRva + 56, gcSlotRva) + e_addi(10, 10, gcSlotRva % 4096) + e_str0(9, 10)
        dm = dm + e_ldp(20, 22, 31, 2) + e_movz(0, 1) + e_ret()
        textHx = textHx + dm
        entryRva = dmRva
        // ABI wrapper per export: preserve x19-x30, switch x20/x22 to this
        // image's runtime state, call the function, return its value in x0
        // (also written to the caller's fp slot for callPtr-style callers).
        let wRva = dmRva + 80
        let ei2 = 0
        while ei2 < exportCount {
            let en = getLine(exportNames, ei2)
            let target = toInt(funcVaddrOf(funcTab, en))
            let w = e_stp(19, 20, 31, -2) + e_stp(21, 22, 31, -2) + e_stp(23, 24, 31, -2) + e_stp(25, 26, 31, -2) + e_stp(27, 28, 31, -2) + e_stp(29, 30, 31, -2)
            w = w + e_movr(19, 20)
            w = w + e_adrp(20, wRva + 28, opTopRva) + e_addi(20, 20, opTopRva % 4096)
            w = w + e_adrp(9, wRva + 36, RVA_DATA) + e_addi(9, 9, RVA_DATA % 4096)
            w = w + e_ldr8(22, 9, 15)
            w = w + e_bl(target - (wRva + 48))
            w = w + e_ldr0(0, 20) + e_str0(0, 19)
            w = w + e_adrp(9, wRva + 60, RVA_DATA) + e_addi(9, 9, RVA_DATA % 4096) + e_ldr8(22, 9, 15)
            w = w + e_ldp(29, 30, 31, 2) + e_ldp(27, 28, 31, 2) + e_ldp(25, 26, 31, 2) + e_ldp(23, 24, 31, 2) + e_ldp(21, 22, 31, 2) + e_ldp(19, 20, 31, 2)
            w = w + e_ret()
            wrapperTab = wrapperTab + "\n" + en + " " + (wRva + "")
            textHx = textHx + w
            wRva = wRva + len(w) / 3
            ei2 = ei2 + 1
        }
    }

    // .rdata: strings, imports block (104B), load config (160B emitted, 152 declared).
    let strHx = ""
    i = 0
    while i < nlines {
        let l1 = getLine(ir, i)
        if isStrPush(l1) == "1" {
            strHx = strHx + asc(quoted(l1)) + "x00"
            if toInt(spanEven(len(quoted(l1)) + 1)) > len(quoted(l1)) + 1 { strHx = strHx + "x00" }
        }
        i = i + 1
    }
    let iltHx = ""
    let strHx2 = ""
    let cur2 = relStr
    let k3 = 0
    while k3 < nImp {
        let nm = getLine(impNameList, k3)
        iltHx = iltHx + w64le(impRva + cur2, 0)
        strHx2 = strHx2 + w16le(0) + asc(nm) + "x00"
        cur2 = cur2 + 2 + len(nm) + 1
        k3 = k3 + 1
    }
    let impHx = iltHx + w64le(0, 0) + iltHx + w64le(0, 0)
        + w32le(impRva) + w32le(0) + w32le(0) + w32le(impRva + relDll) + w32le(iatRva)
        + zeros(20)
        + strHx2 + asc("kernel32.dll") + "x00" + hb(10) + cmdPad + asc("cmd.exe /C ") + "x00"
        + asc(wsDll) + "x00" + asc(wsStartup) + "x00" + asc(wsSocket) + "x00" + asc(wsConnect) + "x00"
        + asc(wsSend) + "x00" + asc(wsRecv) + "x00" + asc(wsClose) + "x00" + asc(wsBind) + "x00"
        + asc(wsListen) + "x00" + asc(wsAccept) + "x00" + asc(wsOpt) + "x00" + asc(wsIoctl) + "x00"
        + asc(wsErr) + "x00"
        + asc(vkDll) + "x00" + asc(vkEnumVer) + "x00" + asc(vkCreate) + "x00" + asc(vkDestroy) + "x00"
        + asc(vkEnumExt) + "x00" + asc(vkEnumPhys) + "x00" + asc(vkGetProps) + "x00"
        + zeros(relLc - (vkGetPropsOff + len(vkGetProps) + 1))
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
    let fieldHx = ""
    i = 0
    while i < nlines {
        let lf2 = getLine(ir, i)
        let opf2 = opcode(lf2)
        if opf2 == "SETFIELD" || opf2 == "GETFIELD" {
            fieldHx = fieldHx + asc(operand(lf2)) + "x00"
            if toInt(spanEven(len(operand(lf2)) + 1)) > len(operand(lf2)) + 1 { fieldHx = fieldHx + "x00" }
        }
        i = i + 1
    }
    if exportCount > 0 { exportHx = buildExportTable(exportNames, exportCount, funcTab, RVA_RDATA, exportRva - RVA_RDATA, dllBaseName, wrapperTab) }
    let rdataHx = strHx + fieldHx + zeros(impOff - strBytes - fieldBytes) + impHx + lcHx + exportHx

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

    let hex0 = emitPE1(0, textHx, rdataHx, dataHx, RVA_TEXT, entryRva, RVA_RDATA, RVA_PDATA, RVA_RELOC, RVA_DATA, DATA_VSIZE, impRva + (nImp + 1) * 16, lcRva, relocHx, exportRva, exportSize, isDll)
    writeBytes(outFile, emitPE1(peChecksum(hex0), textHx, rdataHx, dataHx, RVA_TEXT, entryRva, RVA_RDATA, RVA_PDATA, RVA_RELOC, RVA_DATA, DATA_VSIZE, impRva + (nImp + 1) * 16, lcRva, relocHx, exportRva, exportSize, isDll))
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

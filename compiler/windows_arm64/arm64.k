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

just run {
    // Convention (cf. elf.k): arg0 = .kir (ignored at Milestone 0),
    // arg1 = output. One arg is treated as the output path directly.
    let out = "hello_arm64.exe"
    if argCount() >= 2 { out = arg(1) } else if argCount() == 1 { out = arg(0) }
    // Two-pass: assemble with a zero checksum, compute the PE checksum
    // over the whole image, reassemble with it stamped in. (The ARM64
    // loader on Windows 11 rejects images with a zero checksum.)
    let hex0 = emitPE(0)
    writeBytes(out, emitPE(peChecksum(hex0)))
    print("wrote " + out)
}

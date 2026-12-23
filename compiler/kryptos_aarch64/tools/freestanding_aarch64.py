#!/usr/bin/env python3
"""freestanding_aarch64.py — Gate 2 Slice C: freestanding MMIO + barrier intrinsics.

Source implementation of the Slice C intrinsics (freestanding subset, aarch64):

  mmioLoad8(addr)   mmioLoad16(addr)   mmioLoad32(addr)   mmioLoad64(addr)
  mmioStore8(addr,val) ... mmioStore64(addr,val)
  dsb("opt")  dmb("opt")  isb()  wfi()

Fixture grammar (one or more funcs):
    func pl011_puts() {
        mmioStore32(0x09000000, 0x48)
        dsb("sy")
        isb()
    }

Bounded lowering (per call):
    addr <- materialized into x9 (movz lowest non-zero 16-bit chunk, movk the rest)
    val  <- materialized into x10 (same pattern)
    ld/st width 8:  ldrb w0,[x9]  / strb w10,[x9]
                 16: ldrh w0,[x9]  / strh w10,[x9]
                 32: ldr  w0,[x9]  / str  w10,[x9]
                 64: ldr  x0,[x9]  / str  x10,[x9]
    loads return the value in x0; stores take an immediate value.

IR lowering (--kir) — consumed by elf.k emitFreestanding (FREESTANDING mode):
    FREESTANDING
    FUNC pl011_puts 0
    MMIOST32 150994944 72
    DSB sy
    ISB
    END

Immediate range in this minimal tier: 0..0x7EFFFFFF (below the self-host
int/pointer tag threshold 0x7F000000). Stores also enforce the width range
(8-bit: 0..255, 16-bit: 0..65535, 32/64-bit: 0..0x7EFFFFFF).

Named compile errors (exit code 2, no artifact):
    freestanding: unknown intrinsic '<name>'
    freestanding: unknown barrier option '<opt>'
    freestanding: immediate <v> out of range for <what>
    freestanding: malformed line '<line>'
"""

import re
import struct
import sys

MAX_IMM = 0x7EFFFFFF

BARRIER_OPTS = {
    "oshld": 1, "oshst": 2, "osh": 3,
    "nshld": 5, "nshst": 6, "nsh": 7,
    "ishld": 9, "ishst": 10, "ish": 11,
    "ld": 13, "st": 14, "sy": 15,
}
BARRIER_BASE = {"dsb": 0xD503309F, "dmb": 0xD50330BF}
ISB = 0xD5033FDF
WFI = 0xD503207F

LD_BASE = {8: 0x39400000, 16: 0x79400000, 32: 0xB9400000, 64: 0xF9400000}
ST_BASE = {8: 0x39000000, 16: 0x79000000, 32: 0xB9000000, 64: 0xF9000000}
WIDTH_RANGE = {8: 255, 16: 65535, 32: MAX_IMM, 64: MAX_IMM}

ADDR_REG = 9
VAL_REG = 10
LOAD_DST = 0


class FsError(Exception):
    pass


def enc_movz(rd, imm16, hw):
    return 0xD2800000 | (hw << 21) | ((imm16 & 0xFFFF) << 5) | rd


def enc_movk(rd, imm16, hw):
    return 0xF2800000 | (hw << 21) | ((imm16 & 0xFFFF) << 5) | rd


def mat_imm(rd, value):
    """movz lowest non-zero 16-bit chunk, movk the remaining non-zero chunks."""
    chunks = [(value >> (16 * i)) & 0xFFFF for i in range(4)]
    lowest = None
    for i, c in enumerate(chunks):
        if c:
            lowest = i
            break
    if lowest is None:
        return [enc_movz(rd, 0, 0)]
    out = [enc_movz(rd, chunks[lowest], lowest)]
    for i in range(lowest + 1, 4):
        if chunks[i]:
            out.append(enc_movk(rd, chunks[i], i))
    return out


def encode_op(op, args):
    """Encode one lowered IR op tuple to a list of 32-bit aarch64 words."""
    if op.startswith("MMIOLD"):
        width = int(op[6:])
        addr = args[0]
        return mat_imm(ADDR_REG, addr) + [LD_BASE[width] | (ADDR_REG << 5) | LOAD_DST]
    if op.startswith("MMIOST"):
        width = int(op[6:])
        addr, val = args
        return (mat_imm(ADDR_REG, addr) + mat_imm(VAL_REG, val)
                + [ST_BASE[width] | (ADDR_REG << 5) | VAL_REG])
    if op in ("DSB", "DMB"):
        return [BARRIER_BASE[op.lower()] | (BARRIER_OPTS[args[0]] << 8)]
    if op == "ISB":
        return [ISB]
    if op == "WFI":
        return [WFI]
    raise FsError("unknown lowered op '%s'" % op)


CALL_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\s*\((.*)\)$")
FUNC_RE = re.compile(r"^func\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)")
LET_RE = re.compile(r"^let\s+[A-Za-z_][A-Za-z0-9_]*\s*=\s*(.+)$")


def parse_int(tok, what):
    tok = tok.strip()
    try:
        v = int(tok, 0)
    except ValueError:
        raise FsError("freestanding: malformed immediate '%s' for %s" % (tok, what))
    if v < 0:
        raise FsError("freestanding: immediate %d out of range for %s (negative)" % (v, what))
    return v


def parse_fixture(path):
    funcs = []
    cur = None
    for lineno, raw in enumerate(open(path), 1):
        line = raw.split("//", 1)[0].strip()
        if not line:
            continue
        m = FUNC_RE.match(line)
        if m:
            if cur is not None:
                raise FsError("freestanding: nested func at line %d" % lineno)
            params = m.group(2).strip()
            argc = 0 if not params else len([p for p in params.split(",") if p.strip()])
            cur = {"name": m.group(1), "argc": argc, "ops": []}
            continue
        if line == "}":
            if cur is None:
                raise FsError("freestanding: unmatched '}' at line %d" % lineno)
            funcs.append(cur)
            cur = None
            continue
        if cur is None:
            raise FsError("freestanding: malformed line '%s' at line %d" % (line, lineno))
        m = LET_RE.match(line)
        if m:
            line = m.group(1).strip()
        m = CALL_RE.match(line)
        if not m:
            raise FsError("freestanding: malformed line '%s' at line %d" % (line, lineno))
        name, argstr = m.group(1), m.group(2).strip()
        args = [] if not argstr else [a.strip() for a in argstr.split(",")]
        cur["ops"].append(parse_call(name, args, lineno))
    if cur is not None:
        raise FsError("freestanding: unterminated func '%s'" % cur["name"])
    if not funcs:
        raise FsError("freestanding: no func found")
    return funcs


def parse_call(name, args, lineno):
    m = re.match(r"^mmio(Load|Store)(8|16|32|64)$", name)
    if m:
        kind, width = m.group(1), int(m.group(2))
        if kind == "Load":
            if len(args) != 1:
                raise FsError("freestanding: %s expects 1 argument, got %d" % (name, len(args)))
            addr = parse_int(args[0], "address")
            if addr > MAX_IMM:
                raise FsError("freestanding: immediate %d out of range for address" % addr)
            return ("MMIOLD%d" % width, [addr])
        if len(args) != 2:
            raise FsError("freestanding: %s expects 2 arguments, got %d" % (name, len(args)))
        addr = parse_int(args[0], "address")
        val = parse_int(args[1], "%d-bit store value" % width)
        if addr > MAX_IMM:
            raise FsError("freestanding: immediate %d out of range for address" % addr)
        if val > WIDTH_RANGE[width]:
            raise FsError("freestanding: immediate %d out of range for %d-bit store value"
                          % (val, width))
        return ("MMIOST%d" % width, [addr, val])
    if name in ("dsb", "dmb"):
        if len(args) != 1:
            raise FsError("freestanding: %s expects 1 option argument" % name)
        opt = args[0].strip()
        if opt.startswith('"') and opt.endswith('"'):
            opt = opt[1:-1]
        opt = opt.lower()
        if opt not in BARRIER_OPTS:
            raise FsError("freestanding: unknown barrier option '%s'" % opt)
        return (name.upper(), [opt])
    if name == "isb":
        if args:
            raise FsError("freestanding: isb takes no arguments")
        return ("ISB", [])
    if name == "wfi":
        if args:
            raise FsError("freestanding: wfi takes no arguments")
        return ("WFI", [])
    raise FsError("freestanding: unknown intrinsic '%s' (line %d)" % (name, lineno))


def kir_text(funcs):
    out = ["FREESTANDING"]
    for f in funcs:
        out.append("FUNC %s %d" % (f["name"], f["argc"]))
        for op, args in f["ops"]:
            if args:
                out.append(op + " " + " ".join(str(a) for a in args))
            else:
                out.append(op)
        out.append("END")
    return "\n".join(out) + "\n"


def all_words(funcs):
    words = []
    for f in funcs:
        for op, args in f["ops"]:
            words.extend(encode_op(op, args))
    return words


FREESTANDING_ALLOWED = {
    "FREESTANDING", "FUNC", "PARAM", "ASM", "RETURN", "END", "CALL",
    "MMIOLD8", "MMIOLD16", "MMIOLD32", "MMIOLD64",
    "MMIOST8", "MMIOST16", "MMIOST32", "MMIOST64",
    "DSB", "DMB", "ISB", "WFI",
}


def check_freestanding_ir(text):
    """Prove the lowered IR references no runtime/GC ops (Slice C acceptance 3)."""
    ops = []
    for line in text.splitlines():
        if not line.strip():
            continue
        ops.append(line.split()[0])
    bad = [o for o in ops if o not in FREESTANDING_ALLOWED]
    if bad:
        raise FsError("freestanding: non-freestanding IR op '%s'" % bad[0])
    for line in text.splitlines():
        if line.startswith("CALL "):
            raise FsError("freestanding: CALL not allowed in this minimal tier")
    return True


def main(argv):
    usage = "usage: freestanding_aarch64.py <fixture.k> [--out FILE | --kir FILE]\n"
    if len(argv) < 2:
        sys.stderr.write(usage)
        return 2
    path = argv[1]
    out_path = None
    kir_path = None
    if len(argv) == 4 and argv[2] == "--out":
        out_path = argv[3]
    elif len(argv) == 4 and argv[2] == "--kir":
        kir_path = argv[3]
    elif len(argv) > 2:
        sys.stderr.write(usage)
        return 2
    try:
        funcs = parse_fixture(path)
        text = kir_text(funcs)
        check_freestanding_ir(text)
        words = all_words(funcs)
    except FsError as e:
        sys.stderr.write("%s\n" % e)
        return 2
    if kir_path:
        with open(kir_path, "w") as f:
            f.write(text)
        print("freestanding: OK %s -> %s (%d lines)" % (path, kir_path, len(text.splitlines())))
        return 0
    if out_path:
        with open(out_path, "wb") as f:
            for w in words:
                f.write(struct.pack("<I", w & 0xFFFFFFFF))
    for idx, w in enumerate(words):
        print("%04x: %08x" % (idx * 4, w & 0xFFFFFFFF))
    print("freestanding: OK %s: %d instruction(s), %d bytes" % (path, len(words), len(words) * 4))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

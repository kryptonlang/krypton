#!/usr/bin/env python3
"""inline_asm_aarch64.py — Gate 2 Slice B: bounded inline asm for the freestanding subset.

Source implementation of the Slice B inline `asm` block (2.5.0 assembly
elements packet).  The block is bounded to the freestanding minimal tier:
system-register read/write (mrs/msr), exception return (eret), svc, wfi/wfe,
barrier instructions (dsb/dmb/isb), context-switch save/restore (stp/ldp),
and a small straight-line integer subset (mov/add/sub/cmp/b/b.cond/bl/blr/br/
cbz/cbnz + local labels).

Syntax (one or more `asm { ... }` blocks inside a Krypton source file):

    asm {
        out result = x0          // named output binding, referenced as {result}
        in  addr   = x1          // named input binding,  referenced as {addr}
        clobber x2               // clobbered register(s); not a placeholder
        "mrs {result}, currentel"
        "msr spsel, {addr}"
        "msr daifset, #2"
        "dsb ish"
        "isb"
        "wfi"
    }

Binding rules:
  * `in NAME = REG`   — input binding (register read by the block).
  * `out NAME = REG`  — output binding (register written by the block).
  * `clobber REG[, REG...]` — clobbered registers (no placeholder).
  * Every `{NAME}` in an instruction must name a declared in/out binding.
  * Every declared in/out binding must be referenced by at least one `{NAME}`.
  * `mrs` destination must be an `out` binding; `msr <sysreg>, <reg>` source
    must be an `in` binding.

Named compile errors (exit code 2; no output artifact is written):
  bad register '<tok>'
  unknown instruction '<op>'
  binding mismatch: <detail>
  binding count mismatch: <detail>
  unknown system register '<name>'

Instruction subset (aarch64, freestanding minimal tier):
  mrs Xt, <sysreg>            msr <sysreg>, Xt            msr <pstate>, #imm
  svc [#imm16]                eret  ret  wfi  wfe  yield  nop  sev  sevl
  dsb <opt>  dmb <opt>  isb
  stp Xa, Xb, [Xn, #imm]!     ldp Xa, Xb, [Xn], #imm
  mov Xd, Xm                  mov Xd, #imm
  add Xd, Xn, #imm            sub Xd, Xn, #imm
  cmp Xn, Xm                  cmp Xn, #imm
  b <label>  b.<cond> <label>  bl <label>  blr Xn  br Xn
  cbz Xt, <label>  cbnz Xt, <label>  <label>:

This is source-only work for the 2.5.0 minimal tier; the kcc/elf.k freestanding
emission hook that consumes these encoded words is deferred until the build
path can run (see INLINE_ASM.md).
"""

import os
import re
import struct
import sys


class AsmError(Exception):
    pass


REGNUM = {"sp": 31, "xzr": 31, "wzr": 31, "fp": 29, "lr": 30}
for _i in range(31):
    REGNUM["x%d" % _i] = _i
    REGNUM["w%d" % _i] = _i

GPR64 = {"x%d" % i for i in range(31)} | {"xzr", "sp", "fp", "lr"}
GPR32 = {"w%d" % i for i in range(31)} | {"wzr"}

SYSREGS = {
    "currentel": (3, 0, 4, 2, 2),
    "daif": (3, 3, 4, 2, 1),
    "spsel": (3, 0, 4, 2, 0),
    "sp_el0": (3, 0, 4, 1, 0),
    "elr_el1": (3, 0, 4, 0, 1),
    "spsr_el1": (3, 0, 4, 0, 0),
    "esr_el1": (3, 0, 5, 2, 0),
    "far_el1": (3, 0, 6, 0, 0),
    "vbar_el1": (3, 0, 12, 0, 0),
    "tpidr_el1": (3, 0, 13, 0, 4),
    "mpidr_el1": (3, 0, 0, 0, 5),
    "midr_el1": (3, 0, 0, 0, 0),
    "cntvct_el0": (3, 3, 14, 0, 2),
}

PSTATE_IMM = {
    "daifset": (3, 6),
    "daifclr": (3, 7),
    "spsel": (0, 5),
}

BARRIER_OPTS = {
    "oshld": 1, "oshst": 2, "osh": 3,
    "nshld": 5, "nshst": 6, "nsh": 7,
    "ishld": 9, "ishst": 10, "ish": 11,
    "ld": 13, "st": 14, "sy": 15,
}

CONDS = {
    "eq": 0, "ne": 1, "cs": 2, "hs": 2, "cc": 3, "lo": 3, "mi": 4, "pl": 5,
    "vs": 6, "vc": 7, "hi": 8, "ls": 9, "ge": 10, "lt": 11, "gt": 12, "le": 13,
    "al": 14,
}

BARRIER_BASE = {"dmb": 0xD50330BF, "dsb": 0xD503309F}
ISB = 0xD5033FDF
FIXED_OPS = {
    "eret": 0xD69F03E0,
    "ret": 0xD65F03C0,
    "wfi": 0xD503207F,
    "wfe": 0xD503205F,
    "yield": 0xD503203F,
    "nop": 0xD503201F,
    "sev": 0xD503209F,
    "sevl": 0xD50320BF,
}

PH_RE = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)\}")


# ── aarch64 encoders (Slice B subset) ───────────────────────────────────────

def enc_mrs(rt, sr):
    op0, op1, crn, crm, op2 = sr
    return (0xD5300000 | ((op0 - 2) << 19) | (op1 << 16) | (crn << 12)
            | (crm << 8) | (op2 << 5) | rt)


def enc_msr_reg(sr, rt):
    op0, op1, crn, crm, op2 = sr
    return (0xD5100000 | ((op0 - 2) << 19) | (op1 << 16) | (crn << 12)
            | (crm << 8) | (op2 << 5) | rt)


def enc_msr_imm(field, imm):
    op1, op2 = PSTATE_IMM[field]
    return 0xD5000000 | (op1 << 16) | (4 << 12) | ((imm & 0xF) << 8) | (op2 << 5) | 31


def enc_svc(imm):
    return 0xD4000001 | ((imm & 0xFFFF) << 5)


def enc_stp_pre(rt1, rt2, rn, imm):
    return 0xA9800000 | (((imm // 8) & 0x7F) << 15) | (rt2 << 10) | (rn << 5) | rt1


def enc_ldp_post(rt1, rt2, rn, imm):
    return 0xA8C00000 | (((imm // 8) & 0x7F) << 15) | (rt2 << 10) | (rn << 5) | rt1


def enc_mov_imm(rd, imm):
    return 0xD2800000 | ((imm & 0xFFFF) << 5) | rd


def enc_mov_reg(rd, rm):
    if rd == 31 and rm == 31:
        raise AsmError("bad register pair in 'mov': sp, sp")
    if rd == 31:
        return 0x91000000 | (rm << 5) | 31        # add sp, Xm, #0
    return 0xAA0003E0 | (rm << 16) | rd           # orr Xd, xzr, Xm  (mov Xd, Xm)


def enc_add_imm(rd, rn, imm):
    return 0x91000000 | ((imm & 0xFFF) << 10) | (rn << 5) | rd


def enc_sub_imm(rd, rn, imm):
    return 0xD1000000 | ((imm & 0xFFF) << 10) | (rn << 5) | rd


def enc_cmp_xx(rn, rm):
    return 0xEB00001F | (rm << 16) | (rn << 5)


def enc_cmp_imm(rn, imm):
    return 0xF100001F | ((imm & 0xFFF) << 10) | (rn << 5)


def enc_br(reg):
    return 0xD61F0000 | (reg << 5)


def enc_blr(reg):
    return 0xD63F0000 | (reg << 5)


def enc_b_off(off_bytes):
    return 0x14000000 | ((off_bytes >> 2) & 0x3FFFFFF)


def enc_bl_off(off_bytes):
    return 0x94000000 | ((off_bytes >> 2) & 0x3FFFFFF)


def enc_bcond_off(cond, off_bytes):
    return 0x54000000 | (((off_bytes >> 2) & 0x7FFFF) << 5) | (cond & 0xF)


def enc_cbz_off(rt, off_bytes, nz=False):
    base = 0xB5000000 if nz else 0xB4000000
    return base | (((off_bytes >> 2) & 0x7FFFF) << 5) | rt


# ── parsing ─────────────────────────────────────────────────────────────────

def split_operands(s):
    out, depth, cur = [], 0, ""
    for ch in s:
        if ch == "[":
            depth += 1
        elif ch == "]":
            depth -= 1
        if ch == "," and depth == 0:
            out.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def extract_asm_blocks(src, filename):
    lines = src.splitlines()
    blocks = []
    i = 0
    while i < len(lines):
        if re.match(r"^\s*asm\s*\{\s*$", lines[i]):
            open_line = i + 1
            body = []
            i += 1
            while i < len(lines) and lines[i].strip() != "}":
                body.append((lines[i], i + 1))
                i += 1
            if i >= len(lines):
                raise AsmError("%s:%d: unterminated asm block" % (filename, open_line))
            blocks.append((open_line, body))
        i += 1
    return blocks


def parse_block(body, filename, start_line):
    bindings = {}   # name -> (direction, reg, lineno)
    clobbers = []   # (reg, lineno)
    raw_insns = []  # (text, lineno)
    labels = {}     # label -> instruction index
    for text, lineno in body:
        s = text.strip()
        if not s or s.startswith("//"):
            continue
        if s.startswith('"'):
            if not s.endswith('"') or len(s) < 2:
                raise AsmError("%s:%d: malformed instruction string" % (filename, lineno))
            ins = s[1:-1].strip()
            m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*):$", ins)
            if m:
                labels[m.group(1)] = len(raw_insns)
            else:
                raw_insns.append((ins, lineno))
            continue
        if "//" in s:
            s = s.split("//", 1)[0].strip()
        if not s:
            continue
        m = re.match(r"^(in|out)\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(\S+)$", s)
        if m:
            direction, name, reg = m.groups()
            if name in bindings:
                raise AsmError("%s:%d: binding mismatch: duplicate binding '%s'"
                               % (filename, lineno, name))
            if reg not in GPR64:
                raise AsmError("%s:%d: bad register '%s'" % (filename, lineno, reg))
            bindings[name] = (direction, reg, lineno)
            continue
        m = re.match(r"^clobber\s+(.+)$", s)
        if m:
            for r in [x.strip() for x in m.group(1).split(",")]:
                if not r:
                    continue
                if r not in GPR64 and r not in GPR32:
                    raise AsmError("%s:%d: bad register '%s'" % (filename, lineno, r))
                clobbers.append((r, lineno))
            continue
        raise AsmError("%s:%d: malformed asm block line: %s" % (filename, lineno, s))
    return bindings, clobbers, raw_insns, labels


def resolve_reg(tok, bindings, lineno, filename, want_dir=None):
    """Resolve a register token, enforcing named-binding direction."""
    if tok.startswith("{") and tok.endswith("}"):
        name = tok[1:-1]
        if name not in bindings:
            raise AsmError("%s:%d: binding mismatch: placeholder '{%s}' has no binding"
                           % (filename, lineno, name))
        direction, reg, _ = bindings[name]
        if want_dir is not None and direction != want_dir:
            raise AsmError(
                "%s:%d: binding mismatch: operand '%s' is an '%s' binding but this "
                "instruction position requires an '%s' binding"
                % (filename, lineno, name, direction, want_dir))
        return reg
    if tok not in GPR64:
        raise AsmError("%s:%d: bad register '%s'" % (filename, lineno, tok))
    return tok


def parse_imm(tok, lineno, filename, lo, hi, what):
    if not tok.startswith("#"):
        raise AsmError("%s:%d: expected immediate for %s, got '%s'"
                       % (filename, lineno, what, tok))
    try:
        v = int(tok[1:].strip(), 0)
    except ValueError:
        raise AsmError("%s:%d: bad immediate '%s'" % (filename, lineno, tok))
    if v < lo or v > hi:
        raise AsmError("%s:%d: immediate %s out of range [%d, %d]"
                       % (filename, lineno, tok, lo, hi))
    return v


def parse_mem(tok, lineno, filename):
    """Parse [Xn, #imm]! (pre) or [Xn] + imm (post) forms."""
    m = re.match(r"^\[([A-Za-z0-9]+),\s*#(-?(?:0x[0-9a-fA-F]+|\d+))\]!$", tok)
    if m:
        base = m.group(1)
        if base not in GPR64:
            raise AsmError("%s:%d: bad register '%s'" % (filename, lineno, base))
        return "pre", base, int(m.group(2), 0)
    m = re.match(r"^\[([A-Za-z0-9]+)\]$", tok)
    if m:
        base = m.group(1)
        if base not in GPR64:
            raise AsmError("%s:%d: bad register '%s'" % (filename, lineno, base))
        return "post", base, None
    raise AsmError("%s:%d: malformed memory operand '%s'" % (filename, lineno, tok))


def encode_instruction(ins, idx, bindings, labels, filename, lineno):
    parts = ins.split(None, 1)
    op = parts[0].lower()
    rest = parts[1].strip() if len(parts) > 1 else ""
    pc = idx * 4

    if op == "mrs":
        ops = split_operands(rest)
        if len(ops) != 2:
            raise AsmError("%s:%d: binding count mismatch: 'mrs' expects 2 operands, got %d"
                           % (filename, lineno, len(ops)))
        reg = resolve_reg(ops[0], bindings, lineno, filename, want_dir="out")
        if ops[1] not in SYSREGS:
            raise AsmError("%s:%d: unknown system register '%s'"
                           % (filename, lineno, ops[1]))
        return enc_mrs(REGNUM[reg], SYSREGS[ops[1]])

    if op == "msr":
        ops = split_operands(rest)
        if len(ops) != 2:
            raise AsmError("%s:%d: binding count mismatch: 'msr' expects 2 operands, got %d"
                           % (filename, lineno, len(ops)))
        first, second = ops
        if first in PSTATE_IMM and second.startswith("#"):
            imm = parse_imm(second, lineno, filename, 0, 15, "'msr %s'" % first)
            return enc_msr_imm(first, imm)
        if first in SYSREGS:
            reg = resolve_reg(second, bindings, lineno, filename, want_dir="in")
            return enc_msr_reg(SYSREGS[first], REGNUM[reg])
        if first.startswith("{"):
            raise AsmError("%s:%d: binding mismatch: 'msr' system register cannot be a "
                           "register binding '%s'" % (filename, lineno, first))
        if first in PSTATE_IMM:
            raise AsmError("%s:%d: binding mismatch: 'msr %s' requires an immediate, not '%s'"
                           % (filename, lineno, first, second))
        raise AsmError("%s:%d: unknown system register '%s'" % (filename, lineno, first))

    if op == "svc":
        if rest == "":
            return enc_svc(0)
        imm = parse_imm(rest, lineno, filename, 0, 0xFFFF, "'svc'")
        return enc_svc(imm)

    if op in FIXED_OPS:
        if rest:
            raise AsmError("%s:%d: binding count mismatch: '%s' takes no operands, got '%s'"
                           % (filename, lineno, op, rest))
        return FIXED_OPS[op]

    if op in ("dsb", "dmb"):
        if not rest:
            raise AsmError("%s:%d: binding count mismatch: '%s' expects an option, got none"
                           % (filename, lineno, op))
        opt = rest.strip().lower()
        if opt not in BARRIER_OPTS:
            raise AsmError("%s:%d: unknown barrier option '%s' for '%s'"
                           % (filename, lineno, opt, op))
        return BARRIER_BASE[op] | (BARRIER_OPTS[opt] << 8)

    if op == "isb":
        if rest and rest.strip().lower() != "sy":
            if rest.strip().lower() in BARRIER_OPTS:
                raise AsmError("%s:%d: 'isb' only supports the default 'sy' option"
                               % (filename, lineno))
            raise AsmError("%s:%d: unknown barrier option '%s' for 'isb'"
                           % (filename, lineno, rest.strip()))
        return ISB

    if op in ("stp", "ldp"):
        ops = split_operands(rest)
        nreg = len([o for o in ops if not o.startswith("[") and not o.startswith("#")])
        if op == "stp":
            if len(ops) != 3:
                raise AsmError("%s:%d: binding count mismatch: 'stp' expects 2 register "
                               "operands, got %d" % (filename, lineno, nreg))
            rt1 = resolve_reg(ops[0], bindings, lineno, filename)
            rt2 = resolve_reg(ops[1], bindings, lineno, filename)
            kind, base, imm = parse_mem(ops[2], lineno, filename)
            if kind != "pre":
                raise AsmError("%s:%d: 'stp' in this subset requires pre-index form "
                               "[Xn, #imm]!" % (filename, lineno))
            if imm % 8 != 0 or imm < -512 or imm > 504:
                raise AsmError("%s:%d: 'stp' offset %d must be a multiple of 8 in [-512, 504]"
                               % (filename, lineno, imm))
            return enc_stp_pre(REGNUM[rt1], REGNUM[rt2], REGNUM[base], imm)
        if len(ops) != 4:
            raise AsmError("%s:%d: binding count mismatch: 'ldp' expects 2 register "
                           "operands and a post-index memory operand, got %d"
                           % (filename, lineno, nreg))
        rt1 = resolve_reg(ops[0], bindings, lineno, filename)
        rt2 = resolve_reg(ops[1], bindings, lineno, filename)
        kind, base, _ = parse_mem(ops[2], lineno, filename)
        if kind != "post":
            raise AsmError("%s:%d: 'ldp' in this subset requires post-index form [Xn], #imm"
                           % (filename, lineno))
        imm = parse_imm(ops[3], lineno, filename, -512, 504, "'ldp'")
        if imm % 8 != 0:
            raise AsmError("%s:%d: 'ldp' offset %d must be a multiple of 8"
                           % (filename, lineno, imm))
        return enc_ldp_post(REGNUM[rt1], REGNUM[rt2], REGNUM[base], imm)

    if op == "mov":
        ops = split_operands(rest)
        if len(ops) != 2:
            raise AsmError("%s:%d: binding count mismatch: 'mov' expects 2 operands, got %d"
                           % (filename, lineno, len(ops)))
        rd = resolve_reg(ops[0], bindings, lineno, filename)
        if ops[1].startswith("#"):
            imm = parse_imm(ops[1], lineno, filename, 0, 0xFFFF, "'mov'")
            return enc_mov_imm(REGNUM[rd], imm)
        rm = resolve_reg(ops[1], bindings, lineno, filename)
        return enc_mov_reg(REGNUM[rd], REGNUM[rm])

    if op in ("add", "sub"):
        ops = split_operands(rest)
        if len(ops) != 3:
            raise AsmError("%s:%d: binding count mismatch: '%s' expects 3 operands, got %d"
                           % (filename, lineno, op, len(ops)))
        rd = resolve_reg(ops[0], bindings, lineno, filename)
        rn = resolve_reg(ops[1], bindings, lineno, filename)
        imm = parse_imm(ops[2], lineno, filename, 0, 4095, "'%s'" % op)
        if op == "add":
            return enc_add_imm(REGNUM[rd], REGNUM[rn], imm)
        return enc_sub_imm(REGNUM[rd], REGNUM[rn], imm)

    if op == "cmp":
        ops = split_operands(rest)
        if len(ops) != 2:
            raise AsmError("%s:%d: binding count mismatch: 'cmp' expects 2 operands, got %d"
                           % (filename, lineno, len(ops)))
        rn = resolve_reg(ops[0], bindings, lineno, filename)
        if ops[1].startswith("#"):
            imm = parse_imm(ops[1], lineno, filename, 0, 4095, "'cmp'")
            return enc_cmp_imm(REGNUM[rn], imm)
        rm = resolve_reg(ops[1], bindings, lineno, filename)
        return enc_cmp_xx(REGNUM[rn], REGNUM[rm])

    if op in ("blr", "br"):
        ops = split_operands(rest)
        if len(ops) != 1:
            raise AsmError("%s:%d: binding count mismatch: '%s' expects 1 operand, got %d"
                           % (filename, lineno, op, len(ops)))
        rn = resolve_reg(ops[0], bindings, lineno, filename)
        return enc_blr(REGNUM[rn]) if op == "blr" else enc_br(REGNUM[rn])

    if op in ("cbz", "cbnz"):
        ops = split_operands(rest)
        if len(ops) != 2:
            raise AsmError("%s:%d: binding count mismatch: '%s' expects 2 operands, got %d"
                           % (filename, lineno, op, len(ops)))
        rt = resolve_reg(ops[0], bindings, lineno, filename)
        if ops[1] not in labels:
            raise AsmError("%s:%d: unknown label '%s'" % (filename, lineno, ops[1]))
        off = labels[ops[1]] * 4 - pc
        return enc_cbz_off(REGNUM[rt], off, nz=(op == "cbnz"))

    if op == "b" or op.startswith("b.") or op == "bl":
        ops = split_operands(rest)
        if len(ops) != 1:
            raise AsmError("%s:%d: binding count mismatch: '%s' expects 1 label operand, got %d"
                           % (filename, lineno, op, len(ops)))
        if ops[0] not in labels:
            raise AsmError("%s:%d: unknown label '%s'" % (filename, lineno, ops[0]))
        off = labels[ops[0]] * 4 - pc
        if op == "b":
            return enc_b_off(off)
        if op == "bl":
            return enc_bl_off(off)
        cond = CONDS.get(op[2:])
        if cond is None:
            raise AsmError("%s:%d: unknown instruction '%s'" % (filename, lineno, op))
        return enc_bcond_off(cond, off)

    raise AsmError("%s:%d: unknown instruction '%s'" % (filename, lineno, op))


def compile_block(body, filename, open_line):
    bindings, clobbers, raw_insns, labels = parse_block(body, filename, open_line)
    clobber_names = set()
    for reg, _ in clobbers:
        clobber_names.add(reg)

    # Placeholder existence checks across all instructions first.
    for ins, lineno in raw_insns:
        for name in PH_RE.findall(ins):
            if name in clobber_names and name not in bindings:
                raise AsmError("%s:%d: binding mismatch: '{%s}' names a clobber, not a "
                               "named input/output binding" % (filename, lineno, name))
            if name not in bindings:
                raise AsmError("%s:%d: binding mismatch: placeholder '{%s}' has no binding"
                               % (filename, lineno, name))

    words = []
    for idx, (ins, lineno) in enumerate(raw_insns):
        try:
            words.append(encode_instruction(ins, idx, bindings, labels, filename, lineno))
        except AsmError:
            raise

    used = set()
    for ins, _ in raw_insns:
        for name in PH_RE.findall(ins):
            used.add(name)
    for name, (direction, reg, lineno) in bindings.items():
        if name not in used:
            raise AsmError("%s:%d: binding mismatch: binding '%s' is never referenced "
                           "by an instruction" % (filename, lineno, name))
    return words


def compile_source(path):
    src = open(path).read()
    blocks = extract_asm_blocks(src, path)
    if not blocks:
        raise AsmError("%s:1: no asm block found" % path)
    words = []
    for open_line, body in blocks:
        words.extend(compile_block(body, path, open_line))
    return words


FUNC_RE = re.compile(r"^\s*func\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)")


def enclosing_func(src, asm_line):
    """Find the Krypton function that owns the asm block opened at 1-based line."""
    lines = src.splitlines()
    for idx in range(min(asm_line, len(lines)) - 2, -1, -1):
        m = FUNC_RE.match(lines[idx])
        if m:
            name = m.group(1)
            params = m.group(2).strip()
            argc = 0 if not params else len([p for p in params.split(",") if p.strip()])
            return name, argc
    raise AsmError("<file>:%d: no enclosing func for asm block" % asm_line)


def lower_to_kir(path):
    """Lower validated asm blocks to the FREESTANDING IR consumed by elf.k.

    Each FUNC carries a single ASM line whose 8-hex-char tokens are the
    little-endian byte order of each encoded aarch64 word (elf.k appends
    them verbatim to .text).
    """
    src = open(path).read()
    blocks = extract_asm_blocks(src, path)
    if not blocks:
        raise AsmError("%s:1: no asm block found" % path)
    out = ["FREESTANDING"]
    for open_line, body in blocks:
        try:
            name, argc = enclosing_func(src, open_line)
            words = compile_block(body, path, open_line)
        except AsmError as e:
            msg = str(e)
            if msg.startswith("<file>:"):
                msg = path + msg[len("<file>"):]
            raise AsmError(msg)
        out.append("FUNC %s %d" % (name, argc))
        out.append("ASM " + " ".join(struct.pack("<I", w & 0xFFFFFFFF).hex() for w in words))
        out.append("END")
    return "\n".join(out) + "\n"


def main(argv):
    usage = ("usage: inline_asm_aarch64.py <fixture.k> [--out FILE | --kir FILE]\n")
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
        if kir_path:
            text = lower_to_kir(path)
        else:
            words = compile_source(path)
    except AsmError as e:
        sys.stderr.write("inline_asm: error: %s\n" % e)
        return 2
    if kir_path:
        with open(kir_path, "w") as f:
            f.write(text)
        print("inline-asm: OK %s -> %s (%d lines)" % (path, kir_path, len(text.splitlines())))
        return 0
    if out_path:
        with open(out_path, "wb") as f:
            for w in words:
                f.write(struct.pack("<I", w & 0xFFFFFFFF))
    for idx, w in enumerate(words):
        print("%04x: %08x" % (idx * 4, w & 0xFFFFFFFF))
    print("inline-asm: OK %s: %d instruction(s), %d bytes" % (path, len(words), len(words) * 4))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

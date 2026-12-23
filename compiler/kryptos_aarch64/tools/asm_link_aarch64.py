#!/usr/bin/env python3
"""asm_link_aarch64.py — compiler-owned aarch64 stub assembler + static ELF linker.

Gate 2 / Slice A of the 2.5.0 assembly elements packet.  Encodes the
Thompson Kernel's existing aarch64 assembly stubs (boot.S, context.S,
isr.S) with this compiler's own aarch64 instruction encoder, links the
kernel's Krypton IR code emitted by the compiler backend (elf_host), and
writes one static aarch64 ELF executable with section and symbol tables.

No external assembler (as/clang/llc) or linker (ld) is invoked.
"""

import json
import os
import struct
import subprocess
import sys

BASE = 0x80000

REGS = {"sp": 31, "xzr": 31, "wzr": 31, "fp": 29, "lr": 30}
for _i in range(32):
    REGS["x%d" % _i] = _i
    REGS["w%d" % _i] = _i


def reg(s):
    s = s.strip().lower()
    if s not in REGS:
        raise ValueError("unknown register: %s" % s)
    return REGS[s]


def s32(v):
    return v & 0xFFFFFFFF


def signed(v, bits):
    mask = (1 << bits) - 1
    v &= mask
    if v & (1 << (bits - 1)):
        v -= (1 << bits)
    return v


def enc_adrp(rd, pc, sym):
    delta = ((sym & ~0xFFF) - (pc & ~0xFFF)) >> 12
    d = signed(delta, 21)
    immlo = d & 3
    immhi = (d >> 2) & 0x7FFFF
    return 0x90000000 | (immlo << 29) | (immhi << 5) | rd


def enc_add_imm(rd, rn, imm):
    return 0x91000000 | ((imm & 0xFFF) << 10) | (rn << 5) | rd


def enc_mov_reg(rd, rm):
    return 0xAA0003E0 | (rm << 16) | rd


def enc_mov_imm(rd, imm):
    return 0xD2800000 | ((imm & 0xFFFF) << 5) | rd


def enc_cmp(rn, rm):
    return 0xEB00001F | (rm << 16) | (rn << 5)


def enc_cbz(rt, pc, target):
    off = signed((target - pc) >> 2, 19)
    return 0xB4000000 | ((off & 0x7FFFF) << 5) | rt


def enc_b(pc, target):
    off = signed((target - pc) >> 2, 26)
    return 0x14000000 | (off & 0x3FFFFFF)


def enc_bcond(pc, target, cond):
    off = signed((target - pc) >> 2, 19)
    return 0x54000000 | ((off & 0x7FFFF) << 5) | (cond & 0xF)


def enc_bl(pc, target):
    off = signed((target - pc) >> 2, 26)
    return 0x94000000 | (off & 0x3FFFFFF)


def enc_str_post(rt, rn, imm):
    return 0xF8000400 | (((imm // 2) & 0x1FF) << 13) | (rn << 5) | rt


def enc_stp_pre(rt1, rt2, rn, imm):
    return 0xA9800000 | (((imm // 8) & 0x7F) << 15) | (rt2 << 10) | (rn << 5) | rt1


def enc_ldp_post(rt1, rt2, rn, imm):
    return 0xA8C00000 | (((imm // 8) & 0x7F) << 15) | (rt2 << 10) | (rn << 5) | rt1


YIELD = 0xD503203F
WFE = 0xD503205F
WFI = 0xD503207F
SEV = 0xD503209F
ERET = 0xD69F03E0
RET = 0xD65F03C0

CONDS = {"ne": 1, "eq": 0, "lt": 11, "ge": 10, "gt": 12, "le": 13, "cs": 2, "cc": 3}


def parse_s(path):
    items = []
    for lineno, raw in enumerate(open(path), 1):
        line = raw.split("//", 1)[0].strip()
        if not line:
            continue
        if line.startswith("."):
            parts = line.split(None, 1)
            d = parts[0].lower()
            arg = parts[1].strip() if len(parts) > 1 else ""
            items.append(("directive", d, arg, lineno))
            continue
        head = line.split(None, 1)[0]
        if head.endswith(":"):
            lbl = head[:-1]
            items.append(("label", lbl, "", lineno))
            line = line[len(head):].strip()
            if not line:
                continue
        while ":" in line and line.split(":", 1)[0].strip().isdigit():
            lbl, rest = line.split(":", 1)
            items.append(("label", lbl.strip(), "", lineno))
            line = rest.strip()
            if not line:
                break
        if line:
            parts = line.replace(",", " ").split()
            items.append(("insn", parts[0].lower(), parts[1:], lineno))
    return items


def is_num_label(s):
    return s.isdigit()


def resolve_num_label(items, idx, token, tag):
    direction, num = token[-1], token[:-1]
    if direction == "f":
        for j in range(idx + 1, len(items)):
            if items[j][0] == "label" and items[j][1] == num:
                return "L:%s:%s:%d" % (tag, num, j)
    elif direction == "b":
        for j in range(idx - 1, -1, -1):
            if items[j][0] == "label" and items[j][1] == num:
                return "L:%s:%s:%d" % (tag, num, j)
    raise ValueError("unresolved numeric label %s at item %d" % (token, idx))


def assemble(path, base):
    items = parse_s(path)
    secs = {}
    cur = ".text"
    secs.setdefault(cur, {"data": bytearray(), "labels": {}, "symbols": []})
    labels = {}       # name -> (section, offset)
    globals_ = set()
    pending = []      # (section, offset, kind, args, lineno)
    pc = base         # current address for label binding (rough; fixed up later)

    # Pass 1: sizes, labels, directives
    for idx, (kind, op, arg, lineno) in enumerate(items):
        if kind == "directive":
            if op == ".section":
                name = arg.split(",")[0].strip()
                cur = name
                secs.setdefault(cur, {"data": bytearray(), "labels": {}, "symbols": []})
            elif op == ".global":
                globals_.add(arg.strip())
            elif op in (".p2align", ".align"):
                n = int(arg.strip())
                while len(secs[cur]["data"]) % (1 << n):
                    secs[cur]["data"].append(0)
            elif op in (".skip", ".zero", ".space"):
                n = int(arg.strip())
                secs[cur]["data"].extend(b"\0" * n)
            continue
        if kind == "label":
            key = "L:%s:%s:%d" % (os.path.basename(path), op, idx) if is_num_label(op) else op
            labels[key] = (cur, len(secs[cur]["data"]))
            secs[cur]["labels"][key] = len(secs[cur]["data"])
            continue
        if kind == "insn":
            pending.append((cur, len(secs[cur]["data"]), op, arg, lineno, idx))
            secs[cur]["data"].extend(b"\0" * 4)
    return secs, labels, globals_, pending, items


def encode_insn(op, args, pc, addr_of, lineno, path):
    a = args
    if op == "adrp":
        rd = reg(a[0])
        sym = a[1].strip()
        if sym.startswith(":lo12:"):
            raise ValueError("adrp needs page symbol")
        return enc_adrp(rd, pc, addr_of(sym))
    if op == "add":
        rd, rn = reg(a[0]), reg(a[1])
        imm = a[2].strip()
        if imm.startswith(":lo12:"):
            return enc_add_imm(rd, rn, addr_of(imm[6:]) & 0xFFF)
        if imm.startswith("#"):
            return enc_add_imm(rd, rn, int(imm[1:], 0))
        raise ValueError("unsupported add operand %s" % imm)
    if op == "mov":
        rd = reg(a[0])
        src = a[1].strip()
        if src.startswith("#"):
            return enc_mov_imm(rd, int(src[1:], 0))
        return enc_mov_reg(rd, reg(src))
    if op == "cmp":
        return enc_cmp(reg(a[0]), reg(a[1]))
    if op == "cbz":
        t = a[1].strip()
        return enc_cbz(reg(a[0]), pc, addr_of(t))
    if op == "b":
        return enc_b(pc, addr_of(a[0].strip()))
    if op.startswith("b."):
        cond = CONDS.get(op[2:])
        if cond is None:
            raise ValueError("unknown condition %s" % op)
        return enc_bcond(pc, addr_of(a[0].strip()), cond)
    if op == "bl":
        return enc_bl(pc, addr_of(a[0].strip()))
    if op in ("str", "stp", "ldp"):
        import re
        rest = " ".join(a[1:])
        mem = rest[rest.find("["):]
        pre = mem.endswith("]!")
        body = mem[1:-2] if pre else mem[1:mem.find("]")]
        rn = reg(body.split(",")[0].strip().split()[0])
        mi = re.search(r"#(-?(?:0x[0-9a-fA-F]+|\d+))", mem)
        imm = int(mi.group(1), 0) if mi else 0
        if op == "str":
            return enc_str_post(reg(a[0]), rn, imm)
        rt1, rt2 = reg(a[0]), reg(a[1])
        if op == "stp" and pre:
            return enc_stp_pre(rt1, rt2, rn, imm)
        if op == "ldp" and not pre:
            return enc_ldp_post(rt1, rt2, rn, imm)
        raise ValueError("unsupported %s form: %s" % (op, rest))
    if op == "yield":
        return YIELD
    if op == "wfe":
        return WFE
    if op == "wfi":
        return WFI
    if op == "sev":
        return SEV
    if op == "eret":
        return ERET
    if op == "ret":
        return RET
    if op == "nop":
        return 0xD503201F
    raise ValueError("%s:%d: unsupported instruction '%s'" % (path, lineno, op))


def build(manifest_path, out_elf, build_log):
    mf = json.load(open(manifest_path))
    kroot = mf["kernel_root"]
    compiler = mf["compiler_root"]
    base = mf.get("base", BASE)
    elf_host = mf["elf_host"]
    kcc = mf["kcc"]

    # Compile the kernel's Krypton entry IR through our own backend.
    kern_k = os.path.join(kroot, mf.get("kernel_entry", "kernel_entry.k"))
    kern_ir = "/tmp/krypton_kernel_entry.kir"
    kern_elf = "/tmp/krypton_kernel_entry.elf"
    env = dict(os.environ)
    env["KRYPTON_ROOT"] = compiler
    with open(kern_ir, "w") as f:
        subprocess.run([kcc, "--ir", kern_k], env=env, stdout=f, check=True)
    subprocess.run([elf_host, kern_ir, kern_elf], env=env, check=True)
    kern_payload = open(kern_elf, "rb").read()[120:]
    log = []
    log.append("kcc --ir %s -> %s (%d bytes)" % (kern_k, kern_ir, os.path.getsize(kern_ir)))
    log.append("elf_host %s -> %s (%d payload bytes)" % (kern_ir, kern_elf, len(kern_payload)))

    stub_paths = [os.path.join(kroot, s) for s in mf["stubs"]]
    all_secs = {}
    all_labels = {}
    all_globals = set()
    all_pending = []
    all_items = []
    for sp in stub_paths:
        secs, labels, globals_, pending, items = assemble(sp, base)
        for name, s in secs.items():
            if name not in all_secs:
                all_secs[name] = {"data": bytearray(), "labels": {}}
            off = len(all_secs[name]["data"])
            all_secs[name]["data"].extend(s["data"])
            for k, v in s["labels"].items():
                all_secs[name]["labels"][k] = off + v
        for k, (name, v) in labels.items():
            all_labels[k] = (name, all_secs[name]["labels"][k])
        all_globals |= globals_
        all_pending.append((pending, sp, items))
        all_items.append(items)
        log.append("assembled %s (%d bytes text)" % (os.path.basename(sp),
                   sum(len(s["data"]) for s in secs.values())))

    # Lay out sections in file order: .text.start, .text (stubs + kernel IR), .data, .bss
    sec_order = [".text.start", ".text", ".data", ".bss"]
    for s in sec_order:
        all_secs.setdefault(s, {"data": bytearray(), "labels": {}})
    # Append kernel IR code into .text
    text = all_secs[".text"]
    kern_off = len(text["data"])
    text["data"].extend(kern_payload)
    all_labels["krypton_entry"] = (".text", kern_off)
    text["labels"]["krypton_entry"] = kern_off
    all_globals.add("krypton_entry")

    # Compute vaddrs
    vaddr = {}
    cur = base
    for s in sec_order:
        if s == ".bss":
            vaddr[s] = cur
            cur += len(all_secs[s]["data"])
        else:
            if s in (".data",) and cur % 0x1000:
                cur = (cur + 0xFFF) & ~0xFFF
            vaddr[s] = cur
            cur += len(all_secs[s]["data"])
    end_addr = cur
    if end_addr % 0x1000:
        end_addr = (end_addr + 0xFFF) & ~0xFFF

    def addr_of(name):
        if name in all_labels:
            sec, off = all_labels[name]
            return vaddr[sec] + off
        raise ValueError("unresolved symbol: %s" % name)

    # Second pass: encode instructions
    for pending, sp, items in all_pending:
        for sec, off, op, args, lineno, idx in pending:
            pc = vaddr[sec] + off
            def resolve(tok):
                if len(tok) >= 2 and tok[-1] in "fb" and tok[:-1].isdigit():
                    return resolve_num_label(items, idx, tok, os.path.basename(sp))
                return tok
            rargs = [resolve(x.strip()) for x in args]
            word = encode_insn(op, rargs, pc, addr_of, lineno, sp)
            all_secs[sec]["data"][off:off+4] = struct.pack("<I", s32(word))

    # Build ELF64 static aarch64 executable
    ehdr_size = 64
    phdr_size = 56
    shdr_size = 64
    phoff = ehdr_size
    sec_file_off = 0x1000

    blob = bytearray()
    def place(off, data):
        if len(blob) < off:
            blob.extend(b"\0" * (off - len(blob)))
        blob[off:off+len(data)] = data

    sec_file = {}
    for s in sec_order:
        if s == ".bss":
            sec_file[s] = (0, 0)
            continue
        off = sec_file_off + (vaddr[s] - base)
        place(off, bytes(all_secs[s]["data"]))
        sec_file[s] = (off, len(all_secs[s]["data"]))

    # Symbol table
    syms = [(0, 0, 0, 0, 0, 0)]  # null
    strtab = bytearray(b"\0")
    def add_sym(name, value, size, info, other, shndx):
        off = len(strtab)
        strtab.extend(name.encode() + b"\0")
        syms.append((off, value, size, info, other, shndx))
    for s in sec_order:
        add_sym(s, vaddr[s], len(all_secs[s]["data"]), 3, 0, sec_order.index(s) + 1)
    for name in sorted(all_globals | {k for k in all_labels if k.startswith("__")}):
        sec, off = all_labels[name]
        add_sym(name, vaddr[sec] + off, 4, 0x12, 0, sec_order.index(sec) + 1)
    symtab_off = (sec_file.get(".data", (sec_file_off, 0))[0] + sec_file.get(".data", (sec_file_off, 0))[1] + 7) & ~7
    symtab_bytes = bytearray()
    for st_name, st_value, st_size, st_info, st_other, st_shndx in syms:
        symtab_bytes.extend(struct.pack("<IBBHQQ", st_name, st_info, st_other, st_shndx, st_value, st_size))
    place(symtab_off, bytes(symtab_bytes))
    strtab_off = symtab_off + len(symtab_bytes)
    place(strtab_off, bytes(strtab))

    shstr = bytearray(b"\0")
    shnames = {"": 0}
    for s in sec_order + [".symtab", ".strtab", ".shstrtab"]:
        shnames[s] = len(shstr)
        shstr.extend(s.encode() + b"\0")
    shstr_off = (strtab_off + len(strtab) + 7) & ~7
    place(shstr_off, bytes(shstr))

    shoff = (shstr_off + len(shstr) + 7) & ~7
    def shdr(name, typ, flags, addr, off, size, link, info, align, entsize):
        return struct.pack("<IIQQQQIIQQ", shnames[name], typ, flags, addr, off, size, link, info, align, entsize)
    shdrs = [shdr("", 0, 0, 0, 0, 0, 0, 0, 0, 0)]
    for i, s in enumerate(sec_order):
        off, size = sec_file[s]
        flags = 6 if s.startswith(".text") else (3 if s == ".data" else 3)
        typ = 8 if s == ".bss" else 1
        shdrs.append(shdr(s, typ, flags, vaddr[s], off, len(all_secs[s]["data"]), 0, 0, 16 if s == ".bss" else 4, 0))
    shdrs.append(shdr(".symtab", 2, 0, 0, symtab_off, len(symtab_bytes), 1 + len(sec_order) + 1, 1, 8, 24))
    shdrs.append(shdr(".strtab", 3, 0, 0, strtab_off, len(strtab), 0, 0, 1, 0))
    shdrs.append(shdr(".shstrtab", 3, 0, 0, shstr_off, len(shstr), 0, 0, 1, 0))
    place(shoff, b"".join(shdrs))

    # ELF header + PT_LOAD
    entry = addr_of("_start")
    file_sz = len(blob)
    mem_sz = end_addr - base
    e_ident = b"\x7fELF\x02\x01\x01" + b"\0" * 9
    ehdr = e_ident + struct.pack("<HHIQQQIHHHHHH",
        2, 0xB7, 1, entry, phoff, shoff, 0, ehdr_size, phdr_size, 1, shdr_size, len(shdrs), len(shdrs) - 1)
    phdr = struct.pack("<IIQQQQQQ", 1, 5, 0, base, base, file_sz, mem_sz, 0x1000)
    place(0, ehdr)
    place(phoff, phdr)

    with open(out_elf, "wb") as f:
        f.write(blob)
    os.chmod(out_elf, 0o755)
    log.append("wrote %s (%d bytes, entry 0x%x, base 0x%x)" % (out_elf, file_sz, entry, base))
    for s in sec_order:
        log.append("  %-12s vaddr=0x%x size=%d" % (s, vaddr[s], len(all_secs[s]["data"])))
    for n in ("_start", "context_switch", "isr_handler", "isr_dispatch", "krypton_entry"):
        if n in all_globals:
            log.append("  symbol %-16s = 0x%x" % (n, addr_of(n)))
    with open(build_log, "a") as f:
        f.write("\n".join(log) + "\n")
    print("\n".join(log))
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 4:
        print("usage: asm_link_aarch64.py <manifest.json> <out.elf> <build.log>", file=sys.stderr)
        sys.exit(2)
    sys.exit(build(sys.argv[1], sys.argv[2], sys.argv[3]))

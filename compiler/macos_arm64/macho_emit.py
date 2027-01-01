#!/usr/bin/env python3
"""
macho_emit.py — Krypton IR → arm64 Mach-O assembly converter.

Reads .kir (Krypton IR) text, emits arm64 assembly (.s).
Output is assembled with: clang -arch arm64 <file.s> -o <binary> -L. -lkrt

Value convention (matches krt.c):
  - int64_t values; Values < 2^40 are integers; values >= 2^40 are char* string pointers

Memory model:
  - x19 = Krypton runtime stack pointer (malloc'd buffer, separate from C stack sp)
  - x29 = frame pointer (set to sp at function entry, used for locals via fixed offsets)
  - sp = C stack pointer (used only by C functions called via bl)

Krypton locals are allocated on x19 (not sp), so C function calls cannot
overwrite them. x19 is callee-saved in AAPCS64, so C functions preserve it.
"""

import sys

STR_COUNTER = 0
LABEL_COUNTER = 0

out_lines = []
_global_index = {}
_global_names_out = []
str_decls = []


def new_str_label():
    global STR_COUNTER
    STR_COUNTER += 1
    return f"L_str{STR_COUNTER - 1}"


def new_ir_label():
    global LABEL_COUNTER
    LABEL_COUNTER += 1
    return f"L_kr{LABEL_COUNTER - 1}"


def emit(line):
    out_lines.append(line)


def emit_str(s):
    global str_decls
    label = new_str_label()
    escaped = s.replace("\\", "\\\\").replace('"', '\\"')
    str_decls.append(f'{label}:')
    str_decls.append(f'    .asciz "{escaped}"')
    emit(f'    adrp x0, {label}@PAGE')
    emit(f'    add x0, x0, {label}@PAGEOFF')
    emit(f'    str x0, [x19, #-16]!')


def emit_int(n):
    n = int(n)
    # movz/movk for arbitrary 64-bit values (mov only supports logical immediates)
    emit(f'    movz x0, #{n & 0xffff}, lsl #0')
    if n > 0xffff:
        emit(f'    movk x0, #{(n >> 16) & 0xffff}, lsl #16')
    if n > 0xffffffff:
        emit(f'    movk x0, #{(n >> 32) & 0xffff}, lsl #32')
    if n > 0xffffffffffff:
        emit(f'    movk x0, #{(n >> 48) & 0xffff}, lsl #48')
    emit(f'    str x0, [x19, #-16]!')


def pop_to_reg(reg):
    emit(f'    ldr {reg}, [x19], #16')


def push_from_reg(reg):
    emit(f'    str {reg}, [x19, #-16]!')


def emit_save_callee_saved():
    """Save x19-x28 on C stack before calling a C function via bl.

    x19 is the Krypton stack pointer, x28 is the Krypton frame base.
    System libraries may not strictly honor AAPCS64 callee-saved rules,
    so we defensively save/restore around every bl to a C function."""
    emit(f'    stp x19, x20, [sp, #-16]!')
    emit(f'    stp x21, x22, [sp, #-16]!')
    emit(f'    stp x23, x24, [sp, #-16]!')
    emit(f'    stp x25, x26, [sp, #-16]!')
    emit(f'    stp x27, x28, [sp, #-16]!')


def emit_restore_callee_saved():
    """Restore x19-x28 from C stack after a C function call returns."""
    emit(f'    ldp x27, x28, [sp], #16')
    emit(f'    ldp x25, x26, [sp], #16')
    emit(f'    ldp x23, x24, [sp], #16')
    emit(f'    ldp x21, x22, [sp], #16')
    emit(f'    ldp x19, x20, [sp], #16')


def emit_store_local(local_table, sname):
    """Pop value from runtime stack and store to local slot."""
    if sname in _global_index:
        gi = _global_index[sname]
        pop_to_reg('x0')
        emit(f'    adrp x1, _krypton_globals@PAGE')
        emit(f'    add x1, x1, _krypton_globals@PAGEOFF')
        off = gi * 8
        if off <= 32760:
            emit(f'    str x0, [x1, #{off}]')
        else:
            emit(f'    add x1, x1, #{off}')
            emit(f'    str x0, [x1]')
        return
    idx = local_table.index(sname) if sname in local_table else -1
    if idx < 0:
        emit(f'    // UNKNOWN local/global: {sname}')
        pop_to_reg('x0')
        return
    soff = 16 * (idx + 1)
    pop_to_reg('x0')
    if soff <= 256:
        emit(f'    stur x0, [x28, #-{soff}]')
    else:
        emit(f'    sub x1, x28, #{soff}')
        emit(f'    str x0, [x1]')


def emit_load_local(local_table, lname):
    """Load local slot and push onto runtime stack."""
    if lname in _global_index:
        gi = _global_index[lname]
        emit(f'    adrp x1, _krypton_globals@PAGE')
        emit(f'    add x1, x1, _krypton_globals@PAGEOFF')
        off = gi * 8
        if off <= 32760:
            emit(f'    ldr x0, [x1, #{off}]')
        else:
            emit(f'    add x1, x1, #{off}')
            emit(f'    ldr x0, [x1]')
        push_from_reg('x0')
        return
    idx = local_table.index(lname) if lname in local_table else -1
    if idx < 0:
        emit(f'    // UNKNOWN local/global: {lname}')
        emit(f'    mov x0, #0')
        push_from_reg('x0')
        return
    loff = 16 * (idx + 1)
    if loff <= 256:
        emit(f'    ldur x0, [x28, #-{loff}]')
    else:
        emit(f'    sub x1, x28, #{loff}')
        emit(f'    ldr x0, [x1]')
    push_from_reg('x0')


def process_ir(ir_text):
    global out_lines, str_decls
    global _func_counter, _func_map, _label_counter, _label_map
    _func_counter = 0
    _func_map = {}
    _label_counter = 0
    _label_map = {}
    current_func = ""
    local_funcs = set()

    def func_name(cname):
        global _func_counter
        if cname not in _func_map:
            _func_counter += 1
            _func_map[cname] = f'{cname}_{_func_counter}'
        return _func_map[cname]

    def label_name(lname):
        global _label_counter
        key = f'{current_func}::{lname}'
        if key not in _label_map:
            _label_counter += 1
            prefix = f'{current_func}__' if current_func else ''
            _label_map[key] = f'{prefix}{lname}_{_label_counter}'
        return _label_map[key]

    lines = ir_text.split('\n')
    i = 0
    n = len(lines)

    func_frame_slots = {}
    func_locals = {}  # fname -> set of local/param names
    global_names = []
    global_name_set = set()
    # Pre-scan: collect all locally-defined function names so CALL/FUNCPTR
    # can reference them even if they appear before their FUNC definition.
    # Also count PARAM+LOCAL slots per function for frame allocation.
    _cur = None
    _count = 0
    _cur_locals = set()
    for line in lines:
        if line.startswith('FUNC '):
            if _cur is not None:
                func_frame_slots[_cur] = _count
                func_locals[_cur] = _cur_locals
            parts = line[5:].split(' ', 1)
            _cur = parts[0]
            local_funcs.add(_cur)
            _count = 0
            _cur_locals = set()
        elif line.startswith('PARAM '):
            _count += 1
            _cur_locals.add(line[6:])
        elif line.startswith('LOCAL '):
            _count += 1
            _cur_locals.add(line[6:])
    if _cur is not None:
        func_frame_slots[_cur] = _count
        func_locals[_cur] = _cur_locals
    # second pass: collect globals (LOAD/STORE names not local in their function)
    _cur = None
    for line in lines:
        if line.startswith('FUNC '):
            _cur = line[5:].split(' ', 1)[0]
        elif line.startswith('STORE ') or line.startswith('LOAD '):
            nm = line[6:] if line.startswith('STORE ') else line[5:]
            lset = func_locals.get(_cur, set())
            if nm not in lset and nm not in global_name_set:
                global_name_set.add(nm)
                global_names.append(nm)

    global _global_index, _global_names_out
    _global_index = {name:i for i,name in enumerate(global_names)}
    _global_names_out = global_names

    local_table = []
    param_table = []
    param_count = 0
    _seen_funcs = set()

    while i < n:
        line = lines[i]
        i += 1
        if not line or line.startswith(';'):
            continue

        if line.startswith('LABEL '):
            lname = line[6:]
            emit(f'{label_name(lname)}:')
            continue

        if line.startswith('FUNC '):
            rest = line[5:]
            parts = rest.split(' ', 1)
            fname = parts[0]
            argc_str = parts[1] if len(parts) > 1 else '0'
            fargc = int(argc_str)
            if fname in _seen_funcs:
                # dedup: keep first definition per function (multi-import)
                while i < n:
                    l2 = lines[i]; i += 1
                    if l2 == 'END':
                        break
                continue
            _seen_funcs.add(fname)
            if fname == '__main__':
                # Entry point: __kr_main runs the Krypton top-level body
                # C main() in krt.c sets argc/argv then calls _kr_main()
                # On macOS, C symbol _kr_main → assembler __kr_main
                emit(f'    .globl __kr_main')
                emit('__kr_main:')
                # C prologue: save x29/x30 on C stack
                emit(f'    stp x29, x30, [sp, #-16]!')
                emit(f'    mov x29, sp')
                # Allocate Krypton runtime stack on heap via fixed buffer
                # x19 = stack pointer = krypton_stack_top (end of buffer).
                emit(f'    adrp x0, _krypton_stack_top@PAGE')
                emit(f'    add x0, x0, _krypton_stack_top@PAGEOFF')
                emit(f'    ldr x0, [x0]')
                emit(f'    mov x19, x0')
                # Per-call frame: x28 = frame base, locals at negative offsets.
                frame_slots = func_frame_slots.get(fname, 0)
                frame_reserve = 16 * frame_slots + 32
                emit(f'    mov x28, x19')
                if frame_reserve > 4095:
                    emit(f'    mov x9, #{frame_reserve}')
                    emit(f'    sub x19, x19, x9')
                else:
                    emit(f'    sub x19, x19, #{frame_reserve}')
            else:
                # Strip leading/trailing underscores for C symbol name
                cname = fname.strip('_')
                # Use original fname for cache key so get_ and get don't collide
                uniq = func_name(fname)
                emit(f'    .globl _kr_{uniq}')
                emit(f'_kr_{uniq}:')
                # C prologue
                emit(f'    stp x29, x30, [sp, #-16]!')
                emit(f'    mov x29, sp')
                # Per-call frame: x28 = frame base (current expr stack top),
                # locals at negative offsets from x28. x19 moves below locals
                # for the expression stack. Caller saves/restores x19,x28.
                frame_slots = func_frame_slots.get(fname, 0)
                frame_reserve = 16 * frame_slots + 32
                emit(f'    mov x28, x19')
                if frame_reserve > 4095:
                    emit(f'    mov x9, #{frame_reserve}')
                    emit(f'    sub x19, x19, x9')
                else:
                    emit(f'    sub x19, x19, #{frame_reserve}')
            # Reset per-function state
            current_func = fname
            local_funcs.add(fname)
            local_table = []
            param_table = []
            param_count = fargc
            param_slot_idx = 0

        elif line.startswith('PARAM '):
            pname = line[6:]
            param_table.append(pname)
            local_table.append(pname)
            # Store param from register to local slot on x28 stack
            # (only first 8 args are in registers x0-x7)
            if param_slot_idx < fargc and param_slot_idx < 8:
                soff = 16 * (param_slot_idx + 1)
                reg = ['x0', 'x1', 'x2', 'x3', 'x4', 'x5', 'x6', 'x7'][param_slot_idx]
                if soff <= 256:
                    emit(f'    stur {reg}, [x28, #-{soff}]')
                else:
                    emit(f'    sub x9, x28, #{soff}')
                    emit(f'    str {reg}, [x9]')
            param_slot_idx += 1

        elif line.startswith('LOCAL '):
            lname = line[6:]
            if lname not in local_table:
                local_table.append(lname)
                emit(f'    sub x19, x19, #16')
            # else: re-declaration (e.g. inside loop) - skip

        elif line.startswith('STORE '):
            sname = line[6:]
            emit_store_local(local_table, sname)

        elif line.startswith('LOAD '):
            lname = line[5:]
            emit_load_local(local_table, lname)

        elif line.startswith('PUSH "'):
            s = line[6:-1]
            emit_str(s)

        elif line.startswith('PUSH '):
            nstr = line[5:]
            try:
                nval = int(nstr)
                emit_int(nval)
            except ValueError:
                emit(f'    // UNKNOWN PUSH: {nstr}')
                emit_int(0)

        elif line == 'RETURN':
            pop_to_reg('x0')
            emit(f'    ldp x29, x30, [sp], #16')
            emit(f'    ret')

        elif line == 'END':
            if current_func == '__main__':
                # exit(0) syscall on arm64 macOS: syscall 1
                emit(f'    mov x0, #0')
                emit(f'    mov x16, #1')
                emit(f'    svc #0')
            else:
                emit(f'    mov w0, #0')
                emit(f'    ldp x29, x30, [sp], #16')
                emit(f'    ret')

        elif line == 'POP':
            pop_to_reg('x0')

        elif line == 'ADD':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_add')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line == 'SUB':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit(f'    sub x0, x0, x1')
            push_from_reg('x0')

        elif line == 'MUL':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit(f'    mul x0, x0, x1')
            push_from_reg('x0')

        elif line == 'DIV':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit(f'    sdiv x0, x0, x1')
            push_from_reg('x0')

        elif line == 'MOD':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit(f'    sdiv x2, x0, x1')
            emit(f'    msub x0, x2, x1, x0')
            push_from_reg('x0')

        elif line == 'EQ':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_eq')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line == 'NEQ':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_neq')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line == 'LT':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_lt')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line == 'GT':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_gt')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line == 'LTE':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_lte')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line == 'GTE':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_gte')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line == 'NEG':
            pop_to_reg('x0')
            emit(f'    neg x0, x0')
            push_from_reg('x0')

        elif line == 'NOT':
            pop_to_reg('x0')
            emit(f'    cmp x0, #0')
            emit(f'    cset x0, eq')
            push_from_reg('x0')

        elif line.startswith('JUMP '):
            label = line[5:]
            emit(f'    b {label_name(label)}')

        elif line.startswith('JUMPIFNOT '):
            label = line[10:]
            emit(f'    cbz x0, {label_name(label)}')

        elif line.startswith('JUMPIF '):
            label = line[7:]
            emit(f'    cbnz x0, {label_name(label)}')

        elif line.startswith('LABEL '):
            label = line[6:]
            emit(f'{label_name(label)}:')

        elif line == 'TRY':
            emit(f'    // TRY — no-op')
        elif line == 'ENDTRY':
            emit(f'    // ENDTRY — no-op')

        elif line.startswith('FUNCPTR '):
            fname = line[8:]
            if fname in local_funcs:
                uniq = func_name(fname)
                emit(f'    adrp x0, _kr_{uniq}@PAGE')
                emit(f'    add x0, x0, _kr_{uniq}@PAGEOFF')
            else:
                emit(f'    adrp x0, _{fname}@PAGE')
                emit(f'    add x0, x0, _{fname}@PAGEOFF')
            push_from_reg('x0')

        elif line == 'CAT':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_concat')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line == 'INDEX':
            pop_to_reg('x1')
            pop_to_reg('x0')
            emit_save_callee_saved()
            emit(f'    bl _krt_index')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line.startswith('BUILTIN '):
            parts = line.split(' ')
            bname = parts[1]
            argc = int(parts[2]) if len(parts) > 2 else 0
            regs = ['x0', 'x1', 'x2', 'x3', 'x4', 'x5', 'x6', 'x7']
            for j in range(min(argc, len(regs))):
                pop_to_reg(regs[j])
            # Reorder args for C convention (pop order is LIFO, reverse pairs)
            for ii in range(argc // 2):
                j = argc - 1 - ii
                emit(f'    mov x9, x{ii}')
                emit(f'    mov x{ii}, x{j}')
                emit(f'    mov x{j}, x9')
            emit_save_callee_saved()
            cname = 'krt_' + bname
            if cname == 'krt_print':
                cname = 'krt_kp'
            emit(f'    bl _krt_{cname[4:]}')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line.startswith('CALL '):
            parts = line.split(' ')
            cname = parts[1]
            argc = int(parts[2]) if len(parts) > 2 else 0
            regs = ['x0', 'x1', 'x2', 'x3', 'x4', 'x5', 'x6', 'x7']
            for j in range(min(argc, len(regs))):
                pop_to_reg(regs[j])
            # Reorder args for C convention (pop order is LIFO, reverse pairs)
            for ii in range(argc // 2):
                j = argc - 1 - ii
                emit(f'    mov x9, x{ii}')
                emit(f'    mov x{ii}, x{j}')
                emit(f'    mov x{j}, x9')
            emit_save_callee_saved()
            if cname in local_funcs:
                emit(f'    bl _kr_{func_name(cname)}')
            else:
                emit(f'    bl _{cname}')
            emit_restore_callee_saved()
            push_from_reg('x0')

        elif line.startswith('LABEL '):
            lname = line[6:]
            emit(f'{label_name(lname)}:')

        else:
            emit(f'    // UNKNOWN: {line[:80]}')

    return '\n'.join(out_lines), '\n'.join(str_decls)


def main():
    if len(sys.argv) < 3:
        print(f"Usage: {sys.argv[0]} <input.kir> <output.s>", file=sys.stderr)
        sys.exit(1)

    in_file = sys.argv[1]
    out_file = sys.argv[2]

    with open(in_file, 'r') as f:
        ir_text = f.read()

    asm, strs = process_ir(ir_text)

    full = asm
    if strs:
        full += '\n    .section __TEXT,__cstring,cstring_literals\n'
        full += strs + '\n'
    if _global_names_out:
        gsize = max(8, len(_global_names_out) * 8)
        full += '\n    .section __DATA,__common\n'
        full += '    .globl _krypton_globals\n'
        full += '    .p2align 3\n'
        full += '_krypton_globals:\n'
        full += f'    .zero {gsize}\n'

    with open(out_file, 'w') as f:
        f.write(full)

    print(f"macho_emit: wrote {out_file}", file=sys.stderr)


if __name__ == '__main__':
    main()
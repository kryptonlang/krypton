# Linux x86-64 GC runtime — port of the macOS/Windows algorithm.
# Development artifact: assembled to raw bytes and embedded in linux_x86/elf.k.
# Regenerate the embedded hex blob whenever this file changes.
#
# Metadata (absolute address stored in gc_base_slot, patched at build time):
#   +0   alloc_total      +8   alloc_count    +16  alloc_limit
#   +24  alloc_head       +32  free_head      +40  shadow_count
#   +48  threshold        +56  since          +64  heap_base
#   +72  heap_start       +80  heap_end       +88  free_count
#   +96  stack_base       +104 globals_base   +112 globals_end
#   +120 heap_top         +128 live_count     +136 mark_count
#
# Block: [header+0]=next, [header+8]=size|mark(bit63), payload=header+16.

.intel_syntax noprefix
.text
.globl gc_blob
gc_blob:

# ── kr_alloc wrapper ─────────────────────────────────────────────────────
# Preserves every register except RAX (payload) and R15 (bump pointer).
kr_alloc:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    call rt_alloc
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

# ── rt_alloc ─────────────────────────────────────────────────────────────
# RDI = user size. Returns RAX = payload. Clobbers scratch freely; the
# wrapper above preserves caller registers. R15 is the bump pointer.
rt_alloc:
    lea r11, [rip+gc_base_slot]
    mov r11, [r11]
    lea rax, [rdi+7]
    and rax, -8
    mov r10, rax                    # aligned size
    inc qword ptr [r11+8]           # alloc_count
    add qword ptr [r11], rax        # alloc_total
    # soft limit → exit(99)
    mov rax, [r11+16]
    test rax, rax
    jz .freelist
    cmp rax, [r11]
    jae .freelist
    mov eax, 60
    mov edi, 99
    syscall
.freelist:
    mov rax, [r11+32]               # free_head
    test rax, rax
    jz .bump
    xor r9, r9                      # prev
    mov r8d, 64                     # bounded first-fit walk
.fl_loop:
    test rax, rax
    jz .bump
    mov rcx, [rax+8]
    btr rcx, 63                     # ignore stale mark
    cmp rcx, r10
    jae .fl_hit
    mov r9, rax
    mov rax, [rax]
    dec r8
    jnz .fl_loop
    jmp .bump
.fl_hit:
    mov rdx, [rax]                  # next free node
    test r9, r9
    jz .fl_head
    mov [r9], rdx
    jmp .fl_linked
.fl_head:
    mov [r11+32], rdx
.fl_linked:
    dec qword ptr [r11+88]          # free_count
    mov [rax+8], r10                # new size_flags (mark clear)
    mov rcx, [r11+24]
    mov [rax], rcx
    mov [r11+24], rax
    inc qword ptr [r11+128]         # live_count
    lea rax, [rax+16]
    jmp .tail
.bump:
    mov rax, r15
    lea r15, [r15+r10+16]
    cmp r15, [r11+80]               # heap_end
    jbe .bump_ok
    mov eax, 60
    mov edi, 99
    syscall
.bump_ok:
    mov [rax+8], r10
    mov rcx, [r11+24]
    mov [rax], rcx
    mov [r11+24], rax
    inc qword ptr [r11+128]         # live_count
    mov [r11+120], r15              # heap_top (tight mark bound)
    lea rax, [rax+16]
.tail:
    inc qword ptr [r11+56]          # since
    mov rcx, [r11+48]               # threshold
    test rcx, rcx
    jz .done
    mov rdx, [r11+56]
    cmp rdx, rcx
    jb .done
    push rax                        # safepoint: result is a root
    call gc_collect
    pop rax
    mov qword ptr [r11+56], 0
.done:
    ret

# ── gc_collect ───────────────────────────────────────────────────────────
# Mark + sweep. Returns swept count in RAX. Preserves all other registers.
gc_collect:
    call gc_mark
    call gc_sweep
    ret

# ── gc_mark ──────────────────────────────────────────────────────────────
# Conservative scan of [rsp, stack_base) and [globals_base, globals_end).
# Returns mark count in RAX.
gc_mark:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    lea r11, [rip+gc_base_slot]
    mov r11, [r11]
    xor r12, r12                    # mark_count
    mov r13, rsp
    mov r14, [r11+96]               # stack_base
.stack_loop:
    cmp r13, r14
    jae .glob_setup
    mov rax, [r13]
    call mark_one
    add r13, 8
    jmp .stack_loop
.glob_setup:
    mov r13, [r11+104]              # globals_base
    mov r14, [r11+112]              # globals_end
.glob_loop:
    cmp r13, r14
    jae .mark_done
    mov rax, [r13]
    call mark_one
    add r13, 8
    jmp .glob_loop
.mark_done:
    mov [r11+136], r12              # mark_count
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

mark_one:
    mov rcx, [r11+72]               # heap_start
    cmp rax, rcx
    jb .mno
    mov rcx, [r11+120]              # heap_top
    cmp rax, rcx
    jae .mno
    sub rax, 8                      # &size_flags
    bt qword ptr [rax], 63
    jc .mno
    bts qword ptr [rax], 63
    inc r12
.mno:
    ret

# ── gc_sweep ─────────────────────────────────────────────────────────────
# Walk alloc list; unmarked nodes move to free_head (reusable), marked nodes
# have their bit cleared. Returns swept count in RAX.
gc_sweep:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    lea r11, [rip+gc_base_slot]
    mov r11, [r11]
    mov r13, [r11+24]               # current
    lea r14, [r11+24]               # address of previous link
    xor r12, r12                    # swept
.sw_loop:
    test r13, r13
    jz .sw_done
    mov rax, [r13+8]
    test rax, rax
    js .sw_keep                     # bit63 set → marked
    mov r10, [r13]                  # save next before overwriting
    mov [r14], r10
    mov rdx, [r11+32]               # old free_head
    mov [r13], rdx
    mov [r11+32], r13
    dec qword ptr [r11+128]         # live_count
    inc qword ptr [r11+88]          # free_count
    inc r12
    mov r13, r10
    jmp .sw_loop
.sw_keep:
    btr qword ptr [r13+8], 63
    mov r14, r13
    mov r13, [r13]
    jmp .sw_loop
.sw_done:
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

.align 8
gc_base_slot:
    .quad 0

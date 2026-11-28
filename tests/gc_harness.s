.intel_syntax noprefix
.bss
.align 16
gc_globals: .zero 256
.align 8
rootA: .quad 0
rootB: .quad 0
rootEnd: .quad 0
cSaved: .quad 0
.text
.globl _start
_start:
    mov r12, rsp
    # heap 64 MiB
    mov eax, 9; xor edi, edi; mov esi, 0x4000000; mov edx, 3
    mov r10d, 0x22; mov r8, -1; xor r9d, r9d; syscall
    mov r14, rax
    # patch base slot
    lea rdi, [rip+gc_blob]; and rdi, -4096
    mov esi, 0x10000; mov edx, 7; mov eax, 10; syscall
    lea rax, [rip+gc_globals]
    lea rdi, [rip+gc_base_slot]
    mov [rdi], rax
    # metadata
    lea r11, [rip+gc_globals]
    mov [r11+0], r14
    lea rax, [r14+0x1000]
    mov [r11+64], rax
    mov [r11+72], rax
    lea rax, [r14+0x4000000]
    mov [r11+80], rax
    mov [r11+96], r12
    lea rax, [rip+rootA]
    mov [r11+104], rax
    lea rax, [rip+rootEnd]
    mov [r11+112], rax
    mov rax, [r11+72]
    mov [r11+120], rax
    mov r15, [r11+72]
    # A, B rooted; C unrooted
    mov edi, 16; call kr_alloc; mov [rip+rootA], rax
    mov edi, 16; call kr_alloc; mov [rip+rootB], rax
    mov edi, 100; call kr_alloc; mov [rip+cSaved], rax
    xor eax, eax; xor ebx, ebx; xor ecx, ecx; xor edx, edx
    xor esi, esi; xor edi, edi; xor r8d, r8d; xor r9d, r9d
    xor r10d, r10d
    xor r13d, r13d
    lea r11, [rip+gc_globals]
    call gc_collect
    # sweep must be 1
    cmp rax, 1
    jne bad1
    lea r11, [rip+gc_globals]
    cmp qword ptr [r11+88], 1
    jne bad2
    cmp qword ptr [r11+128], 2
    jne bad3
    # reuse C's block
    mov edi, 16; call kr_alloc
    mov r13, [rip+cSaved]
    cmp rax, r13
    jne bad4
    lea r11, [rip+gc_globals]
    cmp qword ptr [r11+88], 0
    jne bad5
    # auto-collect stress
    mov qword ptr [r11+48], 8
    xor r13, r13
.loop:
    mov edi, 16
    call kr_alloc
    mov [rip+rootA], rax
    inc r13
    cmp r13, 200
    jb .loop
    lea r11, [rip+gc_globals]
    cmp qword ptr [r11+128], 20
    ja bad6
    xor edi, edi
    jmp out
bad1:
    mov edi, 1
    jmp out
bad2:
    mov edi, 2
    jmp out
bad3:
    mov edi, 3
    jmp out
bad4:
    mov edi, 4
    jmp out
bad5:
    mov edi, 5
    jmp out
bad6:
    mov edi, 6
out:
    mov eax, 60
    syscall
.include "gc_runtime.s"

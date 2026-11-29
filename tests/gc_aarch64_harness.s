.arch armv8-a
.bss
.align 3
gc_globals: .skip 256
.align 3
rootA: .quad 0
rootB: .quad 0
cSaved: .quad 0
.text
.global _start
_start:
    mov x12, sp
    mov x0, #0
    mov x1, #0x4000000
    mov x2, #3
    mov x3, #0x22
    mov x4, #-1
    mov x5, #0
    mov x8, #222
    svc #0
    mov x14, x0
    adr x0, gc_base_slot
    adr x1, gc_globals
    str x1, [x0]
    adr x9, gc_globals
    str x14, [x9, #64]
    add x1, x14, #0x1000
    str x1, [x9, #72]
    str x1, [x9, #120]
    movz x1, #0
    movk x1, #0x400, lsl #16
    add x1, x14, x1
    str x1, [x9, #80]
    mov x1, x12
    str x1, [x9, #96]
    str x1, [x9, #144]
    adr x1, rootA
    str x1, [x9, #104]
    adr x1, cSaved
    str x1, [x9, #112]
    ldr x22, [x9, #72]
    mov x0, #16
    bl kr_alloc
    adr x1, rootA
    str x0, [x1]
    mov x0, #16
    bl kr_alloc
    adr x1, rootB
    str x0, [x1]
    mov x0, #100
    bl kr_alloc
    adr x1, cSaved
    str x0, [x1]
    mov x19, xzr
    mov x20, xzr
    mov x21, xzr
    mov x23, xzr
    mov x24, xzr
    mov x25, xzr
    mov x26, xzr
    bl gc_collect
    cmp x0, #1
    b.ne bad1
    adr x9, gc_globals
    ldr x1, [x9, #88]
    cmp x1, #1
    b.ne bad2
    ldr x1, [x9, #128]
    cmp x1, #2
    b.ne bad3
    mov x0, #16
    bl kr_alloc
    adr x1, cSaved
    ldr x2, [x1]
    cmp x0, x2
    b.ne bad4
    adr x9, gc_globals
    ldr x1, [x9, #88]
    cbnz x1, bad5
    mov x0, #0
    b out
bad1: mov x0, #1; b out
bad2: mov x0, #2; b out
bad3: mov x0, #3; b out
bad4: mov x0, #4; b out
bad5: mov x0, #5
out:
    mov x8, #93
    svc #0
.include "gc_runtime_aarch64.s"

// Linux aarch64 GC runtime - port of tests/gc_runtime.s to the Krypton
// aarch64 calling convention. Development artifact: assemble with
//   clang --target=aarch64-linux-gnu -c ...
// and embed the extracted .text bytes in compiler/linux_aarch64/elf.k.
// GB = absolute address stored in gc_base_slot (patched at build time).
// Metadata slots (8-byte units):
//  +0 total +8 count +16 limit +24 head +32 free +40 shadow +48 threshold
//  +56 since +64 heap_base +72 heap_start +80 heap_end +88 free_count
//  +96 stack_base +104 globals_base +112 globals_end +120 heap_top
//  +128 live +136 marks +144 op_stack_base
// Block: [hdr+0]=next, [hdr+8]=size|mark(bit63), payload=hdr+16.
.arch armv8-a

.text
.global gc_blob
gc_blob:

kr_alloc:
    stp x1, x2, [sp, #-16]!
    stp x3, x4, [sp, #-16]!
    stp x5, x6, [sp, #-16]!
    stp x7, x8, [sp, #-16]!
    stp x9, x10, [sp, #-16]!
    stp x11, x12, [sp, #-16]!
    stp x13, x14, [sp, #-16]!
    stp x15, x16, [sp, #-16]!
    stp x17, x18, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x23, [sp, #-16]!
    stp x24, x25, [sp, #-16]!
    stp x26, x27, [sp, #-16]!
    stp x28, x29, [sp, #-16]!
    stp x30, xzr, [sp, #-16]!
    bl rt_alloc
    ldp x30, xzr, [sp], #16
    ldp x28, x29, [sp], #16
    ldp x26, x27, [sp], #16
    ldp x24, x25, [sp], #16
    ldp x21, x23, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x17, x18, [sp], #16
    ldp x15, x16, [sp], #16
    ldp x13, x14, [sp], #16
    ldp x11, x12, [sp], #16
    ldp x9, x10, [sp], #16
    ldp x7, x8, [sp], #16
    ldp x5, x6, [sp], #16
    ldp x3, x4, [sp], #16
    ldp x1, x2, [sp], #16
    ret

rt_alloc:
    adr x10, gc_base_slot
    ldr x10, [x10]
    add x11, x0, #31
    and x11, x11, #-16              // total = align16(size+16)
    ldr x12, [x10, #8]              // alloc_count
    add x12, x12, #1
    str x12, [x10, #8]
    ldr x12, [x10]                  // alloc_total
    add x12, x12, x11
    str x12, [x10]
    ldr x12, [x10, #16]             // limit (inert for tests)
    cbz x12, .fl
    cmp x11, x12
    b.ls .fl
.exit99:
    mov x8, #93
    mov x0, #99
    svc #0
.fl:
    ldr x0, [x10, #32]              // free_head
    cbz x0, .bump
    mov x14, xzr                    // prev
    mov x15, #64
.fl_loop:
    cbz x0, .bump
    ldr x13, [x0, #8]               // size_flags
    and x13, x13, #0x7fffffffffffffff
    cmp x13, x11
    b.hs .fl_hit
    mov x14, x0
    ldr x0, [x0]
    sub x15, x15, #1
    cbnz x15, .fl_loop
    b .bump
.fl_hit:
    ldr x12, [x0]                   // next
    cbz x14, .fl_head
    str x12, [x14]
    b .fl_linked
.fl_head:
    str x12, [x10, #32]
.fl_linked:
    ldr x12, [x10, #88]             // free_count--
    sub x12, x12, #1
    str x12, [x10, #88]
    str x11, [x0, #8]               // new size_flags (mark clear)
    ldr x12, [x10, #24]
    str x12, [x0]
    str x0, [x10, #24]
    ldr x12, [x10, #128]            // live_count++
    add x12, x12, #1
    str x12, [x10, #128]
    add x0, x0, #16
    b .tail
.bump:
    mov x0, x22                     // header = bump
    add x22, x22, x11
    ldr x12, [x10, #80]             // heap_end
    cmp x22, x12
    b.ls .bump_ok
    b .exit99
.bump_ok:
    str x11, [x0, #8]
    ldr x12, [x10, #24]
    str x12, [x0]
    str x0, [x10, #24]
    ldr x12, [x10, #128]
    add x12, x12, #1
    str x12, [x10, #128]
    str x22, [x10, #120]            // heap_top
    add x0, x0, #16
.tail:
    ldr x12, [x10, #56]             // since++
    add x12, x12, #1
    str x12, [x10, #56]
    ldr x13, [x10, #48]             // threshold
    cbz x13, .done
    cmp x12, x13
    b.lo .done
    str x0, [sp, #-16]!             // safepoint: result is a root
    bl gc_collect
    ldr x0, [sp], #16
    adr x10, gc_base_slot
    ldr x10, [x10]
    str xzr, [x10, #56]             // since = 0
.done:
    ret

gc_collect:
    stp x30, xzr, [sp, #-16]!
    bl gc_mark
    bl gc_sweep
    ldp x30, xzr, [sp], #16
    ret

gc_mark:
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    stp x30, xzr, [sp, #-16]!
    adr x21, gc_base_slot
    ldr x21, [x21]
    mov x23, xzr                    // mark count
    mov x19, sp                     // native stack cursor
    ldr x24, [x21, #96]             // stack_base
.stack_loop:
    cmp x19, x24
    b.ge .glob_setup
    ldr x0, [x19]
    bl mark_one
    add x19, x19, #8
    b .stack_loop
.glob_setup:
    mov x19, x20                    // operand stack cursor
    ldr x24, [x21, #144]            // op_stack_base
.op_loop:
    cmp x19, x24
    b.ge .mark_done
    ldr x0, [x19]
    bl mark_one
    add x19, x19, #8
    b .op_loop
.mark_done:
    str x23, [x21, #136]            // mark_count
    mov x0, x23
    ldp x30, xzr, [sp], #16
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ret

mark_one:
    ldr x1, [x21, #72]              // heap_start
    cmp x0, x1
    b.lo .mno
    ldr x1, [x21, #120]             // heap_top
    cmp x0, x1
    b.hs .mno
    sub x2, x0, #8                  // &size_flags
    ldr x3, [x2]
    tbnz x3, #63, .mno
    orr x3, x3, #0x8000000000000000
    str x3, [x2]
    add x23, x23, #1
.mno:
    ret

gc_sweep:
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    stp x30, xzr, [sp, #-16]!
    adr x21, gc_base_slot
    ldr x21, [x21]
    ldr x19, [x21, #24]             // current
    add x24, x21, #24               // prev-link address
    mov x23, xzr                    // swept
.sw_loop:
    cbz x19, .sw_done
    ldr x0, [x19, #8]
    tbz x0, #63, .sw_free
    and x0, x0, #0x7fffffffffffffff
    str x0, [x19, #8]
    mov x24, x19
    ldr x19, [x19]
    b .sw_loop
.sw_free:
    ldr x25, [x19]                  // save next
    str x25, [x24]
    ldr x26, [x21, #32]             // old free_head
    str x26, [x19]
    str x19, [x21, #32]
    ldr x26, [x21, #128]            // live--
    sub x26, x26, #1
    str x26, [x21, #128]
    ldr x26, [x21, #88]             // free++
    add x26, x26, #1
    str x26, [x21, #88]
    add x23, x23, #1
    mov x19, x25
    b .sw_loop
.sw_done:
    mov x0, x23
    ldp x30, xzr, [sp], #16
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ret


gc_reset:
    adr x10, gc_base_slot
    ldr x10, [x10]
    str xzr, [x10, #0]
    str xzr, [x10, #24]
    str xzr, [x10, #32]
    str xzr, [x10, #40]
    str xzr, [x10, #56]
    str xzr, [x10, #88]
    str xzr, [x10, #128]
    ldr x11, [x10, #72]
    str x11, [x10, #120]
    mov x22, x11
    ret

.align 3
gc_base_slot:
    .quad 0

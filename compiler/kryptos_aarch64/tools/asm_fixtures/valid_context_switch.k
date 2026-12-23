// Gate 2 Slice B fixture — valid: context-switch-shaped save/restore block.
func context_switch() {
    asm {
        "stp x19, x20, [sp, #-16]!"
        "stp x21, x22, [sp, #-16]!"
        "stp x23, x24, [sp, #-16]!"
        "stp x25, x26, [sp, #-16]!"
        "stp x27, x28, [sp, #-16]!"
        "stp x29, x30, [sp, #-16]!"
        "ldp x29, x30, [sp], #16"
        "ldp x27, x28, [sp], #16"
        "ldp x25, x26, [sp], #16"
        "ldp x23, x24, [sp], #16"
        "ldp x21, x22, [sp], #16"
        "ldp x19, x20, [sp], #16"
        "ret"
    }
}

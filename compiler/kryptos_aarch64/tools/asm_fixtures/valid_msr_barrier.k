// Gate 2 Slice B fixture — valid: msr (register + pstate immediate), barriers, wfi, eret, svc.
func mask_irq_and_switch_stack(x) {
    asm {
        in addr = x1
        out ret = x0
        "msr spsel, {addr}"
        "msr daifset, #2"
        "dsb ish"
        "dmb ishld"
        "isb"
        "svc #0"
        "mov {ret}, #1"
        "wfi"
        "eret"
    }
}

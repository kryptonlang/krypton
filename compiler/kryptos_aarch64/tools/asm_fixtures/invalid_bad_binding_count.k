// Gate 2 Slice B fixture — invalid: wrong register operand/binding count for stp.
func bad_binding_count() {
    asm {
        out a = x0
        "stp {a}, [sp, #-16]!"
    }
}

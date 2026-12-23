// Gate 2 Slice B fixture — invalid: bad register name in a named binding.
func bad_register() {
    asm {
        out result = x99
        "mrs {result}, currentel"
    }
}

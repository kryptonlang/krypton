// Gate 2 Slice B fixture — invalid: instruction outside the bounded subset.
func unknown_instruction() {
    asm {
        "frobnicate x0, x1"
    }
}

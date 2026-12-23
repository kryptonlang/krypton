// Gate 2 Slice B fixture — invalid: binding never referenced by an instruction.
func unused_binding() {
    asm {
        in value = x1
        "dsb sy"
    }
}

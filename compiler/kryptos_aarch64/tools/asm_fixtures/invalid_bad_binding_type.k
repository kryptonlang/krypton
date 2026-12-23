// Gate 2 Slice B fixture — invalid: in binding used where an out binding is required.
func bad_binding_type() {
    asm {
        in result = x0
        "mrs {result}, currentel"
    }
}

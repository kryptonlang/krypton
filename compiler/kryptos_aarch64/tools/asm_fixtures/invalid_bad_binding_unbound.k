// Gate 2 Slice B fixture — invalid: placeholder without a binding.
func bad_binding_unbound() {
    asm {
        "mrs {result}, currentel"
    }
}

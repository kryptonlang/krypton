// Gate 2 Slice B fixture — valid: system-register read through a named out binding.
// Expected encoding: mrs x0, currentel -> d5384240
func read_currentel() -> int {
    asm {
        out result = x0
        "mrs {result}, currentel"
    }
}

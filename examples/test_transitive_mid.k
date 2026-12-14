import "/Users/t3m3d/Documents/GitHub/kryptonlang/krypton/examples/test_transitive_leaf.k"
func mid_func() { emit "mid" }
just run {
    print("mid: start")
    mid_func()
    print("mid: done")
}

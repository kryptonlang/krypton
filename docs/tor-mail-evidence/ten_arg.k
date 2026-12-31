func sum10(a, b, c, d, e, f, g, h, i, j) {
    emit a + b + c + d + e + f + g + h + i + j
}
just run {
    let r = sum10(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
    print("sum10=" + r + "\n")
    exit("0")
}

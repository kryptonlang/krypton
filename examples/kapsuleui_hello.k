// examples/kapsuleui_hello.k — smallest end-to-end KapsuleUI check.
// Compiles and runs inside KryptOS with the ISO-shipped Linux x86_64 kcc:
//   kcc examples/kapsuleui_hello.k -o /tmp/kapsuleui_hello && /tmp/kapsuleui_hello
// Prints "kapsuleui-iso-ok" on success.
import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/compositor"

just run {
    let root = view(0, 0, 32, 32, colorRGB(64, 64, 64))
    let child = view(4, 4, 24, 24, colorRGB(255, 0, 0))
    root = addSubview(root, child)
    let s = surface(32, 32)
    viewDisplayRect(root, s, 0, 0)
    let px = surfacePixel(s, 8, 8)
    if colorRed(px) == 255 && colorAlpha(px) == 255 && subviewCount(root) == 1 {
        print("kapsuleui-iso-ok")
    } else {
        print("kapsuleui-iso-fail")
        exit("1")
    }
}

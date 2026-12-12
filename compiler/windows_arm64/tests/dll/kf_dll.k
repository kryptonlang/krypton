import "k:objk_runtime"

export func kfSelfTest() {
    let rt = okKRuntime(4096)
    let klass = okKClass(rt, "KfCore", 0)
    doKRegister(rt, klass)
    let inst = okKNew(rt, klass)
    let text = okKText(rt, "kf")
    let n = 0
    if okKAlive(rt, inst) != 0 { n = n + 1 }
    if okKTextEquals(rt, text, "kf") == 1 { n = n + 1 }
    emit n
}

just run { print("dll main ran") }

just run {
    print("step1: before load")
    let h = loadLibrary("C:\\winarm\\kryptonfoundation.dll")
    if h == 0 { print("load failed")  exit("1") }
    print("step2: loaded")
    let fp = getProcAddress(h, "kfSelfTest")
    if fp == 0 { print("no export")  exit("2") }
    print("step3: got export")
    let r = callDll0(fp)
    print("step4: called")
    if r == 2 { print("PASS kryptonfoundation") } else { print("FAIL result=" + toStr(r)) }
}

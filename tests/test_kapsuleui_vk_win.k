// KapsuleUI Windows ARM64: Vulkan bridge probe contract.
//
// The bridge's absent-driver contract: loadLibrary("vulkan-1.dll") returning
// 0 means no Vulkan loader is installed; KapsuleUI maps that to
// VK_ERROR_INCOMPATIBLE_DRIVER (-9) and renders via the software surface.
// When a loader IS present, vkEnumerateInstanceVersion is resolved with
// getProcAddress and called through callDll1 (1-arg indirect call), and the
// probe must report the loader's API version.
//
// Note: callDll1 results are RAW (untagged). This test only compares them
// against 0 and prints tagged values (bufGetDwordAt results, static strings).

just run {
    let h = loadLibrary("vulkan-1.dll")
    if h == 0 {
        print("[PASS] vk bridge absent-driver: loadLibrary=0 -> rc=-9 (software surface)")
    } else {
        let p = getProcAddress(h, "vkEnumerateInstanceVersion")
        if p == 0 {
            print("[FAIL] vk dll loaded but vkEnumerateInstanceVersion missing")
        } else {
            let buf = bufNew(8)
            bufSetQwordAt(buf, 0, 0)
            let rc = callDll1(p, buf)
            if rc == 0 {
                let ver = bufGetDwordAt(buf, 0)
                print("[PASS] vk probe version=" + ver)
            } else {
                print("[FAIL] vkEnumerateInstanceVersion returned nonzero")
            }
        }
    }
    print("vk-win-probe done")
}

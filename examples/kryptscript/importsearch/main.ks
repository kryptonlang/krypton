#!/usr/bin/env kr
// main.ks — module import search-path example.
//   import "lib/helper.k"  -> resolved relative to THIS file (main.ks)
//   import "k:script"      -> resolved to <KRYPTON_ROOT>/stdlib/script.k
// Run: ./examples/kryptscript/importsearch/main.ks Ada
import "lib/helper.k"
import "k:script"

just run {
    let name = argCount() > 0 ? arg(0) : "world"
    print(ksGreet(name))
    print("script stdlib cwd nonempty: " + (len(scCwd()) > 0 ? "yes" : "no"))
    print("phase-import-ok")
}

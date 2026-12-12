#!/usr/bin/env kr
// phase1_everyday.ks — Phase 1 everyday scripting with k:script.
// Run: ./examples/kryptscript/phase1_everyday.ks [name]
import "k:script"

just run {
    let name = argCount() > 0 ? arg(0) : "scripter"
    let dir = scJoin(scTmpDir(), "ks-phase1-example")
    scRemove(dir)
    scMkdirp(dir)

    let f = scJoin(dir, "notes.txt")
    scWriteText(f, "banana\napple\ncherry\n")
    scAppendText(f, "date\n")
    print("lines=" + lineCount(scReadText(f)))
    print("sha256=" + scSha256Text(scReadText(f)))
    print("listdir has notes: " + (contains(scListDir(dir), "notes.txt") ? "yes" : "no"))

    let copy = scJoin(dir, "notes-copy.txt")
    print("copy ok=" + scCopy(f, copy))
    let moved = scJoin(dir, "notes-moved.txt")
    print("move ok=" + scMove(copy, moved))
    print("exists moved=" + scExists(moved))

    let r = scRunResult("printf 'child-out'; exit 0")
    print("proc out=" + getField(r, "out") + " rc=" + getField(r, "rc"))

    print("template=" + scTemplate("hi {who}", "who", name))
    print("regex num=" + scRegexFind("order A-1234 shipped", "[0-9]+"))
    print("env=" + scEnvOr("KR_PHASE1_NAME", name))
    print("min/max/abs/isqrt=" + scMin(4, 9) + "/" + scMax(4, 9) + "/" + scAbsInt(0 - 7) + "/" + scIsqrt(17))
    print("rand range=" + scRandRange(1, 1))
    print("now iso=" + scNowIso())

    let j = scJsonParse("{\"user\":{\"name\":\"Ada\",\"scores\":[1,2,3]}}")
    print("json name=" + scJsonGet(j, "user.name") + " scores=" + scJsonArrLen(j, "user.scores"))
    print("json emit=" + scJsonObj2("ok", scJsonBool("true"), "n", scJsonNum(42)))

    scRemove(dir)
    print("cleanup gone=" + scExists(dir))
    print("phase1-ok")
}

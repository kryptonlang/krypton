// test_script_k.k — k:script stdlib exercise (Linux + macOS arm64).
//
// Run via kr (see tests/kr_smoke.sh for the full matrix):
//   kr tests/test_script_k.k --force --mode=fast alpha
// Exits 0 with [PASS] lines and a final "script-mac-ok" (name is historic:
// the suite is platform-neutral now). Any failure exits 1.

import "k:script"

func check(name, expected, actual) {
    if expected != actual {
        print("[FAIL] " + name + " expected=" + expected + " actual=" + actual)
        exit("1")
    }
    print("[PASS] " + name)
}

just run {
    check("flag present", "1", scFlag("force"))
    check("flag absent", "0", scFlag("nope"))
    check("opt val", "fast", scOpt("mode", "slow"))
    check("opt default", "slow", scOpt("missing", "slow"))
    check("opt int", 7, scOptInt("n", 7))
    check("pos0", "alpha", scPos(0))
    check("env", "bar", scEnvOr("KR_TEST_ENV", "bar"))

    let r = scRunResult("printf hello; exit 0")
    check("runresult ok", "1", getField(r, "ok"))
    check("runresult rc", 0, toInt(getField(r, "rc")))
    check("runresult out", "hello", getField(r, "out"))
    let r2 = scRunResult("exit 5")
    check("runresult fail rc", 5, toInt(getField(r2, "rc")))
    check("runresult fail ok", "0", getField(r2, "ok"))
    check("mustruntrim", "xyz", scMustRunTrim("printf ' xyz\\n'"))

    check("which sh", "1", scHasCmd("sh"))
    check("cwd nonempty", "1", len(scCwd()) > 0 ? "1" : "0")
    check("nowepoch digits", "1", len(scNowEpoch()) >= 9 ? "1" : "0")
    check("nowms len13", 13, len(scNowMs()))
    check("nowms no N suffix", "1", substring(scNowMs(), 12, 13) != "N" ? "1" : "0")
    check("nowiso len", 20, len(scNowIso()))
    check("sha256 empty", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", scSha256Text(""))

    let dir = scJoin(scTmpDir(), "kr-mac-test")
    scMkdirp(dir)
    let f = scJoin(dir, "data.txt")
    scWriteText(f, "banana\napple\n")
    check("file exists", "1", scExists(f))
    check("read back", "banana\napple\n", scReadText(f))
    check("sha256 file", scSha256Text("banana\napple\n"), scSha256File(f))
    check("randint range", "1", scRandInt(1) == 0 ? "1" : "0")
    let rr = scRandRange(5, 5)
    check("randrange single", 5, rr)

    let j = scJsonParse("{\"a\": 42, \"b\": [1,2,3]}")
    check("json get", 42, toInt(scJsonGet(j, "a")))
    check("json arr len", 3, scJsonArrLen(j, "b"))
    check("json emit num", "42", scJsonNum(42))

    print("template: " + scTemplate("hi {who}", "who", "mac"))
    check("template", "hi mac", scTemplate("hi {who}", "who", "mac"))

    let csv = scJoin(dir, "t.csv")
    scWriteText(csv, "a,b\n1,2\n3,4\n")
    check("csv rows incl header", 3, scCsvRowsFile(csv))
    check("csv cell", "4", scCsvCellFile(csv, 2, 1))

    scRemove(dir)
    check("removed", "0", scExists(dir))
    print("script-mac-ok")
}

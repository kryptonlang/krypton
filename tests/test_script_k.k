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

    // verified math wrappers (builtins min/max/abs/sqrt are not used)
    check("scmin", 4, scMin(4, 9))
    check("scmin rev", 4, scMin(9, 4))
    check("scmax", 9, scMax(4, 9))
    check("scabsint", 7, scAbsInt(0 - 7))
    check("scisqrt 17", 4, scIsqrt(17))
    check("scisqrt 16", 4, scIsqrt(16))
    check("scisqrt 0", 0, scIsqrt(0))
    check("scclamp hi", 10, scClamp(15, 0, 10))
    check("scclamp lo", 0, scClamp(0 - 3, 0, 10))

    // env for child command only
    check("env child", "v1", scEnvRun("KR_CHILD_ENV", "v1", "printenv KR_CHILD_ENV"))
    check("env bad name", "", scEnvRun("9BAD", "v1", "printf x"))

    // dates
    check("date epoch0", "1970-01-01T00:00:00Z", scDateOfEpoch(0))

    // regex basics (POSIX ERE)
    check("regex search hit", "1", scRegexSearch("x123y", "[0-9]+"))
    check("regex search miss", "0", scRegexSearch("x123y", "z+"))
    check("regex find", "123", scRegexFind("x123y", "[0-9]+"))
    // pure-Krypton regex engine: classes, escapes, quantifiers, groups, anchors
    check("regex escape d", "987", scRegexFind("abc987def", "\\d+"))
    check("regex class neg", "xyz", scRegexFind("123xyz", "[^0-9]+"))
    check("regex star empty", "1", scRegexSearch("bbb", "a*"))
    check("regex dot", "1", scRegexSearch("abc", "a.c"))
    check("regex group quant", "ababab", scRegexFind("xabababy", "(ab)+"))
    check("regex alternation", "dog", scRegexFind("hotdog", "cat|dog"))
    check("regex brace range", "aaaa", scRegexFind("aaaaa", "a{2,4}"))
    check("regex brace exact miss", "0", scRegexFullMatch("aaa", "a{4}"))
    check("regex anchor start", "1", scRegexSearch("abc", "^ab"))
    check("regex anchor end miss", "0", scRegexSearch("abcx", "abc$"))
    check("regex anchor end hit", "1", scRegexSearch("abc", "abc$"))
    check("regex fullmatch", "1", scRegexFullMatch("abc123", "[a-z]+[0-9]+"))
    check("regex findall", "1,22,333", replace(scRegexFindAll("a1b22c333", "[0-9]+"), "\n", ","))

    // process-based async jobs
    let job = scAsyncStart("printf async-out; exit 7")
    check("async started dir", "1", scExists(job))
    let jr = scAsyncWait(job)
    check("async done", "1", getField(jr, "done"))
    check("async rc", 7, toInt(getField(jr, "rc")))
    check("async out", "async-out", getField(jr, "out"))
    scRemove(job)

    // encodings + uuid
    check("urlencode", "a%20b%26c", scUrlEncode("a b&c"))
    check("urldecode", "a b&c", scUrlDecode("a%20b%26c"))
    check("urldecodequery", "a b", scUrlDecodeQuery("a+b"))
    check("b64 encode", "aGVsbG8=", scBase64Encode("hello"))
    check("b64 roundtrip", "hello", scBase64Decode(scBase64Encode("hello")))
    let uid = scUuid()
    check("uuid len", 36, len(uid))
    check("uuid dashes", "1", (substring(uid, 8, 9) == "-" && substring(uid, 14, 15) == "4") ? "1" : "0")
    check("uuid variant", "1", (substring(uid, 19, 20) == "8" || substring(uid, 19, 20) == "9" || substring(uid, 19, 20) == "a" || substring(uid, 19, 20) == "b") ? "1" : "0")

    // http guards (live local-server checks are in tests/test_script_http.sh)
    check("http bad url get", "", scHttpGet("ftp://example.invalid/x"))
    check("http bad url status", "0", scHttpStatus("ftp://example.invalid/x"))

    // timer
    let t0 = scTimerStart()
    scSleepMs(60)
    check("timer elapsed >=50ms", "1", scTimerElapsedMs(t0) >= 50 ? "1" : "0")

    // sqlite (stock CLI, file in test temp dir)
    let db = scJoin(dir, "t.db")
    scSqlite(db, "create table t(a text, b integer); insert into t values('hello', 42);")
    check("sqlite select", "hello|42", scSqliteTrim(db, "select a, b from t;"))

    // zip round-trip
    let zf = scJoin(dir, "zipin.txt")
    scWriteText(zf, "zipdata\n")
    let zpath = scJoin(dir, "a.zip")
    check("zip create ok", "1", scZipCreate(zpath, zf))
    check("zip list has file", "1", contains(scZipList(zpath), "zipin.txt") ? "1" : "0")
    let zout = scJoin(dir, "zipout")
    check("unzip ok", "1", scUnzip(zpath, zout))
    check("unzip content", "zipdata\n", scReadText(scJoin(zout, zf)))

    // tar round-trip
    let tpath = scJoin(dir, "a.tar")
    check("tar create ok", "1", scTarCreate(tpath, zf))
    check("tar list has file", "1", contains(scTarList(tpath), "zipin.txt") ? "1" : "0")
    let tout = scJoin(dir, "tarout")
    scTarExtract(tpath, tout)
    check("tar content", "zipdata\n", scReadText(scJoin(tout, zf)))

    scRemove(dir)
    check("removed", "0", scExists(dir))
    print("script-mac-ok")
}

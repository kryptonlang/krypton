# KryptScript standard library (`k:script`)

KryptScript is `.ks` run by `kr` (shebang `#!/usr/bin/env kr`, auto-wrapped
top-level code, compile cache, args/env/exit codes). The everyday scripting
surface is `import "k:script"` — Python/JavaScript-shaped helpers on verified
primitives (`arg()`, `environ()`, `exec()`, `readFile`/`writeFile`, plus
`k:args`, `k:sh`, `k:fsx`, `k:path`, `k:json_parse`, `k:json_emit`, `k:csv`).
Booleans from this module are `"1"`/`"0"` strings.

Verification: macOS arm64, `kcc version 2.5.0-alpha` checkout, `KRYPTON_ROOT`
pinned to this repo. Suites: `tests/kr_smoke.sh` (full runner matrix),
`tests/test_script_k.k` (module checks), `tests/test_script_http.sh`
(localhost servers only).

Running from a checkout (pin the root so `k:` imports resolve here, and put
the repo `kr` first on `PATH` so the shebang also uses this checkout):

```sh
export KRYPTON_ROOT="$PWD"
export PATH="$PWD:$PATH"
./examples/kryptscript/phase1_everyday.ks Ada
```

## Phase 1 — everyday

| Area | Calls |
|---|---|
| Args | `scFlag(name)`, `scOpt(name, dflt)`, `scOptInt(name, dflt)`, `scPos(k)`, `scNPos()`, `scAllArgs()`, `scHasArg(i)` — bare names match `--name` or `-name` |
| Env | `scEnv(name)`, `scEnvOr(name, dflt)`, `scHasEnv(name)`, `scEnvRun(name, value, cmd)` (child-only; no setenv builtin, own process env cannot change), `scHome()`, `scTmpDir()`, `scTmpFile(prefix)` |
| Process | `scRun(cmd)`, `scRunTrim(cmd)`, `scRunOk(cmd)` → `"1"/"0"`, `scRunResult(cmd)` → struct `{out, rc, ok}`, `scMustRun(cmd)`, `scMustRunTrim(cmd)`, `scWhich(name)`, `scHasCmd(name)`, `scRunLines(cmd)` |
| Files/paths | `scReadText`, `scReadTextOr`, `scWriteText` (creates parents), `scAppendText`, `scExists`, `scIsDir`, `scIsFile`, `scListDir`, `scGlob`, `scMkdirp`, `scTouch`, `scCopy`, `scMove`, `scRemove`, `scRemoveFile`, `scWalk`, `scWalkDirs`, `scJoin`, `scBase`, `scDir`, `scExt`, `scCwd` |
| Strings | builtins (`len`, `substring`, `s[i]`, `indexOf`, `contains`, `replace`, `startsWith`, `endsWith`, `toUpper/toLower`, `repeat`, `reverse`) plus `k:string` (`upperk`, `lowerk`, `stripk`, `splitk` → comma list, `joink(sep, items)`, `findk`, `countk`, `zfillk`, `capitalizek`, …) and `scTemplate(tpl, keysCsv, valuesCsv)` |
| Regex | `scRegexSearch(text, pattern)` → `"1"/"0"`, `scRegexFind`, `scRegexFindAll`, `scRegexFullMatch` — pure-Krypton engine (below) |
| JSON | `scJsonParse(text)` / `scJsonParseFile(path)` (flat dot-path map), `scJsonGet(map, "a.b.0")`, `scJsonHas`, `scJsonType`, `scJsonArrLen`; emit `scJsonStr/Num/Bool/Null`, `scJsonObj2/3`, `scJsonArr(csv)` |
| Dates/times | `scNowEpoch()`, `scNowMs()`, `scNowIso()` (UTC), `scDateOfEpoch(epoch)` → `YYYY-MM-DDTHH:MM:SSZ` |
| Random | `scRandInt(n)` → `[0,n)`, `scRandRange(a, b)` inclusive — from `/dev/urandom` |
| Math | `scMin`, `scMax`, `scAbsInt`, `scClamp(v, lo, hi)`, `scIsqrt` (pure integer; see *Broken* below — do not use the `min/max/abs/sqrt` builtins in scripts that need correct results) |
| I/O & failure | `scInput(prompt)`, `scStdinLine()`, `scStdinAll()`, `scEprint`, `scWarn`, `scInfo`, `scDie(msg)`, `scDieCode(msg, code)` |

Example: `examples/kryptscript/phase1_everyday.ks`.

## Phase 2 — network & data

| Area | Calls |
|---|---|
| HTTP client | `scHttpGet(url)` → body, `scHttpGetWithHeaders(url, headersText)` (one `Name: value` per line), `scHttpStatus(url)` → `"200"`/`"404"`/`"0"`, `scHttpPost(url, body, contentType)`, `scHttpPostJson(url, json)`, `scHttpDownload(url, path)` → `"1"/"0"` — stock macOS `curl`, http(s) only, URLs/headers quoted, POST bodies via tempfile |
| URL | `scUrlEncode(s)` (unreserved `[A-Za-z0-9-_.~]` kept), `scUrlDecode(s)` (`%XX`; `+` kept), `scUrlDecodeQuery(s)` (`+` → space) |
| CSV | `scCsvRowsFile(path)`, `scCsvCellFile(path, row, col)`; in-memory `k:csv` (`parseLine`, `fieldAt`, `makeLine`, `getCell`, `rowCount`, `getColumn`, `csvEscapeField`…) |
| Hash | `scSha256Text(text)` (known answer: empty → `e3b0c442…b855`), `scSha256File(path)` — `shasum -a 256` / `sha256sum` |
| Base64 | `scBase64Encode(text)` (wraps stripped), `scBase64Decode(text)` |
| UUID | `scUuid()` — RFC 4122 v4 from `/dev/urandom`, 36 chars |

Example: `examples/kryptscript/phase2_network.ks <base-url>` (needs
`GET /hello.txt`, `GET /json`, `POST /echo`; `tests/test_script_http.sh`
provides them on localhost).

## Phase 3 — power

| Area | Calls |
|---|---|
| Timers | `scSleepMs(ms)`, `scTimerStart()` → start ms, `scTimerElapsedMs(start)` |
| Async jobs | `scAsyncStart(cmd)` → job dir, `scAsyncDone(jobDir)`, `scAsyncResult(jobDir)` → `{done, rc, out, err}`, `scAsyncWait(jobDir)` — process-based background jobs (not threads; see below) |
| SQLite | `scSqlite(dbPath, sql)` raw stdout, `scSqliteTrim(dbPath, sql)` — stock `sqlite3` CLI, `-batch`, list mode (`a\|b` rows). SQL is **trusted caller input**: never interpolate untrusted values without quoting/escaping |
| zip/tar | `scZipCreate`, `scZipList`, `scUnzip`, `scTarCreate`, `scTarList`, `scTarExtract` — stock `zip`/`unzip`/`tar`, paths quoted |
| HTTP server | `k:server_native` (BSD-socket builtins, pure Krypton): `serverListen(port)`, `serverAccept`, `serverRead`, `serverSend`/`serveText`/`serveJson`/`serveHtml`/`serve404`, `reqMethod/reqPath/reqQuery/reqBody/reqHeader`, `queryValue`, `formValue` |
| Imports | `import "k:name"` → `<KRYPTON_ROOT>/stdlib/name.k`; `import "lib/helper.k"` → relative to the importing file. Example: `examples/kryptscript/importsearch/` |

Example: `examples/kryptscript/phase3_power.ks`,
`examples/kryptscript/http_server.ks [port]`.

## Verified-working related modules (macOS arm64, this checkout)

- `k:path` (`pathJoin`, `basename`, `parentDir`, `extension`, `stem`, `isAbsolute`), `k:fsx`, `k:datetime` (epoch-based: `dtParseIso("2026-11-05T12:30:45Z")`, `dtYear(epoch)`, `dtIsoFromEpoch`, `dtIsLeap` — note `dtNowEpoch()` writes a `powershell: command not found` line to stderr on macOS before falling back; prefer `scNowEpoch`), `k:string`, `k:format` (`zeroPad`, `fmt`, `formatBytes`, `formatPercent`, `ordinal`, `formatDuration`), `k:base64`, `k:url`, `k:csv`, `k:server_native` (live socket probe passed).

## Broken / blocked on this build (probed, do not rely on)

Probed 2026-12-12 on macOS arm64, `2.5.0-alpha`. These are compiler/dev-build
findings, kept here so scripts route around them via the `sc*` helpers above:

- Builtins `min`/`max` return the **second** argument (either order) and the
  process then exits 138; `abs("-5")` is `-5`; `sqrt(16)` is `16`. Use
  `scMin/scMax/scAbsInt/scIsqrt`.
- `k:math_utils.max` loops forever (repeating output) if called; other
  `math_utils` functions (`gcd`, `factorial`) probed correct.
- `k:random.nextRandom` segfaults (139). `k:randomk` fails to compile
  (integer literal `4294967296` exceeds the native runtime limit). Use
  `scRandInt/scRandRange`.
- `k:httpc` fails native codegen on macOS (WinINet header import). Use the
  curl-backed `scHttp*`.
- `k:hashlib`, `k:http`, `k:time` are Windows-bound (bcrypt/WinINet/
  GetTickCount64). Use `scSha256*`, `scHttp*`, `scNow*`/`scSleepMs`.
- **Threads: blocked; async jobs exist.** No OS thread primitive exists
  in the runtime (`docs/spec/functions.md` documents socket state being
  "threaded explicitly" through values, not OS threads), and a thread
  primitive is a compiler/backend decision. Until it lands, the supported
  async style is process-based jobs (`scAsyncStart/Done/Result/Wait`).
  No `scThread*` API is offered rather than faking one.
- Setting the **own-process** environment is blocked the same way: no
  `setenv` builtin is exposed. `scEnvRun` covers child commands.
- Regex dialect (pure-Krypton engine in `k:script`, no external grep):
  literals, `.` (not newline), classes `[a-z]`/`[^x]`, escapes
  `\d \w \s \D \W \S` and escaped literals, quantifiers `* + ? {n} {n,}
  {n,m}`, groups `(...)`, alternation `|`, anchors `^`/`$`. Semantics are
  leftmost-longest (POSIX-style), not Perl backtracking order. No capture
  groups, backreferences, non-greedy quantifiers, or lookaround.
- `exec()`-captured HTTP bodies and command output are subject to capture
  size limits; use `scHttpDownload` (stream to file) for large payloads.
- A stray file in the cwd named `--version`/`--help` shadows those `kr`
  flags when run from that directory (`kr` tests `-f "$1"` relative to
  cwd) — run `kr --version` from any other directory. (Such files in a
  repo root are accidents of shell redirection, not source.)

## Tests

```sh
export KRYPTON_ROOT="$PWD"; export PATH="$PWD:$PATH"
bash tests/kr_smoke.sh            # runner matrix + k:script (run from /tmp is fine)
bash tests/test_script_http.sh    # Phase 2 client + Phase 3 server, localhost only
./examples/kryptscript/phase1_everyday.ks Ada
./examples/kryptscript/phase3_power.ks
./examples/kryptscript/importsearch/main.ks Ada
```

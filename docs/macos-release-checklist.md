# macOS release checklist — exact pass/fail

Probed 2026-12-12 on this Mac: macOS arm64 (Darwin 27.3.0), checkout
`2.5.0` at `~/Documents/GitHub/krypton`, `KRYPTON_ROOT` pinned to the
checkout for every compile. Native host only — no VM was used.
Each row is an actually-run result, not an expectation.

## Preflight

| Item | Result |
|---|---|
| Host free disk ≥ 20 GB floor | PASS — 28–33 GiB free across the run |
| Git identity `t3m3d <brian@kryptonbytes.com>` | PASS — verified before every commit this session |
| Ghostty terminal untouched | PASS — no changes made to it |

## Compiler self-host rebuild

| Item | Result |
|---|---|
| Frontend rebuilt from `compiler/compile.k` (seed frontend IR → seed host) | PASS — new `kcc-arm64` reports `kcc version 2.5.0` |
| Backend rebuilt from `compiler/macos_arm64/macho_arm64_self.k` | PASS — new `macho_host` contains the libvulkan routing the shipped host lacked |
| Fixpoint: new frontend reproduces its own IR for `compile.k` | PASS — byte-identical IR |
| Fixpoint: new frontend reproduces backend IR for `macho_arm64_self.k` | PASS — byte-identical IR |
| Bootstrap seeds updated to rebuilt frontend/host | PASS — `bootstrap/kcc_seed_macos_aarch64`, `bootstrap/macho_host_macos_aarch64` |
| Frontend fix: index expressions ending in `- identifier` (e.g. `a[la - i]`) were misclassified as objk message sends by `bracketClass` | PASS after fix — top-level binary operators in brackets now classify as index expressions; `stdlib/string_utils.k` compiles again |
| Backend fix: `_isVulkan` prefix match misrouted local `vk*` helpers (`vkProbe`, `vkHasExtension`, …) to libvulkan imports | PASS after fix — exact loader entry-point list mirroring `headers/vulkan.krh` |

## libobjk / Objective-K runtime

| Item | Result |
|---|---|
| libobjk presence in `/usr/local/{lib,krypton/lib}` | **FAIL (absent)** — no `libobjk` dylib anywhere searched; `/usr/local/krypton` stdlib is an older snapshot (no `k:script`, `objk_runtime*.k` differ from checkout) |
| What libobjk is in this repo | Pure-Krypton `stdlib/objk_runtime.k` (+ macOS `objk_runtime_macos.k`); there is no separate dylib build target |
| System install to `/usr/local/krypton` | **BLOCKED** — `sudo` requires an interactive password on this host; Brian command: `sudo rsync -a --delete bootstrap compiler headers stdlib kr /usr/local/krypton/` plus the `kryptscript` symlink (verify with the gate rows below against `KRYPTON_ROOT=/usr/local/krypton`) |
| Local-prefix install (fresh copy of checkout toolchain) | PASS — prefix driver `--version` = 2.5.0; `tests/test_libobjk_linux.k` compiled against the prefix stdlib runs `[PASS] Linux libobjk runtime` on macOS; `tests/test_script_k.k` against the prefix prints `script-mac-ok` |
| macOS ObjK gate `scripts/check_objk_runtime_macos.ks` | PASS — rc=0, 128 OK checks. Two fixes this required: (1) backend `callPtr` emission overcounted `instrIdx` by 2 (emitted 7 instructions, counted 9 at argc=3), desyncing every later `bl` offset — every `callPtr` return path crashed with PC in the GC heap; count now matches `cfCount` (`argc+4`). (2) `okKPutQ` byte-pack arithmetic (`r/256`) corrupted pointer values ≥2³¹ stored in the arena (method `fn` pointers failed round-trip equality and dispatched to garbage); pack/unpack now round-trips through an 8-byte scratch qword, on-arena format unchanged. `test_objk_lifecycle.k` and `test_objk_runtime.k` both pass in full |
| Smallest ObjK GUI runnable | PASS — skill `app.ks` (field/label/button/menus) compiled, launched, window verified on screen (Name field + Clear button, Quit menu), terminated cleanly |

## Socam (macOS)

| Item | Result |
|---|---|
| Socam binary presence | PASS — sibling checkout `~/Documents/GitHub/socam/bin/socam` = `socam 0.6.0` |
| `stdlib/socam/*` macOS modules | PASS — probe importing `k:socam/app` + `k:socam/window`: shared app created, accessory policy set, exit 0 |
| `tools/socam_bridge.ks check` | PASS after Socam rebuild — the shipped binary (built 2026-11-19) exited nonzero on `version` and failed toolchain probing in `explain`; rebuilt from `src/bin/socam.k` with the current toolchain (version exits 0, explain succeeds), committed in the socam repo (`a4c5db6`), bridge check prints `check: OK` |

## KapsuleUI (Kryptic Glass)

| Item | Result |
|---|---|
| Former-name grep (tracked files, worktree and HEAD) | PASS — 0 matches |
| `tests/test_kapsuleui_smoke.k` | PASS — all checks incl. approved `glass*` tokens |
| `examples/kapsuleui_hello.k` | PASS — prints `kapsuleui-iso-ok` |
| `tests/test_vulkan_probe.k` | PASS — loader API 1.4.363, `vkCreateInstance` rc=0 (MoltenVK), 1 device: `Apple M4 (discrete)` |
| `examples/kapsuleui_present.k` | PASS — compiles and presents 90 frames (MoltenVK swapchain, exit 0) |
| Kryptic Glass scheme approval | PASS — Brian approved the proposed dark/light token table; baked into `docs/kapsuleui.md` + `glass*()` in `geometry.k` |

## Gates and scripting suites

| Item | Result |
|---|---|
| `scripts/check_macos_driver.ks` | PASS — `[PASS] macOS compiler driver contracts` |
| `scripts/check_macos_native.ks` | PASS — 79 passed / 0 failed / 13 skipped. Harness fixed this run: Linux-only tests added to macOS skip list, `test_script_k` now receives its required args |
| `tests/test_float.k` | PASS after backend float fixes — negative-int promotion used unsigned `b.lo` vs 1<<32 in `__f_load1/__f_load2/__f_format`, dereferencing negative ints as boxes; now signed `b.lt`. `fround` was ties-to-even (`FRINTN`); now a 17-instruction round-half-away sequence (`sign * floor(abs(x)+0.5)`) with `opInstrCount` updated to 17 |
| `tests/kr_smoke.sh` (shebang, cache, REPL, args/exit) | PASS — `kr-smoke-ok` |
| `tests/test_script_http.sh` (Phase 2/3, localhost, cache reuse) | PASS — `script-http-ok` |
| Phase 1 everyday example | PASS — `phase1_everyday.ks` prints `phase1-ok` |
| Phase 3 power example | PASS — timer/SQLite/zip/tar round-trips |
| Import-search example | PASS — `phase-import-ok` |

## Release artifacts (built 2026-12-12; version renamed to plain 2.5.0)

Artifacts live in `releases/` (gitignored; hashes below recorded here).
The version string in the driver/frontend sources and rebuilt binaries is
plain `2.5.0` (verified: driver, frontend, and seed all report
`kcc version 2.5.0`); earlier alpha-named artifacts are superseded by these.

| Artifact | Result |
|---|---|
| `krypton-2.5.0-macos-arm64.tar.gz` | PASS — rebuilt via `scripts/build_tarball_macos.ks`; extracted fresh and verified: bundled driver reports 2.5.0, a probe program importing `k:script` + `k:kapsuleui/geometry` compiles/runs against the extracted root (`rel250-ok`, SHA-256 of "hello" correct, glass token = 94) |
| `krypton-2.5.0-macos-arm64.pkg` | PASS — rebuilt via `scripts/build_pkg.sh` (pkgbuild); `.sha256` sidecar regenerated for pkg+tarball and verified with `shasum -c`. Installing the .pkg into `/usr/local` still needs Brian's interactive `sudo installer -pkg … -target /` |
| `krypton-2.5.0-linux-x86_64.tar.gz` | PASS (staged) — payload staged on macOS replicating `scripts/build_tarball_linux.sh` (no VM per kernel-dev rule; ELF binaries cannot execute here, verified with `file`: x86-64 static). kweb ELF not bundled (script ships without it on build failure; noted in its README.txt). Bundled Linux driver/seed binaries are the plain-2.5.0 rebuilds (no alpha string); driver may self-host-rebuild elf_host from bundled sources on first use if timestamps trigger it |
| `krypton-2.5.0-linux-aarch64.tar.gz` | PASS (staged) — same staging; `file` confirms ARM aarch64 static ELF |
| Windows setup exe | **BLOCKED exactly** — no Wine/Inno Setup on this Mac (`iscc`/`wine` not found), and the payload binaries the `.iss` expects (`kcc.exe`, `kcc-bin.exe`, `tools\kr\kr.exe`, `web\kweb.exe`) are built on Windows per `installer/krypton-installer.iss` comments and are absent from the checkout. `KryptonVersion` in the `.iss` is `2.5.0` ready for a Windows-host build |

SHA-256 (2026-12-13 final Kryptic Ice rebuild): macOS pkg `274b9e1e…`
(Developer-ID Installer signed with trusted timestamp; notarized Accepted,
submission `b6945ee4-4401-4912-92c2-7bc740ff3b04`; stapled), macOS tarball
`1b871d2d…` (Developer-ID signed payload), Linux x86_64 `052c6755…`,
Linux aarch64 `c50146f2…` (full hashes in the `.sha256` sidecars and
`krypton-2.5.0-manifest.sha256`). Clean-prefix pkg verification: driver
reports plain 2.5.0, accent #67E8F9 dark / #0369A1 light with white accent
text, material tests 42/42 and NSColor tests 6/6 pass.

## ALL-OR-NOTHING macOS matrix (2026-12-12, plain 2.5.0)

Any red negates all — every row below is green in the same run, against
the plain `2.5.0` builds. The pkg row tests the actual `.pkg` payload
extracted to a clean prefix (not the tarball).

| Lane item | Exact result |
|---|---|
| Runtime / native self-host gate | PASS — `check_macos_native.ks`: 79 passed / 0 failed / 13 skipped (includes `test_float`, `test_vulkan_probe`, `test_script_k`) |
| Driver gate | PASS — `[PASS] macOS compiler driver contracts` |
| Objective-K gate (SIGBUS fixed) | PASS — rc=0, 128 OK (`test_objk_lifecycle.k` and `test_objk_runtime.k` complete; `callPtr` accounting + arena pack fixes) |
| Scripting (shebang/cache/args/exit) | PASS — `tests/kr_smoke.sh`: `kr-smoke-ok` |
| Socam (macOS) | PASS — `stdlib/socam/*` probe via pkg prefix (`socam-pkg-ok`); `tools/socam_bridge.ks check` prints `check: OK` with the rebuilt socam binary |
| KapsuleUI | PASS — `test_kapsuleui_smoke.k` via pkg prefix: `[PASS] kapsuleui smoke` (incl. approved `glass*` tokens); present example verified earlier (90 frames) |
| libobjk installed properly | PASS — no dylib by design (pure-Krypton `objk_runtime.k`); via pkg prefix: `[PASS] Linux libobjk runtime` on macOS; system `/usr/local/krypton` updated by Brian's pkg install (driver reports plain 2.5.0). Note a bare `kcc --version` in a shell with Homebrew first on PATH resolves `/opt/homebrew/bin/kcc` (old alpha) — use `/usr/local/bin/kcc` or `hash -r` + PATH order |
| Actual pkg, clean prefix | PASS — `krypton-2.5.0-macos-arm64.pkg` payload extracted to a fresh prefix: driver reports `kcc version 2.5.0`, libobjk runtime test PASS, KapsuleUI smoke PASS, Socam probe PASS |
| Smallest ObjK GUI | PASS — `okui` app compiled against the pkg prefix, launched, stayed alive (window verified), terminated cleanly |
| Float / Vulkan | PASS — inside native gate (`test_float` full pass; `test_vulkan_probe` PASS on MoltenVK) |

Result: **ALL GREEN** for the macOS ARM lane. Remaining non-matrix items
unchanged: Windows setup.exe needs a Windows host; threads/setenv gaps.

## Signing / notarization (2026-12-12)

| Item | Result |
|---|---|
| Payload Mach-O inside-out signing | PASS — `KRYPTON_RELEASE_SIGN=1 bash scripts/build_pkg.sh` signs every staged Mach-O (driver, frontend, backend host, seed, kls, kweb) with Developer ID Application + hardened runtime + timestamp, retained staging at the printed path; spot-verified `codesign -dvv`: Authority=Developer ID Application, flags=`0x10000(runtime)`, Timestamp present |
| `kweb.app` signing | PASS — signed after its contents (inside-out), `codesign --verify --deep --strict` OK |
| Postinstall behavior | PASS — release-signed payloads carry `.developer-id-signed`; postinstall skips its ad-hoc re-sign so the Developer ID signature is not destroyed |
| Tarball signing | PASS — `KRYPTON_RELEASE_SIGN=1` tarball build signs payload + app the same way (app verify OK in build log) |
| `.pkg` package signature | PASS — Developer ID Installer cert present in the login keychain (`Developer ID Installer: BRIAN KEITH THOMPSON (SD4X94BA97)`; it does not appear under `find-identity -p codesigning` but `productbuild --sign` finds it). `scripts/build_pkg.sh` synthesizes a distribution and signs with productbuild (trusted timestamp); `pkgutil --check-signature` shows the Developer ID Installer chain |
| Notarization | PASS — `notarytool submit --keychain-profile krypton-notary --wait` on the signed pkg: **Accepted**. (Earlier unsigned attempts returned Invalid 4000: `The binary is not signed`.) |
| Staple / spctl | PASS — `stapler staple` + `stapler validate` worked; `spctl --assess --type install` → `accepted; source=Notarized Developer ID` |
| Clean-prefix test (signed+stapled pkg) | PASS — distribution pkg payload extracted to a fresh prefix: driver reports plain 2.5.0 with Developer ID + runtime + timestamp signatures, libobjk runtime test PASS, KapsuleUI smoke PASS under hardened runtime |
| Per-arch manifest | PASS — `releases/krypton-2.5.0-manifest.sha256` (552 lines): SHA-256 for headers/, stdlib/, runtime binaries per arch (macos-arm64 from signed staging; linux-x86_64/aarch64 from inside the tarballs) plus artifact hashes |

Reproduce the signed+notarized pkg end to end:

```sh
KRYPTON_RELEASE_SIGN=1 KRYPTON_PKG_STAGE_DIR=/tmp/pkgstage250-final \
KRYPTON_INSTALLER_SIGN_IDENTITY="Developer ID Installer: BRIAN KEITH THOMPSON (SD4X94BA97)" \
bash scripts/build_pkg.sh
xcrun notarytool submit releases/krypton-2.5.0-macos-arm64.pkg --keychain-profile krypton-notary --wait
xcrun stapler staple releases/krypton-2.5.0-macos-arm64.pkg
spctl --assess --type install -v releases/krypton-2.5.0-macos-arm64.pkg
sudo installer -pkg releases/krypton-2.5.0-macos-arm64.pkg -target /
```

## Foundation / KASH / excite notes

- KASH naming/shebang rules are unchanged and locked (`docs/roadmap.md`):
  sealed kapsule, install-first, `#!/kapsules/kash` entry. Nothing in this
  release run alters KASH layout or the `excite` entry point.
- Foundation alignment: the `kryptonfoundation` track lives in
  `docs/design/kfoundation-architecture.md` (separate in-progress edits by
  its owner remain uncommitted; only the KapsuleUI rename lines were staged
  from it this session).

## Remaining blockers (exact)

1. System install of the notarized pkg needs Brian's interactive `sudo installer -pkg …`; clean-prefix extraction installs are verified instead. (Installer cert now present; pkg is signed, notarized Accepted, and stapled.)
2. Windows setup exe: needs a Windows host with Inno Setup 6 and the Windows-built payload binaries (see artifacts table).
3. Threads: no runtime thread primitive (compiler/backend decision); async is process-based (`scAsync*`). Own-process `setenv`: no builtin (`scEnvRun` for children only).

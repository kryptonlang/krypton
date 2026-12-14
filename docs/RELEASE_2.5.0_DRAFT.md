# Krypton 2.5.0 — DRAFT RELEASE NOTES

**Status: DRAFT — RELEASE GATE RED. DO NOT PUBLISH.**

All-or-nothing rule: every platform/feature cell below must be green
with dated, executed evidence before 2.5.0 ships. Any red cell negates
the whole release. Cells marked NOT RUN, MISSING, or PARTIAL are
blockers, not claims. Prepared 2026-12-12.

Version identifiers already carry plain **2.5.0** (seed, drivers,
libobjk runtime and docs synchronized in commit `a3449774c`; see
`CHANGELOG.md` [2.5.0]). That bump does not satisfy this gate: the
cells below are the publish criteria, several are red, and nothing
has been deployed or published under this lane. Until every cell is
green with dated evidence, 2.5.0 must not be presented as released
on any platform with a red cell.

## Gate summary

**RED.** Blockers:

1. Linux x86_64 KapsuleUI smoke + standalone libobjk suite: not yet
   re-run on x86_64 (compiler gate + Socam smoke green 2026-12-12).
2. Windows ARM64: documented guest results exist (see matrix) but
   were not re-run this lane; Socam missing; KapsuleUI Vulkan bridge
   missing. No Windows ARM64 bootstrap driver binaries in `bootstrap/`.
3. Linux aarch64: evidence dated 2026-12-11 (Lima aarch64 host), not
   re-run this lane.
4. macOS ARM64 Vulkan bridge: not executed this lane. (Socam probe
   PASS-D via pkg clean-prefix — see matrix.)
5. BSD (FreeBSD): scaffold only — see feasibility below. BSD is not
   part of the 2.5.0 platform list unless the seed pass lands.
6. Repo macOS frontend binary: SIGKILLed at exec from its repo path
   (`com.apple.macl` on the 2026-12-12 18:47 rebuild; identical bytes
   run from other directories, installed copy works). Builds use the
   staging root (installed frontend + repo stdlib) until the label is
   removed (`sudo xattr -d com.apple.macl`). Regression:
   `scripts/check_frontend_exec.sh` (fails until fixed, by design).

## Platform matrix

Legend: **PASS** = executed with evidence · **PASS-D** = passed on the
dated evidence shown, not re-run this lane · **NOT RUN** = no executed
evidence · **MISSING** = documented absent · **PARTIAL** = documented
incomplete.

| Feature | macOS ARM64 | Linux aarch64 | Linux x86_64 | Windows ARM64 |
|---|---|---|---|---|
| Compiler + hello/smoke | PASS 2026-12-12 (hello.k + smokes compiled and ran on this host) | PASS-D 2026-12-11 (panel app and demos built+ran, Lima aarch64) | PASS-D 2026-12-12 (`scripts/check_linux_x86_64.sh` green from clean-prefix tarball install under qemu-x86_64 on Lima aarch64; driver/frontend/seed all `kcc version 2.5.0`; readLine + unhandled-THROW probes pass) | NOT RUN this lane |
| Objective-K / libobjk | PASS 2026-12-12 (`tests/test_objk_full.k` all PASS) | PARTIAL — `tests/test_libobjk_linux.k` exists; Linux launcher exercised the objk runtime 2026-12-11; standalone suite not re-run | NOT RUN | PASS-D documented (`test_libobjk_windows_arm64.k` PASS in Windows 11 ARM64 guest; `docs/design/kfoundation-architecture.md`) + objkwin PARTIAL (`environ` supported; ObjC interop gaps remain) |
| Socam | PASS-D 2026-12-12 (probe PASS via pkg clean-prefix, `docs/macos-release-checklist.md`; not re-run this lane) | PASS-D 2026-12-11 (Choc Linux demo presented under headless Weston) | PASS-D 2026-12-12 (`objk_counter --smoke` all PASS under headless Weston via qemu-x86_64; binary byte-identical to aarch64-host-linked build) | MISSING — no Win32 sibling; macOS adapter is ObjC/AppKit and cannot run there (documented) |
| KapsuleUI core + Kryptic Glass | PASS 2026-12-12 (`tests/test_kapsuleui_smoke.k` all PASS incl. glass dark/light) | PASS-D 2026-12-11 (Synapse KapsuleUI panels rendered under Weston) | NOT RUN | PASS-D documented (core works at runtime in Windows ARM64 guest) |
| KapsuleUI Vulkan bridge | NOT RUN this lane | NOT RUN this lane | NOT RUN | MISSING — `vkEnumerateInstanceVersion` unsupported (documented) |
| kr scripting | NOT RUN fresh this lane (`tests/kr_smoke.sh` exists) | NOT RUN fresh this lane | NOT RUN | NOT RUN this lane |

## BSD feasibility (exact)

Scope assessed: FreeBSD x86_64 (the only BSD backend in tree).

- **Compiler backend — scaffold only, never run on FreeBSD.**
  `compiler/freebsd_x86/elf.k` (6,448 lines) exists and its README
  states: "scaffolded, parses on macOS, needs first FreeBSD seed
  pass." The expected `bootstrap/kcc_seed_freebsd_x86_64`,
  `kcc_driver_freebsd_x86_64`, and `elf_host_freebsd_x86_64` binaries
  do **not** exist in `bootstrap/`, and `compiler/compile.k` has no
  FreeBSD driver wiring. Feasible next step is exactly the README
  smoke pass (`scripts/bootstrap_freebsd_from_linuxulator.sh`, build,
  hello, file IO) on a FreeBSD host. Until that runs: **not a 2.5.0
  platform**.
- **Objective-K — not feasible today.** The macOS facade is
  AppKit/Foundation/libobjc (`docs/objective_k.md`: "Linux/BSD GUI
  parity remains future work"). BSD ships libobjc2, not AppKit; a BSD
  facade is a new port, not a build flag. The K-owned core concepts
  are portable in principle; on BSD they are **unproven**.
- **Socam — no BSD sibling.** Siblings today: macOS (ObjC/AppKit) and
  Linux (Wayland). FreeBSD supports Wayland, so a `socam_bsd` Wayland
  sibling adapted from `socam_linux` is feasible in principle, but it
  does not exist. **Not in 2.5.0.**
- **KapsuleUI — core feasible, bridge unproven.** Geometry/view/
  compositor/Kryptic Glass are pure Krypton and already run on macOS
  ARM, Linux aarch64, and documented Windows ARM64 — they will run on
  BSD as soon as any BSD compiler/runtime actually executes. The
  Vulkan bridge on BSD is untested (loader availability ≠ support).

## Release assets inventory (present in `bootstrap/`)

- macOS ARM64: driver, seed, host (`kcc_driver_macos_aarch64`, …).
- Linux aarch64: driver, seed, host, optimizer.
- Linux x86_64: driver, seed, host, optimizer. (Present ≠ tested.)
- Windows x86_64: driver `.exe`, seed, hosts. (Not a 2.5.0 target
  platform in this draft.)
- Windows ARM64: **no bootstrap driver binaries** — source only under
  `compiler/windows_arm64/`. Producing shippable ARM64 Windows assets
  is itself a gate item.

## To green

1. Execute Linux x86_64 KapsuleUI smoke + standalone libobjk suite
   (compiler gate + Socam smoke already green via qemu-x86_64).
2. Re-run the Windows ARM64 guest suite; either land a Socam Win32
   sibling and Vulkan bridge support, or formally descope Socam and
   the Vulkan bridge from the Windows ARM64 2.5.0 claim.
3. Re-run Linux aarch64 smokes fresh on the target host.
4. Execute macOS Socam + Vulkan bridge smokes.
5. Produce Windows ARM64 bootstrap assets; verify installer arch
   selection (ARM64 vs x64) on both.
6. BSD: only joins the matrix after the FreeBSD seed pass succeeds.
7. Brian's exact approval to publish. Until then this file stays a
   draft and nothing deploys.

## Notes

- Core (all platforms): kapsuleui/geometry @ `k:kapsuleui/geometry` (shebang
  `#!/kapsules/kash`) — Kryptic Ice theming with variant C baked default.
- KSH (Krypton Shell) is hidden/unlisted and makes no 2.5.0 release claim.
- Site copy for 2.5.0 (KapsuleUI, Kryptic Ice) is prepared locally and built,
  but **not deployed**; live site still serves the previous copy until
  Brian approves.

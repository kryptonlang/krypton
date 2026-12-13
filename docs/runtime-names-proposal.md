# Runtime naming proposal (/runtime + *.runtime) — DRAFT for Brian

Status: proposal only. The locked authority remains
`docs/design/kfoundation-architecture.md` ("Do not rename"). Nothing
here renames a shipped file until Brian approves; every new name lands
as an alias first, old names keep working.

## Audit: names on disk today (2026-12-12)

| Thing | File/binary name | Import name | Repo/dir |
|---|---|---|---|
| Core runtime (locked) | `kryptonfoundation.dll` / `libkryptonfoundation.{so,dylib}` | namespace `Krypton.Foundation` | `krypton/` (stdlib + bootstrap seeds) |
| ObjK object runtime (internal part of core) | — (source: `objk_runtime.k`, `objk_runtime_macos.k`) | `k:objk_runtime` | `libobjk/` repo, copied into `krypton/stdlib/` |
| Socam | `socam.dll` (macOS label; Linux is source modules) | `socam/*.k` relative imports | `socam/` repo, `krypton/stdlib/socam/` |
| KapsuleUI | `kapsuleui.dll` (label; Linux/macOS run as source stdlib + seeds) | `kapsuleui/*.k` under stdlib | `kapsuleui/` repo, `krypton/stdlib/kapsuleui/` |
| KBI runtime | — | `k:kbi_runtime` | `krypton/stdlib/` |
| Krypton RT (Windows) | `krypton_rt_windows.dll` | — | `krypton/bootstrap/` |

Inconsistencies this proposal fixes:
- `libobjk` is a repo/dir name that reads like a public library; the
  locked architecture says it is an *internal part* of
  `kryptonfoundation`, "not a public product name" — yet `libobjk/`
  as a top-level repo/dir name contradicts that.
- Import names mix `k:objk_runtime` (underscore, file-named) with
  relative paths for Socam/KapsuleUI; no uniform runtime namespace.
- Install layout has no `/runtime` root: runtimes live inside the
  toolchain tree (`$PREFIX/stdlib/...`), indistinguishable from
  compiler support files.
- Kryptos distinction (Brian): these are **runtimes**, not libraries.
  Names should say `runtime`, paths should say `/runtime`.

## Proposal

New canonical names (aliases first, no break):

| Runtime | Canonical name | Aliases kept forever |
|---|---|---|
| Core | `krypton.runtime` | `kryptonfoundation.dll`, `libkryptonfoundation`, `Krypton.Foundation` |
| ObjK | `objk.runtime` | `k:objk_runtime`, `libobjk` (repo/dir + docs) |
| Socam | `socam.runtime` | `socam.dll`, `socam/*.k` relative imports |
| KapsuleUI | `kapsuleui.runtime` | `kapsuleui.dll`, `kapsuleui/*.k` |

Install layout (new, additive — old paths remain):
```
/runtime/
  krypton.runtime/     (core runtime manifest + version record)
  objk.runtime/
  socam.runtime/
  kapsuleui.runtime/
```
Each entry carries a plain manifest (`name`, `version`, `runtime`
pointer to its core runtime) parseable by the same flat `key = value`
rules as `.kapsule`. Toolchain trees keep shipping today's stdlib
copies; `/runtime` is the installed-runtime registry long-term home
(next to `/kapsules`, not replacing `$PREFIX/stdlib` in 2.5.0).

Import aliases (additive in the frontend table + stdlib shim files):
- `k:krypton.runtime` → core (new shim file `krypton_runtime.k`? naming
  of the shim file itself is Brian's call; proposal: `k:runtime` is too
  loose, keep per-runtime names only).
- `k:objk.runtime` → same module as `k:objk_runtime`.
- `k:socam.runtime`, `k:kapsuleui.runtime` → same modules as the
  relative stdlib paths.

Version rule unchanged: exactly one runtime version number across core
and UI runtimes (locked architecture), reported plain `2.5.0`.

## Kryptic Ice (style rename, aliases only)

`Kryptic Glass` is renamed **Kryptic Ice** as the product name for the
plain-API glass style. No API break: every `glass*` token function in
`stdlib/kapsuleui/geometry.k` keeps working, and matching `ice*`
aliases (`iceWindowBg`, `iceSurface`, `iceRaised`, `iceText`,
`iceSecondaryText`, `iceBorder`, `iceAccent`, `iceAccentText`,
`iceSelection`, `iceWithAlpha`) are the preferred spelling in new
code. Socam's internal `viewGlass*` scene fields are unchanged
(internal, not public API). Docs should say Kryptic Ice going
forward; old docs mentioning Kryptic Glass remain accurate via the
alias rule.

## Rollout (no-break)

1. Docs only (this file) — done as draft.
2. Shim import names in FE table + stdlib shim files; old names tested
   to still compile (gate: socam counter + kapsuleui smoke unchanged).
3. `/runtime` registry entries written by installers next to existing
   stdlib copies (additive; nothing moves).
4. `libobjk/` repo dir keeps its name (alias); public docs prefer
   `objk.runtime` (internal part of Krypton Foundation).

Open decisions for Brian: shim file naming, whether `/runtime` is
system-root (`/runtime`) or under the toolchain prefix
(`$PREFIX/runtime`) for the plain tarballs, and whether
`krypton.runtime` eventually replaces `kryptonfoundation` as the
public product name (locked doc currently forbids rename — Brian's
call overrides).

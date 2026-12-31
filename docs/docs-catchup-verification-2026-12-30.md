# Krypton / Objective-K Documentation Catch-Up Verification (2026-12-30)

Scope: verification pass (inventory + firsthand disk checks). No doc rewrites. No code fixes.
Method: INVENTORY → VERIFY → report. Claims checked against compiler source on disk.
Performer: t3m3d. No AI attribution.

## Inventory (disk)

- Repo (git): `/Users/t3m3d/Documents/GitHub/kryptonlang/krypton` (HEAD at verification start: `d70303010 docs: C16 settle current - ISO catalog settlement, Kernel lane commits, Kryptos 79/100, ayo front slot VERIFIED, old-path backfill`)
- Formal grammar (ONE): `grammar/krypton.ebnf` — 21,251 bytes (verified: `wc -c` = 21251). Header: "Version 2.3.0 — June 2026"; states "Matches compiler/compile.k implementation."
- Spec tree: `docs/spec/grammar.md` (18,297 B), `docs/spec/functions.md` (41,009 B), `docs/spec/types.md` (11,732 B), `docs/spec/gui.md` (13,529 B) — all present on disk.
- Docs tree: `docs/` contains 50+ markdown files (see `find docs -maxdepth 3 -type f` inventory), including `docs/objective_k.md`, `docs/kryptscript.md`, `docs/imports.md`, `docs/objk_runtime_macos.md`, `docs/objk_appkit_events_macos.md`, `docs/spec/*`, design notes, release notes, and `docs/compiler-settle-2026-12-27.md`.
- Compiler source (reference): `compiler/compile.k` (6,151 lines), plus backend dirs `macos_arm64/`, `kryptos_aarch64/`, `linux_x86/`, `linux_aarch64/`, `freebsd_x86/`, `windows_x86/`, `windows_arm64/`, `ios_arm64/`, `wasm32/`, and `compiler/llvm.k`, `compiler/optimize.k`, `compiler/run.k`, `compiler/snek.k`.

## Two-tree / canonical-source note (NOT resolved)

- Two spec/grammar representations exist: `grammar/krypton.ebnf` (21,251 B, EBNF) and `docs/spec/grammar.md` (18,297 B, prose spec). Sizes and formats differ. Which tree is canonical is Brian's open call. This verification inventories both and names the disagreement; it changes neither.

## Verified claims (sampled, firsthand)

| Claim (source) | Disk evidence | Result |
|---|---|---|
| `grammar/krypton.ebnf` exists and is 21,251 B (task statement / grammar header) | `wc -c grammar/krypton.ebnf` => 21251 | VERIFIED |
| Grammar header declares "Version 2.3.0 — June 2026" and "Matches compiler/compile.k implementation" | `grammar/krypton.ebnf` lines 1-5 | VERIFIED as a claim present in grammar; "matches implementation" is a broad claim only sampled below (not fully proven) |
| Grammar declares `callPtr` native macOS arg limit (0..8 after pointer operand) as semantic rule | `grammar/krypton.ebnf` line 11 states this; `compiler/compile.k` contains `callPtr` in builtin list (line 2570) and routes through `BUILTIN callPtr` (lines 2544-2560) | PARTIALLY VERIFIED: `callPtr` exists in compiler/builtin surface; the exact 0..8 limit is a semantic/backend constraint not exhaustively proven by this grep-only check (backend enforcement not traced) |
| Grammar/EBNF declares import prefixes `k:`/`core:`/`head:`/`headers:` and direct paths | `compiler/compile.k` handles `prefix == "k"`, `core`, `head`, `headers` mapping to `/stdlib/` and `/headers/` (lines ~4926-4948) | VERIFIED (prefix handling present in compiler) |
| Grammar declares `objk` declarations (`objk protocol/object/require/method`) | `compiler/compile.k` has `irObjKType` (366), `objkStatic*` helpers, `irObjKSetup` (554), `bracketClass` returns `"objk"` (1418/1424/1799/2011/4822) | VERIFIED (objk parsing/lowering hooks present) |
| Grammar declares `jxt` block / `inc` forms | `compiler/compile.k` recognizes `jxt` keyword (355) and parses `jxt` (782+) | VERIFIED (present) |
| Grammar declares `callback` decl | keyword recognized at `compiler/compile.k:356` | VERIFIED (present) |
| Grammar declares `just run` / `go run` entry points | `isKW` recognizes `just` (317) and `go` (318) | VERIFIED (present) |
| `docs/spec/grammar.md` exists (spec tree) | 18,297 B on disk | VERIFIED (exists; content parity vs ebnf not fully diffed — two-tree question left open) |
| `docs/spec/functions.md` exists | 41,009 B on disk | VERIFIED |
| `docs/spec/types.md` exists | 11,732 B on disk | VERIFIED |
| `docs/spec/gui.md` exists | 13,529 B on disk | VERIFIED |
| Objective-K runtime docs exist (`docs/objective_k.md`, `docs/objk_runtime_macos.md`, `docs/objk_appkit_events_macos.md`) | files present in docs inventory | VERIFIED (present) |
| Compiler version surface `kccVer = "2.5.0"` | `compiler/compile.k:4698` defines `let kccVer = "2.5.0"`; `kcc.ks:30` defines `VERSION()` => `"kcc version 2.5.0"` | VERIFIED (value matches; some older settle-doc line numbers drifted) |
| Compile.k size claim context | `compiler/compile.k` is 6,151 lines | VERIFIED (measured) |

## Disagreements / drift named (code vs doc/spec)

1. **Line-number drift in settle record (doc-side drift):** `docs/compiler-settle-2026-12-27.md` cites `compiler/compile.k:4704` for `kccVer` and `compiler/compile.k:1079` for `compilerInputFile()` start. Current source: `kccVer` is at `compiler/compile.k:4698` (value unchanged `2.5.0`); `compilerInputFile()` starts at 1075 with `i = 0` at 1076. Main arg loop `while argIdx < argCount()` is at 4742 (matches settle doc). Classification: doc line references stale due to source drift; underlying code facts remain correct.
2. **Two grammar representations (docs/spec vs grammar/ebnf):** `grammar/krypton.ebnf` (21,251 B) and `docs/spec/grammar.md` (18,297 B) both exist. Not reconciled here; canonical-source choice is Brian's open call. No change made.
3. **`callPtr` arg-limit enforcement:** grammar states 0..8 arg semantic rule; compiler exposes `callPtr` as builtin. This verification did not trace backend enforcement; labeled PARTIALLY VERIFIED (not a contradiction, just not fully proven).

## Spec-only / not-fully-runtime-verified (labeled)

- Grammar header's blanket claim "Matches compiler/compile.k implementation" — treated as a spec claim; only sampled items above were checked. Not a full conformance proof.
- Objective-K semantic/runtime contracts described in grammar header comments (auto-import `k:objk_runtime_macos`, `__objkRuntime` handle creation, main-thread/lifetime rules for AppKit callbacks) — documented as spec/semantic contracts; not runtime-executed in this pass.
- `docs/spec/types.md` and `docs/spec/gui.md` content — inventoried/present; no line-level claim-by-claim proof performed in this pass.

## Limits

- This is a verification inventory + sampled claim check, not a full formal proof of every doc claim across 50+ docs.
- No compiler code changed. No docs rewritten. No two-tree canonical decision made.
- 2.5.1-dev material not touched/published.

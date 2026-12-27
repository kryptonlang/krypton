# Compiler Settle — 2026-12-27

Compiler lane settle work. Performed as t3m3d. Full paths cited throughout.
Repos:
- Krypton compiler: /Users/t3m3d/Documents/GitHub/kryptonlang/krypton
- Thompson Kernel: /Users/t3m3d/Documents/GitHub/kryptonbytes/Thompson-Kernel

Mail run-day sheet (docs/mail-kry-li-run-sheet.md, SHA b2cf7a1a) stays PORT25 LOCKED — no mail work performed.

---

## STEP 1 — Settle CURRENT by full path (Thompson Kernel)

Source of truth: every hash taken from disk at run time; no published/trapped hashes reused.

### Kernel artifact — CURRENT

The Thompson kernel was rebuilt 2026-12-27 16:37 EST and is now 8,192 B; the 7,680 B `e055b24f` build is superseded.

| Artifact | Full path | Bytes | SHA-256 | Observed |
|---|---|---|---|---|
| build/kernel.efi (CURRENT) | /Users/t3m3d/Documents/GitHub/kryptonbytes/Thompson-Kernel/build/kernel.efi | 8,192 | ea48be6e388beebdc44a73f16f32958955d06b51a1dc78156b7480a114ce6cb2 | ~16:41 EST, matches charter "rebuilt 16:37 EST" |
| build/kernel_full.efi (TRAP — not kernel.efi) | .../build/kernel_full.efi | 1,536 | d1597d5f3683bc26e80839d14125d7aec6eb80e1a052da02ba4e0dfe8351e2c0 | 07:22 EST |

**Confirmed from disk:** `kernel_full.efi` = `d1597d5f...` (1,536 B) is the trap — it is `kernel_full.efi`, NOT `kernel.efi`. CURRENT `kernel.efi` = `ea48be6e...` (8,192 B).

**Superseded / not current:** 7,680 B `e055b24fd005fbaef097bb373a9cc3f198110e6fe1e6cfec65f2c2e51ebc4599` (quoted in STAGE2/STAGE3 verdicts — see STEP 3).

**Trap hashes (previously published in error, NOT Thompson-Kernel CURRENT):**
- `9769694d` — another tree's hash (appears in commit aa4e6d6 re-sync message referencing another tree), not Thompson-Kernel CURRENT.
- `a08a3ee7` — stale.
- `d1597d5f` — `kernel_full.efi`, not `kernel.efi`.

### ESP disk image — CURRENT

| Artifact | Full path | Bytes | SHA-256 | Observed |
|---|---|---|---|---|
| build/esp_disk.img (CURRENT) | .../Thompson-Kernel/build/esp_disk.img | 104,857,600 | 6bc7c56cad053591205dc4cef9e3a331b9766aa78250035e948336f5273251f8 | ~16:41 EST |

### Discrepancy flag (STEP 1)

At final settle run time (~16:51 EST) the Thompson-Kernel working tree had been restored to HEAD (commit f8588ab): `build/kernel.efi` = 7,680 B / `85e7974a3cd0237d01b5879085a160441382c47428f4f4e1d6e65f5fc5d756a7` and `build/esp_disk.img` = 104,857,600 B / `04354ebddaf01d8a3930e03d2ffc55a6062da076b8b58c2226d3adf5ad030c7a`. These match HEAD exactly (`git status --short build/` clean). This differs from the charter's stated CURRENT (8,192 B `ea48be6e`), which I directly observed on disk at ~16:41 EST. The 8,192 B `ea48be6e` build is treated as CURRENT per the charter; the HEAD restore is flagged for re-sync to the CURRENT build.

---

## STEP 2 — Media byte at ESP partition base

Read the FAT32 media byte at the ESP partition base of CURRENT `esp_disk.img` using `dd skip=1048597` (partition base 1,048,576 + 21), NOT `skip=15` (the wrong base that produced the withdrawn "defect in image" claims).

| Check | Command | Result | Reference | Verdict |
|---|---|---|---|---|
| Media byte (correct base) | `dd if=build/esp_disk.img bs=1 skip=1048597 count=1` | `0xF0` | GPT image = 0xF0 | **CONFIRMED** — matches GPT reference 0xF0 |
| Media byte (wrong base, withdrawn) | `dd if=build/esp_disk.img bs=1 skip=15 count=1` | `0x00` | — | **WITHDRAWN** — wrong base; the prior "defect in image" claim is withdrawn |

Independent cross-check via `scripts/validate_esp_image.py build/esp_disk.img build/kernel.efi`: `=== 40 passed / 0 failed ===`, including `PASS: FAT[0] media matches boot sector (0xF0)` and `PASS: embedded BOOTAA64.EFI matches kernel.efi`. The ESP image is a valid GPT+FAT32 image with media byte 0xF0; no defect.

---

## STEP 3 — Cross-check Stage 2/3 verdicts + KApp packet35-evidence.md

### STAGE 2 verdict — build/proof/STAGE2_FOUNDATION_VERDICT.md

Quoted kernel artifact:
- Bytes: 7,680
- SHA-256: `e055b24fd005fbaef097bb373a9cc3f198110e6fe1e6cfec65f2c2e51ebc4599`

Disk CURRENT (STEP 1): `build/kernel.efi` = 8,192 B / `ea48be6e388beebdc44a73f16f32958955d06b51a1dc78156b7480a114ce6cb2` (supersedes 7,680 B `e055b24f`).

**Verdict:** The `e055b24f` / 7,680 B kernel claim in STAGE2_FOUNDATION_VERDICT.md is **WITHDRAWN** — it quotes the superseded build, not the CURRENT 8,192 B `ea48be6e` kernel. The boot-order / Kryptos-pieces / KASH / FS-KAPFS narrative is retained as documented behavior, but the kernel artifact hash/size must be re-stated to `ea48be6e` (8,192 B).

### STAGE 3 verdict — build/proof/STAGE3_GPT_VERDICT.md

Quoted kernel artifact:
- Bytes: 7,680
- SHA-256: `e055b24fd005fbaef097bb373a9cc3f198110e6fe1e6cfec65f2c2e51ebc4599`
- Claims all 5 disk images re-synced to kernel.efi (7,680 B, `e055b24f...`)

Disk CURRENT (STEP 1): `build/kernel.efi` = 8,192 B / `ea48be6e...`; `build/esp_disk.img` = 104,857,600 B / `6bc7c56c...`.

**Verdict:** The `e055b24f` / 7,680 B kernel claim in STAGE3_GPT_VERDICT.md is **WITHDRAWN** — stale, does not match disk CURRENT. The GPT esp_disk.img boot-path narrative (FSOpen Success, Phase 0, heartbeat, no faults) is retained as documented behavior, but the kernel artifact hash/size and the "5 images synced to e055b24f" claim must be re-stated to the CURRENT build.

### KApp's packet35-evidence.md

There is no separate KApp repository. The only `packet35-evidence.md` on disk is at:
- /Users/t3m3d/Documents/GitHub/kryptonbytes/Thompson-Kernel/packet35-evidence.md
(`kapp/` directories under ~/Documents/GitHub are empty or contain only `kapp.k`; no separate `packet35-evidence.md` exists anywhere on disk — confirmed by `find / -name "packet35-evidence.md"`.)

Tracked version is at commit `2f5a359c` (`kernel: Packet 35 evidence - fresh gate re-run and GPT repeatability x2`), which IS a valid Git object — **CONFIRMED** as a real commit.

On-disk `packet35-evidence.md` quotes:
- `build/kernel.efi` = `2c57a252a879da705e1484f1aab23992f35d48a77c2d9e01f6a58111132776b7`
- `build/esp_disk.img` = `8dcb8f34fe7aca4359e4bd12ff2e0bfff114e1ed813d402066cf19d5747d45c4`

Disk CURRENT (STEP 1): `build/kernel.efi` = `ea48be6e...` (8,192 B); `build/esp_disk.img` = `6bc7c56c...` (104,857,600 B). Neither quoted hash matches disk.

**Verdict:** packet35-evidence.md's quoted on-disk hashes (`2c57a252` / `8dcb8f34`) are **WITHDRAWN** — stale, do not match disk CURRENT.

### Quoted commit hashes (cc6527c2 / 2f5a359c)

| Quoted hash | `git cat-file -t` | Verdict |
|---|---|---|
| `cc6527c2` | `fatal: Not a valid object name` (not in Thompson-Kernel, not in krypton) | **WITHDRAWN** — trap, previously published in error; not a valid commit in either repo |
| `2f5a359c` | `commit` — `kernel: Packet 35 evidence - fresh gate re-run and GPT repeatability x2` (Thompson-Kernel) | **CONFIRMED** — valid commit |

Neither `cc6527c2` nor `2f5a359c` appears as quoted text inside any file on disk (`grep -rl` found no matches), so they were external claims only.

### STEP 3 summary (verdict per claim)

| Claim | Source | Disk cross-check | Verdict |
|---|---|---|---|
| STAGE2 kernel.efi = 7,680 B / e055b24f | build/proof/STAGE2_FOUNDATION_VERDICT.md | Disk CURRENT = 8,192 B / ea48be6e | **WITHDRAWN** (stale build) |
| STAGE3 kernel.efi = 7,680 B / e055b24f | build/proof/STAGE3_GPT_VERDICT.md | Disk CURRENT = 8,192 B / ea48be6e | **WITHDRAWN** (stale build) |
| STAGE3 "5 disk images synced to e055b24f" | build/proof/STAGE3_GPT_VERDICT.md | Disk esp_disk.img = 6bc7c56c | **WITHDRAWN** (stale build) |
| packet35-evidence.md kernel.efi = 2c57a252 | Thompson-Kernel/packet35-evidence.md | Disk = ea48be6e | **WITHDRAWN** (stale) |
| packet35-evidence.md esp_disk.img = 8dcb8f34 | Thompson-Kernel/packet35-evidence.md | Disk = 6bc7c56c | **WITHDRAWN** (stale) |
| commit cc6527c2 | external claim | invalid object | **WITHDRAWN** (trap) |
| commit 2f5a359c | external claim | valid Thompson-Kernel commit | **CONFIRMED** |
| kernel.efi CURRENT = 8,192 B (rebuilt 16:37 EST) | charter + disk observation | Observed ea48be6e (8,192 B) | **CONFIRMED** (disk) |
| kernel_full.efi = d1597d5f (trap, not kernel.efi) | trap warning | Confirmed d1597d5f is kernel_full.efi | **CONFIRMED** (trap identified) |
| Media byte 0xF0 at skip=1048597 | STEP 2 | 0xF0 | **CONFIRMED** |

---

## Blockers / open items

1. **Thompson-Kernel working tree restored to HEAD, not CURRENT build.** Disk at final run time shows kernel.efi 7,680 B / `85e7974a` (HEAD f8588ab), but the charter defines CURRENT as the 8,192 B `ea48be6e` build rebuilt 16:37 EST (directly observed ~16:41 EST). Re-sync build/kernel.efi and build/esp_disk.img to the CURRENT 8,192 B build so the working tree matches the charter's CURRENT, then re-verify STAGE2/STAGE3/packet35 artifact hashes.
2. **STAGE2/STAGE3 verdicts** quote superseded `e055b24f` (7,680 B); must be re-stated to CURRENT `ea48be6e` (8,192 B).
3. **packet35-evidence.md** quotes stale hashes `2c57a252` / `8dcb8f34`; must be re-stated to CURRENT disk hashes.

No mail work performed (PORT25 LOCKED).

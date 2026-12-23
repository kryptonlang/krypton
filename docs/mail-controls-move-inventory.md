# Mail controls move into krypton-lang - inventory and order

Status: planning only. The move has not started. Tor work has not started.

Repository: `kryptonlang/krypton` (branch `main`).
Current home: `stdlib/kapsuleui/mail.k` plus its tests, examples, and docs.

Open decision: the only thing named `krypton-lang` in the tree is
`krypton-lang/` (the VS Code extension). The mail controls already live in the
Krypton language repo's stdlib. Before the move starts, Brian must say which
target is meant:

1. the Krypton language distribution (stdlib or a sealed `/kapsules` package), or
2. the `krypton-lang` VS Code extension, or
3. the krypton-lang.org site/playground.

The inventory below is target-independent.

## What moves

### Module - `stdlib/kapsuleui/mail.k` (2627 lines, 309 functions)

| section | lines | move tier |
| --- | --- | --- |
| numeric helpers | 46-66 | A (pure) |
| message records | 66-102 | A |
| message source (data interface) | 102-194 | A |
| source interface (adapter protocol) | 194-344 | A |
| table adapter | 344-396 | A |
| folders | 396-467 | A |
| unread indicators and badges | 467-524 | A |
| virtualized message list | 524-698 | A |
| three-pane layout | 698-855 | A |
| fake mailbox data | 855-909 | A |
| thread and grouped views | 909-1146 | A |
| virtualized grouped list | 1146-1193 | A |
| CSV helpers | 1193-1239 | A |
| rich compose and edit | 1239-1607 | A |
| address token field | 1607-1803 | A |
| search with filter chips | 1803-1993 | A |
| swipe actions | 1993-2342 | A |
| mail app shell | 2342-2472 | A |
| compose state, SMTP config, send | 2472-2627 | B (Socam-coupled) |

### Socam coupling (the gate)

- `mail.k` imports Socam directly: `import "../../../socam/src/socam/smtp.k"` (line 44).
- Tier B functions call it: `mailAppSmtpConfig`, `mailAppComposeMessage`,
  `mailAppSend` (`smtpNew`, `smtpConnect`, `smtpEhlo`, `smtpMailFrom`,
  `smtpRcptTo`, `smtpData`, `smtpQuit`).
- Gate: no move until Socam's verified SMTP evidence lands - SMTP tests
  passing on macOS, then Linux.

### Tests

Pure (Tier A), all in `tests/` (gitignored; force-add on commit):

| file | last known result |
| --- | --- |
| `test_kapsuleui_mail.k` | 164 checks |
| `test_kapsuleui_mail_slice2.k` | 158 checks |
| `test_kapsuleui_mail_swipe.k` | 78 checks |
| `test_kapsuleui_mail_source_interface.k` | 67 checks |
| `test_kapsuleui_mail_app.k` | 57 checks |
| `test_kapsuleui_mail_group_virtual.k` | 33 checks |

Socam-dependent (Tier B):

- `test_kapsuleui_mail_socam.k` - imports `socam/src/socam/socam_mail.k`; needs the fake IMAP server fixture. Commit `947e1c638` recorded 46/46 on macOS arm64 and Linux x86_64.
- `test_kapsuleui_mail_app_socam.k` - imports the same Socam adapter.
- `test_kapsuleui_mail_send_socam.k` - uses `mailAppSend` against `socam/tests/fake_smtp_server.py` with `PORT`; this is the SMTP-evidence test.

### Examples

- `examples/kapsuleui_mail_demo.k` (Tier A; prints `demo-ok`, 41 invariants).
- `examples/kapsuleui_mail_app.k` (Tier A; prints `app-ok`, 5 invariants).

### Docs

- `docs/kapsuleui.md`, mail section lines 122-198, plus the run lines in
  "Examples and tests" (lines 200+).

### Interface contract that must survive the move

`sourceKind`, `sourceCount`, `sourceAt`, `sourceFolders`, `sourceMessages`,
`sourceMessageById`, `sourceMarkRead`, `sourceMove`, `sourceUnread`,
`sourceUnreadInFolder`, `sourceFilter`, `sourceUpdateField`, and the adapters
`messageSource*` (memory), `tableMessageSource*` (table), plus the external
Socam IMAP adapter.

## What the move depends on

1. **Socam SMTP evidence** - SMTP tests green on macOS, then Linux. Blocks Tier B
   and, because of the direct import at line 44, blocks moving the file as-is.
2. **Splitting Tier B out of `mail.k`** - the send path must become its own
   module (or move to the Socam side) so Tier A has no Socam import.
3. **Target decision** - which `krypton-lang` destination is meant.
4. **Quiet shared file** - `mail.k` is concurrently edited by the send-path
   lane (`[DBG]` lines appeared in the worktree on 2026-12-22); do not move it
   while another lane is writing it.
5. **Toolchain** - `kcc` on macOS arm64 for the pure suites; Linux x86_64 (or
   the kernel-dev VM) for the dual-platform proof.
6. **Disk** - 13 GiB free on 2026-12-23, below the 20 GB build floor. The move
   itself is source-only, but any rebuild/verification sweep needs the floor
   restored first.

## Order (each phase verified before the next)

0. **Freeze baseline** - record current green counts; confirm `mail.k` matches
   a committed state; no edits while other lanes write it.
1. **Split** - create `mail_core.k` (Tier A) and `mail_send.k` (Tier B, imports
   Socam SMTP); keep `mail.k` as the compatibility entry that imports both, or
   update all callers in the same commit. Verify all pure suites.
2. **Gate check** - read Socam's SMTP evidence: macOS green, then Linux green.
   Stop if either is missing.
3. **Move Tier A** - core module, pure tests, pure examples. Update every
   `k:kapsuleui/mail` reference. Verify on macOS and Linux.
4. **Move Tier B** - send module and the three Socam-dependent tests, only
   after step 2. Verify with the fake SMTP/IMAP fixtures.
5. **Move docs** - the `docs/kapsuleui.md` mail section and run lines.
6. **Remove the old copies** - only after both platforms are green; this is the
   destructive step and needs Brian's go-ahead.

## Verification commands per phase

```sh
export KRYPTON_ROOT=$PWD
kcc tests/test_kapsuleui_mail.k -o /tmp/m1 --fast && /tmp/m1
kcc tests/test_kapsuleui_mail_slice2.k -o /tmp/m2 --fast && /tmp/m2
kcc tests/test_kapsuleui_mail_swipe.k -o /tmp/m3 --fast && /tmp/m3
kcc tests/test_kapsuleui_mail_source_interface.k -o /tmp/m4 --fast && /tmp/m4
kcc tests/test_kapsuleui_mail_app.k -o /tmp/m5 --fast && /tmp/m5
kcc tests/test_kapsuleui_mail_group_virtual.k -o /tmp/m6 --fast && /tmp/m6
kcc examples/kapsuleui_mail_demo.k -o /tmp/d1 --fast && /tmp/d1
kcc examples/kapsuleui_mail_app.k -o /tmp/d2 --fast && /tmp/d2
```

Tier B (after the gate): the Socam fixtures under `socam/tests/` for
`test_kapsuleui_mail_socam.k`, `test_kapsuleui_mail_app_socam.k`, and
`test_kapsuleui_mail_send_socam.k` (the last needs `PORT` of the fake SMTP server).

## Not in this packet

- The move itself.
- Tor work (held until Socam's verified SMTP evidence lands).

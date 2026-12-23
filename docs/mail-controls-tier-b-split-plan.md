# Tier B split plan - Socam SMTP send path out of `mail.k`

Status: plan only. The move has not started. Tor work has not started.
Ghostty and the ISO are not touched.

Snapshot: `kryptonlang/krypton`, branch `main`, HEAD `27dee299d`,
`stdlib/kapsuleui/mail.k` = 2627 lines and clean against HEAD when written.
Line numbers are anchors as of this snapshot; function names are the stable
anchors if the file shifts.

## Target: open question for Brian

The evidence does not settle which `krypton-lang` destination is meant:

- The only in-tree path named `krypton-lang` is `krypton-lang/`, the VS Code
  extension. `krypton-lang/package.json`: `"name": "krypton-lang"`,
  `"publisher": "krypton-lang"`, `"main": "./extension.js"`, MIT, category
  "Programming Languages". Shipped builds exist as
  `extensions/krypton-language-2.3.0.vsix` and `-2.4.8.vsix`.
- `grep -ri mail krypton-lang` returns nothing: the extension does not
  consume mail controls.
- No kapsule, package, or distribution target named `krypton-lang` exists in
  the tree.

Conclusion: **open question** - Brian must name the destination. Candidates
are the Krypton stdlib distribution (current home,
`stdlib/kapsuleui/`), a sealed kapsule package, or the site/playground. This
plan is target-independent.

## Tier B inventory (exact)

| function | lines | role |
| --- | --- | --- |
| `mailAppSmtpConfig(app, host, port, user, pass)` | 2472-2478 | writes smtpHost/smtpPort/smtpUser/smtpPassword |
| `mailAppComposeMessage(app)` | 2480-2492 | builds RFC 5322 text from the compose state |
| `_ensureCRLF(s)` | 2498-2529 | private helper, called only by `mailAppComposeMessage` |
| `mailAppSend(app)` | 2531-2599 | connect/EHLO/MAIL/RCPT/DATA/QUIT, sets sendStatus |

`mailAppView` (Tier A) follows Tier B at 2602-2627: a split must not cut the
file at line 2601.

External symbols Tier B needs:

- From `socam/src/socam/smtp.k` (imported at `mail.k:44`): `smtpNew`,
  `smtpConnect`, `smtpEhlo`, `smtpMailFrom`, `smtpRcptTo`, `smtpData`,
  `smtpQuit`, and `crlf()` (defined at `smtp.k:20`, used 5 times by
  `mailAppComposeMessage`). The `crlf` dependency is exactly why the split
  must keep the smtp.k import on the Tier B side.
- `sockClose(fd)`: POSIX close used on the error paths (`winsock.k` has the
  Windows `sockCloseWin`).
- Tier A helpers: `composeTo`, `composeCc`, `composeSubject`, `composeBody`,
  `composeValid`, `composeError`.
- App fields: `compose`, `smtpHost`, `smtpPort`, `smtpUser`, `smtpPassword`,
  `sendStatus`. `mailApp()` does not initialize them; the send test sets them
  with `setField`.

## Exact new file layout

```
stdlib/kapsuleui/mail.k        module kapsuleui_mail       Tier A (existing)
stdlib/kapsuleui/mail_send.k   module kapsuleui_mail_send  Tier B (new)
```

`mail_send.k`, top to bottom:

1. header comment (Tier B: outbound SMTP for the assembled mail app)
2. `module kapsuleui_mail_send`
3. `import "k:kapsuleui/mail"`
4. `import "../../../socam/src/socam/smtp.k"`
5. `mailAppSmtpConfig`
6. `_ensureCRLF`
7. `mailAppComposeMessage`
8. `mailAppSend`

`mail.k` keeps every other section, including `mailAppView`, the app state
fields, and all pure accessors. Nothing else moves.

## Exact import changes

- `stdlib/kapsuleui/mail.k` line 44: **delete**
  `import "../../../socam/src/socam/smtp.k"`.
- `stdlib/kapsuleui/mail_send.k`: **add** the two imports listed above.
- `tests/test_kapsuleui_mail_send_socam.k`: **add**
  `import "k:kapsuleui/mail_send"` (it currently imports only
  `k:kapsuleui/geometry`, `k:kapsuleui/view`, and `k:kapsuleui/mail`).
- No other file changes imports. 11 files import `k:kapsuleui/mail`, but only
  the send test calls `mailAppSend` / `mailAppSmtpConfig` /
  `mailAppComposeMessage` (verified by grep).
- The Socam receive-side tests keep their imports unchanged.

## Test files per tier, in move order

Tier A (move with the core, Phase 3):

| file | last verified result |
| --- | --- |
| `tests/test_kapsuleui_mail.k` | 164 checks |
| `tests/test_kapsuleui_mail_slice2.k` | 158 checks |
| `tests/test_kapsuleui_mail_swipe.k` | 78 checks |
| `tests/test_kapsuleui_mail_source_interface.k` | 67 checks |
| `tests/test_kapsuleui_mail_app.k` | 57 checks |
| `tests/test_kapsuleui_mail_group_virtual.k` | 33 checks |
| `examples/kapsuleui_mail_demo.k` | 41 invariants |
| `examples/kapsuleui_mail_app.k` | 5 invariants |

Tier B (move only after the gate, Phase 4):

- `tests/test_kapsuleui_mail_send_socam.k` - the SMTP evidence test; needs
  `socam/tests/fake_smtp_server.py` and `PORT`.

Socam-owned, do not move in this lane:

- `tests/test_kapsuleui_mail_socam.k`
- `tests/test_kapsuleui_mail_app_socam.k`

They import `socam/src/socam/socam_mail.k`; re-verify them after the Tier A
move because their `k:kapsuleui/mail` import stays.

Docs: `docs/kapsuleui.md`, mail section lines 122-198.

## Move order and gates

**Phase 0 - freeze baseline.** Confirm `mail.k` matches a committed state and
record the green counts above. Do not edit while another lane is writing the
file.

**Phase 1 - split.** Create `mail_send.k`, delete Tier B (2472-2599) from
`mail.k`, remove the line-44 import, add the two imports to `mail_send.k`,
add the `mail_send` import to the send test. Verify all Tier A suites and that
the send test compiles.

**Phase 2 - gate check.** Read Socam's verified SMTP evidence: tests passing
on macOS, then Linux. Stop if either is missing.

**Phase 3 - move Tier A.** Move the core module, the six pure tests, and the
two examples. Update the 11 `k:kapsuleui/mail` importers. Verify on macOS and
Linux.

**Phase 4 - move Tier B.** Move `mail_send.k` and the send test. Verify with
the fake SMTP server.

**Phase 5 - docs.** Move the mail section and run lines.

**Phase 6 - remove old copies.** Destructive; only after both platforms are
green, and only with Brian's go-ahead.

## Verification commands

```sh
export KRYPTON_ROOT=$PWD
kcc tests/test_kapsuleui_mail.k -o /tmp/t1 --fast && /tmp/t1
kcc tests/test_kapsuleui_mail_slice2.k -o /tmp/t2 --fast && /tmp/t2
kcc tests/test_kapsuleui_mail_swipe.k -o /tmp/t3 --fast && /tmp/t3
kcc tests/test_kapsuleui_mail_source_interface.k -o /tmp/t4 --fast && /tmp/t4
kcc tests/test_kapsuleui_mail_app.k -o /tmp/t5 --fast && /tmp/t5
kcc tests/test_kapsuleui_mail_group_virtual.k -o /tmp/t6 --fast && /tmp/t6
kcc examples/kapsuleui_mail_demo.k -o /tmp/d1 --fast && /tmp/d1
kcc examples/kapsuleui_mail_app.k -o /tmp/d2 --fast && /tmp/d2
# Tier B after the gate:
kcc tests/test_kapsuleui_mail_send_socam.k -o /tmp/t7 --fast
PORT=<fake-smtp-port> /tmp/t7
```

## Risks

- **Shared file:** another lane wrote `mail.k` during the previous slice
  (`[DBG]` lines appeared on 2026-12-22, and the file was reset once). Do not
  split while it is active.
- **Ignored tests:** `tests/` is gitignored; every moved test file needs
  `git add -f`.
- **Runtime aliasing:** env structs alias, so the split must preserve the
  ownership rules documented in `mail.k`.
- **Transitive `crlf`:** it is defined in the Socam smtp module, not in
  `mail.k`; the split must keep the smtp.k import on the send side or the
  compose-message path stops compiling.
- **Disk:** 13 GiB free on 2026-12-23, below the 20 GB build floor. This
  packet is source-only, but the Phase 3/4 verification sweeps need the floor
  restored.

## Not in this packet

The move itself; Tor work; Ghostty; the ISO.

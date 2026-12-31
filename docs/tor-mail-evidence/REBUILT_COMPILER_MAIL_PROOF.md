# Staged rebuilt-compiler mail proof (fires when new driver lands)

Status: STAGED (ready). Linux SMTP verification remains the named blocker (no Docker/podman, no Linux VM, SSH publickey denied; Brian's route) — do not retry SSH.

## Trigger
When the rebuilt compiler/driver lands in `/usr/local/krypton/bootstrap/` (and/or kcc is updated) on macOS arm64, run this proof immediately. This file is the exact command/evidence contract (no improvisation).

## Preconditions
- macOS arm64, KRYPTON_ROOT=`/Users/t3m3d/Documents/GitHub/kryptonlang/krypton`
- Tor: `/opt/homebrew/opt/tor/bin/tor` available (or system tor)
- Python3 for fake servers
- libkrt rebuilt from `krypton/compiler/macos_arm64/rt/krt.c` (keyed struct, IS_PTR neg-int guard, SOCKS5 binary recv drain)

## Setup (Tor + fake SMTP over .onion)
```sh
mkdir -p /tmp/tor/data /tmp/tor/hs && chmod 700 /tmp/tor/hs
cd $KRYPTON_ROOT/stdlib/kapsuleui/socam/tests
python3 fake_smtp_server.py > /tmp/smtp_port.txt 2>&1 & echo SMTP_PID=$!
sleep 1; PORT=$(cat /tmp/smtp_port.txt); echo PORT=$PORT
cat > /tmp/tor/torrc <<TORRC
SocksPort 127.0.0.1:9050
DataDirectory /tmp/tor/data
Log notice stdout
ClientOnly 1
HiddenServiceDir /tmp/tor/hs
HiddenServicePort 25 127.0.0.1:$PORT
TORRC
/opt/homebrew/opt/tor/bin/tor -f /tmp/tor/torrc > /tmp/tor.log 2>&1 & echo TOR_PID=$!
# wait for: Bootstrapped 100%
grep "Bootstrapped 100%" /tmp/tor.log
ONION=$(cat /tmp/tor/hs/hostname); echo ONION=$ONION
```

## Proof A — mail controls (model) + Tor send (end-to-end) [native pipeline]
Use the staged sources in this folder (`mail_controls_min.k`, `tor_pos_test.k` / compose->send variant). Build with the rebuilt driver:

```sh
export KRYPTON_ROOT=/Users/t3m3d/Documents/GitHub/kryptonlang/krypton
# controls model (list/read/compose)
/usr/local/bin/kcc docs/tor-mail-evidence/mail_controls_min.k > /tmp/mail_controls_min.ir
python3 /usr/local/krypton/compiler/macos_arm64/macho_emit.py /tmp/mail_controls_min.ir /tmp/mail_controls_min.s
clang -arch arm64 /tmp/mail_controls_min.s -o /tmp/mail_controls_min_bin -L/usr/local/krypton/lib -lkrt
/tmp/mail_controls_min_bin

# compose -> SMTP send via Tor .onion (end-to-end)
/usr/local/bin/kcc docs/tor-mail-evidence/tor_pos_test.k > /tmp/tor_pos_test.ir
python3 /usr/local/krypton/compiler/macos_arm64/macho_emit.py /tmp/tor_pos_test.ir /tmp/tor_pos_test.s
clang -arch arm64 /tmp/tor_pos_test.s -o /tmp/tor_pos_test_bin -L/usr/local/krypton/lib -lkrt
/tmp/tor_pos_test_bin
```

Expected evidence (must match):
- controls: `mailbox_count=2`, selected id/subject/body, compose to/subject/body, `[PASS] mail controls model: mailbox list + message view + compose`.
- Tor send: `TOR_POSITIVE connect result=220 smtp.fake.example.com ESMTP ready`, `[PASS] Tor positive: SMTP greeting received through Tor (.onion)`, `QUIT=221 Bye`.

## Proof B — fail-closed negative (Tor down)
```sh
# stop tor
kill $(pgrep -f "/opt/homebrew/opt/tor/bin/tor" | head -1)
/usr/local/bin/kcc docs/tor-mail-evidence/tor_neg_test.k > /tmp/tor_neg_test.ir
python3 /usr/local/krypton/compiler/macos_arm64/macho_emit.py /tmp/tor_neg_test.ir /tmp/tor_neg_test.s
clang -arch arm64 /tmp/tor_neg_test.s -o /tmp/tor_neg_test_bin -L/usr/local/krypton/lib -lkrt
/tmp/tor_neg_test_bin
```
Expected: `TOR_NEGATIVE connect result=ERR: tor connect failed: -1`, `[PASS] Tor negative: fail-closed...`.

## Proof C — receive (IMAP) control
IMAP receive wired in source (`imap.k`, `mail.k` imapMessageSource) — VERIFIED as control wiring (source). IMAP-over-Tor is SPEC ONLY (no SOCKS path in imap.k). Direct local IMAP receive can be exercised against `socam/tests/fake_imap_server.py` once native link for full imap import is stable under rebuilt driver.

## Notes
- 10-arg CALL miscompile is the native window-presentation blocker (item-5, filed) — no workaround.
- kcc `__main__` body-drop on some import+funcdef patterns is a compiler gap; wrapper-function pattern works.
- Linux SMTP verification: named blocker (SSH publickey denied; Brian's route). Do not retry SSH.

# Recovery — fires immediately when FUNC-body dedup lands in macho_emit.py

Blocker (current): frame_slots emitter lacks FUNC-body dedup for multi-import graphs → duplicate `_kr_*` symbols at link. Verified SMTP-over-Tor rebuild-from-source is BROKEN (see `emitter_dedup_regression_verdict.txt`). Prebuilt artifacts still pass. Dedup not present as of `b1afd6583`.

## When dedup lands (macho_emit.py +/or /usr/local/krypton/bootstrap/ driver)
Run in order (no improvisation):

1) **Restore build-from-source (SMTP-over-Tor)** — rebuild + run positive & fail-closed negative
```sh
export KRYPTON_ROOT=/Users/t3m3d/Documents/GitHub/kryptonlang/krypton
# (start tor+fake smtp .onion as in REBUILT_COMPILER_MAIL_PROOF.md)
for t in tor_neg_test tor_pos_test; do
  /usr/local/bin/kcc docs/tor-mail-evidence/${t}.k > /tmp/${t}.ir
  python3 /usr/local/krypton/compiler/macos_arm64/macho_emit.py /tmp/${t}.ir /tmp/${t}.s
  clang -arch arm64 /tmp/${t}.s -o /tmp/${t}_bin -L/usr/local/krypton/lib -lkrt
done
/tmp/tor_neg_test_bin   # expect: ERR tor connect failed / [PASS] fail-closed
/tmp/tor_pos_test_bin   # expect: 220 ESMTP ready / [PASS] / QUIT 221 Bye
```

2) **IMAP-over-Tor first runtime evidence** (positive receive + fail-closed negative)
```sh
# (start fake_imap_server.py behind .onion HS :143, as in imap_tor_gap_evidence.txt)
/usr/local/bin/kcc docs/tor-mail-evidence/imap_tor_test.k > /tmp/imap_tor_test.ir
python3 /usr/local/krypton/compiler/macos_arm64/macho_emit.py /tmp/imap_tor_test.ir /tmp/imap_tor_test.s
clang -arch arm64 /tmp/imap_tor_test.s -o /tmp/imap_tor_test_bin -L/usr/local/krypton/lib -lkrt
/tmp/imap_tor_test_bin      # expect: connect/login/select/fetch OK, [PASS]
/usr/local/bin/kcc docs/tor-mail-evidence/imap_tor_negative.k > /tmp/imap_tor_neg.ir
python3 /usr/local/krypton/compiler/macos_arm64/macho_emit.py /tmp/imap_tor_neg.ir /tmp/imap_tor_neg.s
clang -arch arm64 /tmp/imap_tor_neg.s -o /tmp/imap_tor_neg_bin -L/usr/local/krypton/lib -lkrt
# (stop tor) then:
/tmp/imap_tor_neg_bin       # expect: fail-closed, no clearnet
```

3) **Run staged rebuilt-compiler mail proof** per `REBUILT_COMPILER_MAIL_PROOF.md`.

If dedup has not landed by ~22:50 EST: blocker = emitter lacks FUNC-body dedup (verdict file is evidence). No improvisation around the emitter. Linux SMTP stays Brian's route.

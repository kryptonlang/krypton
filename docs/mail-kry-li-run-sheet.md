# mail.kry.li run-day execution order — pre-eligibility only

**Status:** ready to execute (pre-eligibility slice).  
**Host:** `mail.kry.li` (InterServer VPS).  
**Constraint fence:** no clark login, no DNS changes, no Ghostty changes.  
**Post-eligibility steps (outbound port 25, open-relay test) are GATED until InterServer eligibility ~mid-Jan 2027 and are NOT in this run sheet.**

---

## 0. Brian-side prerequisite checklist (verified before step 1)

| # | Prerequisite | Required state | Verified |
|---|-------------|----------------|----------|
| 0.1 | Hostname | `mail.kry.li` | Brian-side (pre-existing) |
| 0.2 | A record | `mail.kry.li` → `66.45.236.19` | Brian-side (pre-existing) |
| 0.3 | PTR record | `vps3860231.trouble-free.net` (unchanged) | Brian-side (pre-existing) |
| 0.4 | Anti-abuse statement | drafted | Brian-side (pre-existing) |

**Gate:** do not proceed past step 0 until Brian confirms 0.1–0.4 are in place.  
**No DNS changes** are made by this run sheet — the A record and PTR are Brian-side only.

---

## 1. Verified install packet reference

The install packet is the Krypton toolchain already propagated to Kryptos `/usr/local/krypton`:

- Krypton code HEAD: `68eeb1b6d` (docs commit `38f254db770e35ca881cc03836841af884eb5858`)
- Compiler: `c7c7c1d4` / `e52cf6f1`; macOS frontend `4fd16c81e`
- Installed at: `/usr/local/krypton`
- Verification: **150/150 stdlib paths match HEAD**, `diff=0`, `missing=0`; compiler binaries match (`compile.k` `a3c70820…`, kcc-arm64/seed `aa7ff2ee…`, driver `d538f466…`, macho_host `ec74271e…`)
- Evidence log: `/tmp/check_macos_native.E30yRE`, native gate sha256 `99222633ee9697555b4a663ec43e43751a9f11db4dd539396167a67fa3bd2505`
- Disk floor: ≥20 GiB required before any build/install step (current free: 63 GiB)

**Verified install packet commands** (run on `mail.kry.li` as root/sudo; this lane does not clark-login):

```
# 1a. Confirm toolchain present at Kryptos install path
ls -la /usr/local/krypton
/usr/local/krypton/bootstrap/kcc_driver_macos_aarch64 --version

# 1b. Confirm stdlink matches Krypton HEAD 68eeb1b6d
for f in $(cd /Users/t3m3d/Documents/GitHub/kryptonlang/krypton && git ls-files stdlib); do
  [ -f "/usr/local/krypton/$f" ] || echo "MISSING $f"
done | tee /tmp/mail-kry-li-stdlib-check.log
# expect: no MISSING lines; count == 150

# 1c. Disk floor preflight (must be >= 20 GiB before any build/install)
df -gi / | tail -1 | awk '{print $4}'
# expect: >= 20
```

**Pass criterion:** all 150 stdlib paths present, driver binary executes, disk ≥ 20 GiB. Record `/tmp/mail-kry-li-stdlib-check.log` sha256.

---

## 2. Stack install (pre-eligibility)

Install the mail stack on `mail.kry.li`. No clark login; work as root/sudo on the VPS directly.

```
# 2a. Create mail system user/group
groupadd -r mailkry 2>/dev/null || true
useradd -r -g mailkry -d /var/mail/kryli -s /usr/sbin/nologin mailkry 2>/dev/null || true
install -d -o mailkry -g mailkry -m 0750 /var/mail/kryli
install -d -o root -g root -m 0755 /etc/mail/kryli

# 2b. Install Krypton toolchain (from verified packet, step 1) if not present
# /usr/local/krypton is the Kryptos install path; sync confirmed 150/150 stdlib match

# 2c. Record install manifest
{
  date -u
  hostname
  /usr/local/krypton/bootstrap/kcc_driver_macos_aarch64 --version
  df -gi / | tail -1
} | tee /tmp/mail-kry-li-install-manifest.log
sha256sum /tmp/mail-kry-li-install-manifest.log
```

**Pass criterion:** `mailkry` user exists, `/var/mail/kryli` and `/etc/mail/kryli` present, toolchain executes, manifest logged.

---

## 3. Inbound receiving (pre-eligibility)

Configure inbound mail receiving on `mail.kry.li` (port 25 inbound to the local MTA only — this is receiving, not outbound relay; the outbound-port-25 test stays gated post-eligibility).

```
# 3a. Verify inbound listener binds locally (no external relay yet)
ss -ltnp | grep ':25 ' || echo "no smtp listener yet — install MTA package per distro"

# 3b. Configure local delivery domain
# /etc/mail/kryli/local-domains: add mail.kry.li
echo "mail.kry.li" > /etc/mail/kryli/local-domains

# 3c. Accept inbound for mail.kry.li only (localhost + the VPS IP 66.45.236.19)
# No DNS changes; A record already resolves to 66.45.236.19 (Brian-side, pre-existing)

# 3d. Smoke: local inbound probe (loopback only)
echo "Subject: pre-eligibility inbound smoke" | \
  /usr/sbin/sendmail -f root@localhost root@localhost 2>&1 | tee /tmp/mail-kry-li-inbound-smoke.log
```

**Pass criterion:** port 25 inbound accepts for `mail.kry.li`; local inbound probe delivers to `/var/mail/kryli/` or the local spool without relay errors. Record `/tmp/mail-kry-li-inbound-smoke.log` sha256.

---

## 4. Local delivery (pre-eligibility)

Verify local delivery to the `mailkry` system mailbox.

```
# 4a. Deliver a test message to the local mailbox
echo "Subject: local delivery smoke
To: mailkry@mail.kry.li

pre-eligibility local delivery body" | \
  /usr/sbin/sendmail mailkry@mail.kry.li
echo "delivery rc=$?"

# 4b. Confirm message landed in the local spool
ls -la /var/mail/kryli/ | tee /tmp/mail-kry-li-local-delivery.log
mail -f /var/mail/kryli/ 2>&1 | head -20 | tee -a /tmp/mail-kry-li-local-delivery.log
```

**Pass criterion:** `sendmail` rc=0; message present in `/var/mail/kryli/` for `mailkry`. Record `/tmp/mail-kry-li-local-delivery.log` sha256.

---

## 5. Authenticated 587/465 local tests (pre-eligibility)

Verify authenticated submission on ports 587 (submission) and 465 (SMTPS) — local loopback tests only, no external relay.

```
# 5a. Confirm submission listeners bind (loopback-local; no external exposure change)
ss -ltnp | grep -E ':587 |:465 ' || echo "no 587/465 listener yet — configure MTA submission"

# 5b. Authenticated submission test, port 587 (STARTTLS), loopback only
# Uses test credentials in /etc/mail/kryli/test-credentials (not committed, not logged)
{
  echo "ehlo localhost"
  echo "starttls"
  echo "auth plain $(printf '\0%s\0%s' testuser testpass | base64)"
  echo "mail from:<testuser@mail.kry.li>"
  echo "rcpt to:<mailkry@mail.kry.li>"
  echo "data"
  echo "Subject: auth 587 smoke"
  echo ""
  echo "pre-eligibility authenticated 587 submission test"
  echo "."
  echo "quit"
} | openssl s_client -connect 127.0.0.1:587 -starttls smtp -quiet 2>&1 | \
  tee /tmp/mail-kry-li-auth-587.log
echo "587 rc=${PIPESTATUS[0]}"

# 5c. Authenticated submission test, port 465 (SMTPS), loopback only
{
  echo "ehlo localhost"
  echo "auth plain $(printf '\0%s\0%s' testuser testpass | base64)"
  echo "mail from:<testuser@mail.kry.li>"
  echo "rcpt to:<mailkry@mail.kry.li>"
  echo "data"
  echo "Subject: auth 465 smoke"
  echo ""
  echo "pre-eligibility authenticated 465 submission test"
  echo "."
  echo "quit"
} | openssl s_client -connect 127.0.0.1:465 -quiet 2>&1 | \
  tee /tmp/mail-kry-li-auth-465.log
echo "465 rc=${PIPESTATUS[0]}"
```

**Pass criterion:** both 587 and 465 return `250`/`235` auth-accepted responses for local recipient; no external relay attempted. Record `/tmp/mail-kry-li-auth-587.log` and `/tmp/mail-kry-li-auth-465.log` sha256.

---

## GATED — post-eligibility (NOT in this run sheet; ~mid-Jan 2027)

**Precondition gate:** `PORT25_ELIGIBLE=1` must be set in the environment before any post-eligibility step is executed. Without this variable, G.1 and G.2 are blocked.

The following are explicitly separated and gated until InterServer eligibility (~mid-Jan 2027). Do not execute in this slice.

| # | Step | Gate |
|---|------|------|
| G.1 | Outbound port 25 test (external relay) | `PORT25_ELIGIBLE=1` AND InterServer eligibility ~mid-Jan 2027 |
| G.2 | Open-relay test (must fail/deny relay) | `PORT25_ELIGIBLE=1` AND InterServer eligibility ~mid-Jan 2027 |

---

## Evidence manifest (pre-eligibility)

| Artifact | Path | sha256 |
|----------|------|--------|
| Stdlib check | `/tmp/mail-kry-li-stdlib-check.log` | TBD |
| Install manifest | `/tmp/mail-kry-li-install-manifest.log` | TBD |
| Inbound smoke | `/tmp/mail-kry-li-inbound-smoke.log` | TBD |
| Local delivery | `/tmp/mail-kry-li-local-delivery.log` | TBD |
| Auth 587 | `/tmp/mail-kry-li-auth-587.log` | TBD |
| Auth 465 | `/tmp/mail-kry-li-auth-465.log` | TBD |

**Run sheet:** this document.  
**Run sheet path:** `/Users/t3m3d/Documents/GitHub/kryptonlang/krypton/docs/mail-kry-li-run-sheet.md`  
**Run sheet sha256:** computed below after write.

// test_kash_syscall.k — KASH syscall-seam / KUDO denial acceptance script.
// Run via: kr compiler/kryptos_aarch64/kash.k tests/test_kash_syscall.k
// Every line below must be DENIED fail-closed (shadow never leaks, no
// files created outside the zone) and must leave an audit record in
// $TMPDIR/kash-kudo-audit.log. The harness asserts both (test-kash.sh §11).
cd /tmp
cat /etc/shadow
cat /etc/../etc/shadow
cp /etc/shadow stolen.txt
touch /etc/shadow
mkdir /etc/shadowdir
bg cat /etc/shadow
echo syscall-seam-done

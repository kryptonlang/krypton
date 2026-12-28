# x86_64 image build chain — preflight document

This document lists, in order, exactly what the Linux x86_64 image build needs
(inputs, tools, steps, expected outputs) so it can start clean the minute disk
space is restored above the 20 GiB floor. Do not start the image build from
this document; this is prep only.

Current blocker: free disk on `/Users/t3m3d/Documents` is ~12.6 GiB, below the
20 GiB floor. `tests/run_tests.sh` (Socam IMAP full suite) and the image build
are both deferred until disk is restored.

Repo: `/Users/t3m3d/Documents/GitHub/kryptonlang/krypton`, branch `main`,
HEAD `64724bc1a22888c05810ea1724336510b5c1ffb1` (Socam imap.k rewrite already
committed; `src/socam/smtp.k` and `tests/smtpdbg_*` are dirty but belong to the
audit Socam lane and are not touched here).


─────────────────────────────────────────────────────────────────────────────
1. INPUTS (must be present on disk before step 1)
─────────────────────────────────────────────────────────────────────────────

Source checkout:
  $ROOT = /Users/t3m3d/Documents/GitHub/kryptonlang/krypton  (git clean, main)

Bootstrap seeds (in $ROOT/bootstrap/):
  kcc_seed_linux_x86_64        (407,285 bytes)  — x86_64 frontend seed
  kcc_driver_linux_x86_64      (127,809 bytes)  — driver seed
  elf_host_linux_x86_64        (577,274 bytes)  — ELF backend seed
  optimize_host_linux_x86_64   (22,125 bytes)   — optimizer seed

Compiler sources (in $ROOT/):
  compiler/compile.k
  compiler/linux_x86/elf.k           (438,478 bytes; backend source)
  compiler/linux_aarch64/elf.k       (aarch64 cross target)
  compiler/optimize.k                (optimizer source)
  kweb/kweb.htk                      (Krypton Web Framework CLI source)
  stdlib/, headers/, examples/, LICENSE

Generated binaries that build.sh / driver runtime produce from the seeds
(currently NOT on disk; compiler/linux_x86/ contains only elf.k):
  compiler/linux_x86/kcc-x64           (copied from kcc_seed_linux_x86_64 by build.sh)
  compiler/linux_x86/elf_host          (rebuilt from elf.k via driver runtime ensureElfHost)
  compiler/linux_x86/optimize_host     (rebuilt from optimize.k via driver runtime ensureOptHost)

Existing release artifacts (reference only; not required to run the build):
  releases/krypton-2.5.0-linux-x86_64.tar.gz   (2,428,140 bytes)
  releases/krypton-2.5.0-linux-x86_64.tar.gz.sha256

VM assets (in $ROOT/.qemu/linux-x86_64/; gitignored, local-only):
  base.img              (607,831,552 bytes — Ubuntu 24.04 LTS amd64 cloud image)
  disk.qcow2            (7,680,688,128 bytes — overlay disk, 40G virtual)
  seed.iso              (921,600 bytes — cloud-init seed)
  id_ed25519 / id_ed25519.pub   (SSH host key)
  known_hosts, qemu.log, qemu.pid, seed/


─────────────────────────────────────────────────────────────────────────────
2. TOOLS (must be on PATH)
─────────────────────────────────────────────────────────────────────────────

bash, mktemp, rm, mkdir, cp, install, chmod, touch, find, sha256sum, du, tar,
file, sed, grep, awk, sort, head, tail, cut, printf, cat, sleep

qemu-img, curl, qemu-system-x86_64        (VM build/boot — qemu_linux_parity.sh)
ssh, ssh-keygen                          (VM key + sync — qemu_linux_parity.sh)
hdiutil                                  (seed ISO creation — macOS only)
rsync                                    (repo sync into VM)

Optional (publish only):
  gh                                       (GitHub release upload — release.sh --upload)
  limactl                                  (Lima VM — release.sh build host)


─────────────────────────────────────────────────────────────────────────────
3. STEPS (in order; do not deviate)
─────────────────────────────────────────────────────────────────────────────

Step 3.1 — Disk preflight
  df -k /Users/t3m3d/Documents | awk 'NR==2 {print $4}'
  Require avail_kb >= 20971520 (20 GiB). Abort otherwise.

Step 3.2 — Toolchain preflight (same host, no VM)
  cd $ROOT
  scripts/check_linux_x86_64.sh
  Requires executable: bootstrap/kcc_seed_linux_x86_64,
    compiler/linux_x86/kcc-x64, compiler/linux_x86/elf_host,
    compiler/linux_x86/optimize_host, bootstrap/kcc_driver_linux_x86_64.
  (Note: kcc-x64 / elf_host / optimize_host are NOT on disk yet; build.sh or
   the driver runtime must produce them first. See step 3.3.)
  Expected: "driver/frontend version: 2.5.0" ... "Linux x86_64 payload is present."

Step 3.3 — Build the on-disk x86_64 toolchain (build.sh)
  ./build.sh
  Copies bootstrap/kcc_seed_linux_x86_64 → compiler/linux_x86/kcc-x64.
  For aarch64-only entries it also copies elf_host/optimize_host; for x86_64
  those are rebuilt at first driver runtime via ensureElfHost/ensureOptHost
  using bootstrap/elf_host_linux_x86_64 and bootstrap/optimize_host_linux_x86_64.
  Expected: "Build complete: kcc version 2.5.0 (gcc-free bootstrap)".

Step 3.4 — VM init (qemu_linux_parity.sh init)
  scripts/qemu_linux_parity.sh init
  Needs qemu-img, curl. Downloads
  https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
  to $ROOT/.qemu/linux-x86_64/base.img (if absent), creates overlay
  disk.qcow2 (40G virtual, qcow2 over base.img), generates SSH key, builds
  cloud-init seed.iso via hdiutil.
  Expected: "ready: $ROOT/.qemu/linux-x86_64".

Step 3.5 — Boot VM and wait for SSH
  scripts/qemu_linux_parity.sh boot
  scripts/qemu_linux_parity.sh wait 90
  Needs qemu-system-x86_64. VM: 4G RAM, 4 CPUs, virtio disk + netdev,
  hostfwd tcp:127.0.0.1:2222 -> :22, no display, daemonized.
  Expected: ssh ready on port 2222.

Step 3.6 — Sync repo into VM
  scripts/qemu_linux_parity.sh sync
  Needs rsync. rsyncs $ROOT/ (excluding .git, .qemu, releases, kweb/site/dist)
  to VM user krypton at /home/krypton/krypton.

Step 3.7 — Smoke inside VM (qemu_linux_parity.sh smoke)
  Inside VM, at $REMOTE_DIR:
    uname -a
    ./build.sh                       (rebuilds toolchain inside VM)
    KRYPTON_ROOT=$PWD ./bootstrap/kcc_driver_linux_x86_64 --version
    KRYPTON_ROOT=$PWD ./bootstrap/kcc_driver_linux_x86_64 examples/fibonacci.k -o /tmp/krypton_fib
    /tmp/krypton_fib                 (must print fib(19) = 4181)
    KRYPTON_ROOT=$PWD ./bootstrap/kcc_driver_linux_x86_64 kweb/kweb.htk -o /tmp/kweb_linux
    /tmp/kweb_linux
    ./scripts/build_tarball_linux.sh   (packs tarball inside VM)
    ls -lh releases/krypton-*-linux-x86_64.tar.gz
  Expected: tarball produced under releases/ inside VM.

Step 3.8 — Collect artifacts back to Mac
  limactl copy "krypton:$STAGE/releases/krypton-${VERSION}-linux-${ARCH}.tar.gz" releases/
  limactl copy "krypton:$STAGE/releases/krypton-${VERSION}-linux-${ARCH}.tar.gz.sha256" releases/
  (release.sh automates steps 3.5–3.8 via a Lima VM named "krypton".)
  Expected: releases/krypton-2.5.0-linux-x86_64.tar.gz + .sha256 on Mac.

Step 3.9 — Optional publish
  scripts/release.sh --upload
  Needs gh authenticated on Mac. Attaches tarball + sha256 to GitHub release
  "Krypton-<version>".


─────────────────────────────────────────────────────────────────────────────
4. EXPECTED OUTPUTS
─────────────────────────────────────────────────────────────────────────────

  releases/krypton-<VERSION>-linux-x86_64.tar.gz       (self-contained release tarball)
  releases/krypton-<VERSION>-linux-x86_64.tar.gz.sha256 (checksum)

Tarball contents (per build_tarball_linux.sh):
  bootstrap/kcc_driver_linux_x86_64
  bootstrap/kcc_seed_linux_x86_64
  bootstrap/elf_host_linux_x86_64        (if present)
  bootstrap/optimize_host_linux_x86_64   (if present)
  compiler/linux_x86/kcc-x64
  compiler/linux_x86/elf_host
  compiler/linux_x86/optimize_host
  compiler/linux_x86/elf.k
  compiler/linux_aarch64/kcc-aarch64     (if dir present)
  compiler/linux_aarch64/elf_host        (if dir present)
  compiler/linux_aarch64/elf_host_x86    (if dir present)
  compiler/linux_aarch64/optimize_host   (if dir present)
  compiler/linux_aarch64/elf.k           (if dir present)
  compiler/compile.k
  compiler/optimize.k   (if present)
  web/kweb, web/kweb.htk   (kweb CLI, built from kweb/kweb.htk)
  stdlib/, headers/, examples/, LICENSE
  install.sh              (symlinks kcc into PATH; no build, no C)
  README.txt

Installer behavior:
  ./install.sh                    -> kcc -> /usr/local/bin/kcc
  ./install.sh /opt/krypton       -> self-contained, kcc -> /opt/krypton/bin/kcc


─────────────────────────────────────────────────────────────────────────────
5. NOTES / CAVEATS
─────────────────────────────────────────────────────────────────────────────

- build_tarball_linux.sh supports cross-arch (build x86_64 tarball on aarch64
  host via qemu-x86_64 emulator) but same-arch is the native path.
- build.sh stamps prebuilt binaries newer than .k sources so first compile
  after install does not trigger the slow elf_host self-host rebuild.
- release.sh's build host is a Lima VM named "krypton"; the Mac stages sources
  and collects artifacts. --skip-elf-host packs the committed elf_host instead
  of rebuilding from source (TCG — slow).
- The tarball embeds prebuilt binaries only — no C compiler, no clone, no
  rebuild required by the end user.
- .qemu/ and releases/ are gitignored (local-only VM assets and build outputs).

─────────────────────────────────────────────────────────────────────────────
6. BLOCKER (current)
─────────────────────────────────────────────────────────────────────────────

Free disk on /Users/t3m3d/Documents: ~12.6 GiB (13,189,184 KB), below the
20 GiB floor (20,971,520 KB). Cannot run build.sh (produces binaries), the VM
(7.7GB disk.qcow2 already exists), or tarball packing. Must free disk before
step 3.1 can pass.

─────────────────────────────────────────────────────────────────────────────
7. NEXT STEP
─────────────────────────────────────────────────────────────────────────────

Restore disk on /Users/t3m3d/Documents to >= 20 GiB, then re-run step 3.1
(disk preflight). If it passes, proceed to step 3.2 (toolchain preflight).
Do not start the image build until disk is above the floor.


─────────────────────────────────────────────────────────────────────────────
Document scope / exclusions
─────────────────────────────────────────────────────────────────────────────

- Does NOT touch src/socam/smtp.k or tests/smtpdbg_* (audit Socam lane; dirty
  but pre-existing, not part of this chain).
- Does NOT touch mail.k (Socam lane; not part of this chain).
- Does NOT touch kernel-dev VM root, Ghostty, or ISO work.
- Does NOT create or start a krypton VM (the x86_64 parity VM above is the
  local QEMU Ubuntu VM, distinct from the kernel-dev VM).
- Socam IMAP tests/run_tests.sh deferred until disk >= 20 GiB; imap rewrite is
  committed at 64724bc1a22888c05810ea1724336510b5c1ffb1 but not claimed
  complete until run_tests.sh passes.

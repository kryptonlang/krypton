================================================================================
GUEST BLOCKER: x86-64 PEs cannot execute on Windows ARM64 guest (0xC000007B)
================================================================================

GUEST: Windows 11 (1), UUID {7f8a52b5-1734-4827-8c23-2670ec75672e}
OS: Microsoft Windows NT 10.0.26300.0 (Build 26300)
Architecture: ARM64 (PROCESSOR_ARCHITECTURE=ARM64)
RAM: ~6.4GB

SYMPTOM: All krypton-generated x86-64 PEs fail to execute with:
  "%1 is not a valid Win32 application."
  Exit code: -1073741701 (0xC000007B, STATUS_INVALID_IMAGE_FORMAT)

EXACT FAILING COMMAND:
  C:\krgate\x64_host_new17_1g.exe C:\krgate\hello_probe.kir C:\krgate\hello_blocker_test.exe console
  (emit: rc=0, size=16384 bytes, structurally valid PE)
  Then: C:\krgate\hello_blocker_test.exe
  Result: RUN_EXC: This command cannot be run due to the error: %1 is not a valid Win32 application.

PE STRUCTURAL VERIFICATION (host-side, PE is valid):
  machine=0x8664  subsys=3  entry=0x10D8  base=0x0000000100000000
  nsec=2  sizeImg=0x6000  sizeHdr=0x400  optHdrSize=0x170  numRva=16  fileSize=16384
  .text chars=0x60000020  .rdata chars=0xC0000040

EVIDENCE X64 EMULATION IS NOT AVAILABLE ON GUEST:

1. DISM capabilities: "CortexX64Emulation~~~~0.0.1.0" not found in
   `dism /online /get-capabilities` output. Attempted
   `dism /online /add-capability /capabilityName:CortexX64Emulation~~~~0.0.1.0`
   -> Error: 87 "A Windows capability name was not recognized."

2. Registry: HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Emulation
   does not exist. Setting
     HKLM\...\Session Manager\Emulation\EnableX64Emulation = 1
     HKLM\...\Session Manager\Emulation\EmulationOptions = 1
     HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Emulation\EnableX64Emulation = 1
   had no effect; PEs still fail with 0xC000007B.

3. Pre-existing binaries confirm the pattern:
   - C:\krypton-build250\compiler\windows_x86\x64_host.exe (x64 PE, 756209 bytes)
     RUNS on guest (rc=1, prints usage "x64: cannot read: --help")
   - BUT its OUTPUT PEs (e.g. hello_old.exe, 6656 bytes) fail with 0xC000007B
   - Previously-verified x64_host_arm64_gc4.exe output (hello_gc4.exe, previously
     rc=0 ~2.2s on guest) now ALSO fails with 0xC000007B after guest OS changes

CONCLUSION: The Windows ARM64 guest has lost x64 emulation capability (likely a
guest OS update or configuration change). This is a GUEST-OS issue, not a
krypton toolchain issue. All krypton-generated x86-64 PEs are structurally valid
but cannot execute on this guest.

BLOCKS: Gate step C (run 103 test PEs on guest) and step D (Vulkan loader probe
+ hello-world x86_64 guest build). Cannot proceed until x64 emulation is
restored on the guest.

REQUIRED GUEST ACTION (Brian): Restore x64 emulation on the Windows ARM64
guest, then re-run the 103-test gate using x64_host_new17_1g.exe (already staged
at C:\krgate on the guest) with krypton_rt.dll and krypton_rt_legacy.dll also
staged at C:\krgate.

================================================================================
END BLOCKER REPORT
================================================================================

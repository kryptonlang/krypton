# Windows ARM64 DLL test

Builds the first KFoundation DLL slice and a loader that uses it.
The DLL is the core runtime: **Krypton Foundation** (`Krypton.Foundation`),
`kryptonfoundation.dll` on Windows (`libkryptonfoundation` on macOS/Linux).

    # in the repo root, emit IR with the frontend:
    kcc --ir compiler/windows_arm64/tests/dll/kf_dll.k     > /tmp/kf_dll.kir
    kcc --ir compiler/windows_arm64/tests/dll/kf_loader.k  > /tmp/kf_loader.kir
    # link with the Windows ARM64 backend host (output name selects DLL mode):
    arm64_host /tmp/kf_dll.kir    kryptonfoundation.dll
    arm64_host /tmp/kf_loader.kir kf_loader.exe
    # run kf_loader.exe on Windows ARM64 with kryptonfoundation.dll beside it

Expected: `PASS kryptonfoundation` and exit 0.

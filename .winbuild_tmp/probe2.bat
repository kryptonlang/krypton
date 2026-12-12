@echo off
cd /d C:\krypton-build250
set "KRYPTON_ROOT=C:\krypton-build250"
echo --- kcc-bin compile.k ---
kcc-bin.exe --ir compiler\compile.k > ck.kir 2>ck.err
echo rc=%ERRORLEVEL%
dir ck.kir
type ck.err
echo --- kcc-bin kcc.ks ---
kcc-bin.exe --ir kcc.ks > dk.kir 2>dk.err
echo rc=%ERRORLEVEL%
dir dk.kir
type dk.err

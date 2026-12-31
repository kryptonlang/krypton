# Two-Tree docs/spec Comparison (2026-12-31)

Scope: mechanical file-by-file inventory comparing the two named trees:
- Tree A (named): `/Users/t3m3d/Documents/GitHub/kryptonlang/docs/spec/`
- Tree B (named): `/Users/t3m3d/Documents/GitHub/kryptonlang/krypton/docs/spec/`

Method: `ls` existence check + per-file size + SHA-256. No file contents changed. No canonical-tree decision made (Brian's open call).
Performer: t3m3d. No AI attribution.

## Tree existence (evidence)

Command:
```
ls -la /Users/t3m3d/Documents/GitHub/kryptonlang/docs/spec/
```
Output:
```
ls: kryptonlang/docs/spec/: No such file or directory
exit:1
```

Command:
```
ls -la /Users/t3m3d/Documents/GitHub/kryptonlang/krypton/docs/spec/
```
Output:
```
total 184
drwxr-xr-x@  6 t3m3d  staff    192 Dec 13 02:22 .
drwxr-xr-x@ 65 t3m3d  staff   2080 Dec 31 00:36 ..
-rw-r--r--@  1 t3m3d  staff  41009 Dec 30 01:15 functions.md
-rw-r--r--@  1 t3m3d  staff  18297 Dec 12 00:03 grammar.md
-rw-r--r--@  1 t3m3d  staff  13529 Nov  4 11:03 gui.md
-rw-r--r--@  1 t3m3d  staff  11732 Sep 15 10:56 types.md
exit:0
```

Additional search (no other `spec` dir under `kryptonlang`):
```
find kryptonlang -maxdepth 4 -type d -name spec
=> kryptonlang/krypton/docs/spec
```

## File-by-file inventory

### Tree B (exists): `kryptonlang/krypton/docs/spec/`

| File | Size (bytes) | SHA-256 |
|---|---:|---|
| `functions.md` | 41009 | `70067da6c228d3a0c1944769214728efc5b81bdd571f7f896d9866947d61c248` |
| `grammar.md` | 18297 | `6b0f5b323b672b8ef5958458ae11772c1f8ef0cd92e7d8a459f4baa957f11ef4` |
| `gui.md` | 13529 | `32c0589461895b33f7febcb4a23848275c14493dbd3c0fa464ae400508ab867c` |
| `types.md` | 11732 | `d733a9304fb3d24fa2172d9a7001990e81f9c742dc60d9e8544fa6695e0e3dc8` |

### Tree A (named): `kryptonlang/docs/spec/`

Does not exist on disk (exit 1). No files.

## Mechanical comparison result

| Category | Files |
|---|---|
| Same name in both trees | (none) — Tree A has no files |
| Only in Tree A (`kryptonlang/docs/spec/`) | (none) — Tree A does not exist |
| Only in Tree B (`kryptonlang/krypton/docs/spec/`) | `functions.md`, `grammar.md`, `gui.md`, `types.md` |
| Same name, different content | (none comparable) — Tree A absent |
| Same name, identical content | (none comparable) — Tree A absent |

## Notes (factual)

- The named Tree A path does not exist on disk as of 2026-12-31. Tree B is the only `docs/spec` tree found under `kryptonlang/`.
- Canonical-tree question remains Brian's open call; this document inventories only and changes neither tree.
- Related two-tree note (already recorded in catch-up verification): `grammar/krypton.ebnf` (21,251 B) and `docs/spec/grammar.md` (18,297 B) are different representations; not reconciled here.

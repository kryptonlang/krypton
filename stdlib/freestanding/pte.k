// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// stdlib/freestanding/pte.k — aarch64 page-table entry builders/extractors
// (Gate 2 Slice D; freestanding subset: pure integer functions, no
// allocation, no runtime calls, no imports).
//
// AArch64 VMSAv8-64 stage 1, 4 KiB granule, 48-bit VA/PA. A 64-bit descriptor
// is carried as four unsigned 16-bit words so every value stays inside the
// native Krypton integer range (<= 0x7EFFFFFF):
//   w0 = bits[15:0], w1 = bits[31:16], w2 = bits[47:32], w3 = bits[63:48]
//
// Field layout (ARM ARM D5, stage 1 descriptor):
//   bits[1:0]   type: 0=fault, 1=block, 3=table (L0-L2) / page (L3)
//   bits[4:2]   AttrIndx (MAIR index)
//   bit[5]      NS
//   bits[7:6]   AP[2:1]  (bit7 = read-only, bit6 = EL0 access)
//   bits[9:8]   SH (0 none, 2 outer, 3 inner)
//   bit[10]     AF
//   bit[11]     nG
//   bits[47:12] output address (page L3; block L1/L2)
//   bits[54:51] UXN(54), PXN(53), Contig(52), DBM(51)
//   bits[63:59] table attributes: PXNTable(59), XNTable(60), APTable(62:61), NSTable(63)

// ── constants (all <= 0x7EFFFFFF) ──────────────────────────────────────────
let PTE_TYPE_FAULT = 0
let PTE_TYPE_BLOCK = 1
let PTE_TYPE_TABLE = 3
let PTE_AP_RO_BIT = 2          // AP[2] read-only inside the 2-bit AP field
let PTE_SH_NONE = 0
let PTE_SH_OUTER = 2
let PTE_SH_INNER = 3

// ── builders: field bits -> 16-bit words ───────────────────────────────────
// w0: kind (descriptor type), AttrIndx, NS, AP[2:1], SH, AF, nG, OA[15:12]
func pteWord0(kind, attrIdx, ns, ap, sh, af, ng, oa12to15) {
    let w = bitAnd(kind, 3)
    w = bitOr(w, shl(bitAnd(attrIdx, 7), 2))
    w = bitOr(w, shl(bitAnd(ns, 1), 5))
    w = bitOr(w, shl(bitAnd(ap, 3), 6))
    w = bitOr(w, shl(bitAnd(sh, 3), 8))
    w = bitOr(w, shl(bitAnd(af, 1), 10))
    w = bitOr(w, shl(bitAnd(ng, 1), 11))
    w = bitOr(w, shl(bitAnd(oa12to15, 15), 12))
    emit w
}

// w1: OA[31:16]
func pteWord1(oa16) {
    emit bitAnd(oa16, 65535)
}

// w2: OA[47:32]
func pteWord2(oa16) {
    emit bitAnd(oa16, 65535)
}

// w3 for page/block descriptors: UXN(54)->bit6, PXN(53)->bit5, Contig(52)->bit4, DBM(51)->bit3
func pteWord3(uxn, pxn, contig, dbm) {
    let w = shl(bitAnd(uxn, 1), 6)
    w = bitOr(w, shl(bitAnd(pxn, 1), 5))
    w = bitOr(w, shl(bitAnd(contig, 1), 4))
    w = bitOr(w, shl(bitAnd(dbm, 1), 3))
    emit w
}

// w3 for table descriptors (L0-L2): NSTable(63)->bit15, APTable(62:61)->bits14:13,
// XNTable(60)->bit12, PXNTable(59)->bit11
func pteTableWord3(pxnTable, xnTable, apTable, nsTable) {
    let w = shl(bitAnd(pxnTable, 1), 11)
    w = bitOr(w, shl(bitAnd(xnTable, 1), 12))
    w = bitOr(w, shl(bitAnd(apTable, 3), 13))
    w = bitOr(w, shl(bitAnd(nsTable, 1), 15))
    emit w
}

// Convenience: table descriptor for table at 4 KiB-aligned physical address
// given as three 16-bit words oaLo(15:12 in low nibble? no: oa = bits[47:12]):
// oa12to15 = (pa >> 12) & 15, oaW1 = (pa >> 16) & 65535, oaW2 = (pa >> 32) & 65535.
func pteTableWord0(oa12to15) {
    emit pteWord0(PTE_TYPE_TABLE, 0, 0, 0, 0, 0, 0, oa12to15)
}

// Convenience: level-3 page descriptor word0 (type=3, AF=1, SH inner, AP=0, AttrIdx=0).
func ptePageWord0(oa12to15) {
    emit pteWord0(PTE_TYPE_TABLE, 0, 0, 0, PTE_SH_INNER, 1, 0, oa12to15)
}

// Convenience: level-2 block page descriptor word0 (type=1, AF=1, SH inner).
func pteBlockWord0(oa12to15) {
    emit pteWord0(PTE_TYPE_BLOCK, 0, 0, 0, PTE_SH_INNER, 1, 0, oa12to15)
}

// ── extractors: 16-bit words -> fields ─────────────────────────────────────
func pteTypeOf(w0) { emit bitAnd(w0, 3) }
func pteIsFault(w0) { emit bitAnd(w0, 3) == 0 }
func pteIsBlock(w0) { emit bitAnd(w0, 3) == PTE_TYPE_BLOCK }
func pteIsTableOrPage(w0) { emit bitAnd(w0, 3) == PTE_TYPE_TABLE }
func pteIsValid(w0) {
    let t = bitAnd(w0, 3)
    emit t == PTE_TYPE_BLOCK || t == PTE_TYPE_TABLE
}
func pteAttrIdx(w0) { emit bitAnd(shr(w0, 2), 7) }
func pteNs(w0) { emit bitAnd(shr(w0, 5), 1) }
func pteAp(w0) { emit bitAnd(shr(w0, 6), 3) }
func pteSh(w0) { emit bitAnd(shr(w0, 8), 3) }
func pteAf(w0) { emit bitAnd(shr(w0, 10), 1) }
func pteNg(w0) { emit bitAnd(shr(w0, 11), 1) }
func pteOa12to15(w0) { emit bitAnd(shr(w0, 12), 15) }
func pteUxn(w3) { emit bitAnd(shr(w3, 6), 1) }
func ptePxn(w3) { emit bitAnd(shr(w3, 5), 1) }
func pteContig(w3) { emit bitAnd(shr(w3, 4), 1) }
func pteDbm(w3) { emit bitAnd(shr(w3, 3), 1) }
func pteTablePxn(w3) { emit bitAnd(shr(w3, 11), 1) }
func pteTableXn(w3) { emit bitAnd(shr(w3, 12), 1) }
func pteTableAp(w3) { emit bitAnd(shr(w3, 13), 3) }
func pteTableNs(w3) { emit bitAnd(shr(w3, 15), 1) }

#!/usr/bin/env python3
"""pte_aarch64.py — Gate 2 Slice D: aarch64 page-table entry builders/extractors + walker.

Host reference mirror of stdlib/freestanding/pte.k (AArch64 VMSAv8-64 stage 1,
4 KiB granule, 48-bit VA/PA, 4 levels).  The Krypton library carries a 64-bit
descriptor as four 16-bit words (w0..w3) so every intermediate stays in the
native 31-bit Krypton int range; this module exposes the same word-level
functions plus full 64-bit builders/extractors for the host-side walk test.
"""

TYPE_MASK = 3
TYPE_FAULT = 0
TYPE_BLOCK = 1
TYPE_TABLE = 3

ATTR_IDX_SHIFT = 2
NS_SHIFT = 5
AP_SHIFT = 6
SH_SHIFT = 8
AF_SHIFT = 10
NG_SHIFT = 11
OA_MASK = 0x0000FFFFFFFFF000
UXN_SHIFT = 54
PXN_SHIFT = 53
CONTIG_SHIFT = 52
DBM_SHIFT = 51

NSTABLE_SHIFT = 63
APTABLE_SHIFT = 61
XNTABLE_SHIFT = 60
PXNTABLE_SHIFT = 59

SH_NONE, SH_OUTER, SH_INNER = 0, 2, 3
AP_RO = 2  # AP[2] read-only (inside the 2-bit AP field)

LEVEL_SHIFT = {0: 39, 1: 30, 2: 21, 3: 12}
BLOCK_MASK = {1: 0x0000FFFFC0000000, 2: 0x0000FFFFFFE00000}


class WalkError(Exception):
    pass


# ── Krypton 16-bit-word mirror (same formulas as stdlib/freestanding/pte.k) ──
def pte_word0(kind, attr_idx, ns, ap, sh, af, ng, oa12to15):
    w = kind & 3
    w |= (attr_idx & 7) << 2
    w |= (ns & 1) << 5
    w |= (ap & 3) << 6
    w |= (sh & 3) << 8
    w |= (af & 1) << 10
    w |= (ng & 1) << 11
    w |= (oa12to15 & 15) << 12
    return w & 0xFFFF


def pte_word1(oa16):
    return oa16 & 0xFFFF


def pte_word2(oa16):
    return oa16 & 0xFFFF


def pte_word3(uxn, pxn, contig=0, dbm=0):
    w = (uxn & 1) << 6
    w |= (pxn & 1) << 5
    w |= (contig & 1) << 4
    w |= (dbm & 1) << 3
    return w & 0xFFFF


def pte_table_word3(pxn_table, xn_table, ap_table, ns_table):
    w = (pxn_table & 1) << 11
    w |= (xn_table & 1) << 12
    w |= (ap_table & 3) << 13
    w |= (ns_table & 1) << 15
    return w & 0xFFFF


# ── 64-bit builders ─────────────────────────────────────────────────────────
def _pte64(kind, attr_idx, ns, ap, sh, af, ng, oa, w3):
    w0 = pte_word0(kind, attr_idx, ns, ap, sh, af, ng, (oa >> 12) & 0xF)
    w1 = pte_word1((oa >> 16) & 0xFFFF)
    w2 = pte_word2((oa >> 32) & 0xFFFF)
    return w0 | (w1 << 16) | (w2 << 32) | ((w3 & 0xFFFF) << 48)


def pte_table(oa, pxn_table=0, xn_table=0, ap_table=0, ns_table=0):
    if oa & 0xFFF:
        raise ValueError("table OA 0x%x is not 4 KiB aligned" % oa)
    if oa >> 48:
        raise ValueError("table OA 0x%x exceeds 48-bit PA" % oa)
    w3 = pte_table_word3(pxn_table, xn_table, ap_table, ns_table)
    return _pte64(TYPE_TABLE, 0, 0, 0, 0, 0, 0, oa, w3)


def pte_page(oa, attr_idx=0, af=1, sh=SH_INNER, ap=0, ng=0, ns=0,
             uxn=0, pxn=0, contig=0, dbm=0):
    if oa & 0xFFF:
        raise ValueError("page OA 0x%x is not 4 KiB aligned" % oa)
    w3 = pte_word3(uxn, pxn, contig, dbm)
    return _pte64(TYPE_TABLE, attr_idx, ns, ap, sh, af, ng, oa, w3)


def pte_block(oa, level, attr_idx=0, af=1, sh=SH_INNER, ap=0, ng=0, ns=0,
              uxn=0, pxn=0, contig=0, dbm=0):
    if level not in (1, 2):
        raise ValueError("block descriptors exist only at levels 1 and 2")
    mask = BLOCK_MASK[level]
    if oa & ~mask & ((1 << 48) - 1):
        raise ValueError("block OA 0x%x not aligned for level %d" % (oa, level))
    w3 = pte_word3(uxn, pxn, contig, dbm)
    return _pte64(TYPE_BLOCK, attr_idx, ns, ap, sh, af, ng, oa, w3)


# ── 64-bit extractors ───────────────────────────────────────────────────────
def pte_type(d):
    return d & TYPE_MASK


def pte_valid(d):
    return pte_type(d) in (TYPE_BLOCK, TYPE_TABLE)


def pte_is_block(d):
    return pte_type(d) == TYPE_BLOCK


def pte_is_table_or_page(d):
    return pte_type(d) == TYPE_TABLE


def pte_attr_idx(d):
    return (d >> ATTR_IDX_SHIFT) & 7


def pte_ns(d):
    return (d >> NS_SHIFT) & 1


def pte_ap(d):
    return (d >> AP_SHIFT) & 3


def pte_sh(d):
    return (d >> SH_SHIFT) & 3


def pte_af(d):
    return (d >> AF_SHIFT) & 1


def pte_ng(d):
    return (d >> NG_SHIFT) & 1


def pte_uxn(d):
    return (d >> UXN_SHIFT) & 1


def pte_pxn(d):
    return (d >> PXN_SHIFT) & 1


def pte_contig(d):
    return (d >> CONTIG_SHIFT) & 1


def pte_dbm(d):
    return (d >> DBM_SHIFT) & 1


def pte_oa(d):
    return d & OA_MASK


# ── 4-level walk (4 KiB granule, 48-bit VA) ─────────────────────────────────
def walk(tables, root_pa, va):
    """Resolve va through tables {table_pa: [512 u64 descriptors]}.

    Returns {"entry", "pa", "level", "kind"} or None for a fault descriptor.
    Raises WalkError for invalid input (bad VA, missing table, block at L3,
    reserved descriptor type 2).
    """
    if va < 0 or va >= (1 << 48):
        raise WalkError("va 0x%x out of 48-bit range" % va)
    table = root_pa
    for level in range(4):
        idx = (va >> LEVEL_SHIFT[level]) & 0x1FF
        entries = tables.get(table)
        if entries is None or len(entries) != 512:
            raise WalkError("missing or malformed table at PA 0x%x (level %d)" % (table, level))
        desc = entries[idx]
        t = pte_type(desc)
        if t == TYPE_FAULT:
            return None
        if t == TYPE_TABLE:
            if level == 3:
                pa = pte_oa(desc) | (va & 0xFFF)
                return {"entry": desc, "pa": pa, "level": 3, "kind": "page"}
            table = pte_oa(desc)
            if table == 0:
                raise WalkError("table descriptor with zero OA at level %d" % level)
            continue
        if t == TYPE_BLOCK:
            if level == 1:
                pa = (desc & BLOCK_MASK[1]) | (va & 0x3FFFFFFF)
                return {"entry": desc, "pa": pa, "level": 1, "kind": "block"}
            if level == 2:
                pa = (desc & BLOCK_MASK[2]) | (va & 0x1FFFFF)
                return {"entry": desc, "pa": pa, "level": 2, "kind": "block"}
            raise WalkError("block descriptor at level %d is invalid" % level)
        raise WalkError("reserved descriptor type 2 at level %d" % level)
    raise WalkError("walk fell through at level 3")

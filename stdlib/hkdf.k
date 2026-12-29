// hkdf.k - HKDF (HMAC-based Key Derivation Function) per RFC 5869
// Pure Krypton implementation. No C/Clang.
// Uses sha256 from stdlib/sha256.k

module sha256
import "k:sha256"

// ============================================================
// HMAC-SHA256
// HMAC(K, m) = SHA-256((K ^ opad) || SHA-256((K ^ ipad) || m))
// Block size for SHA-256 is 64 bytes.
// ============================================================

let HMAC_BLOCK_SIZE = 64
let HMAC_IPAD = 0x36
let HMAC_OPAD = 0x5C

// xorBuf - XOR two byte buffers of equal length, return new buffer
func xorBuf(a, b) {
    let n = bytesLen(a)
    let out = bufNew(n)
    let i = 0
    while i < n {
        bytesSet(out, i, bytesGet(a, i) ^ bytesGet(b, i))
        i = i + 1
    }
    emit out
}

// hmacSha256(key, msg) - HMAC-SHA256, returns 32-byte digest buffer
func hmacSha256(key, msg) {
    let k = key
    let kLen = bytesLen(key)
    // If key longer than block size, hash it first
    if kLen > HMAC_BLOCK_SIZE {
        k = sha256(k)
        kLen = bytesLen(k)
    }
    // Pad key to block size with zeros
    let kPadded = bufNew(HMAC_BLOCK_SIZE)
    let i = 0
    while i < kLen {
        bytesSet(kPadded, i, bytesGet(k, i))
        i = i + 1
    }
    // ipad = K ^ 0x36 repeated
    let ipad = bufNew(HMAC_BLOCK_SIZE)
    i = 0
    while i < HMAC_BLOCK_SIZE {
        bytesSet(ipad, i, bytesGet(kPadded, i) ^ 0x36)
        i = i + 1
    }
    // opad = K ^ 0x5c repeated
    let opad = bufNew(HMAC_BLOCK_SIZE)
    i = 0
    while i < HMAC_BLOCK_SIZE {
        bytesSet(opad, i, bytesGet(kPadded, i) ^ 0x5C)
        i = i + 1
    }
    // inner = SHA-256(ipad || message)
    let innerInput = bufNew(HMAC_BLOCK_SIZE + bytesLen(msg))
    i = 0
    while i < HMAC_BLOCK_SIZE {
        bytesSet(innerInput, i, bytesGet(ipad, i))
        i = i + 1
    }
    i = 0
    while i < bytesLen(msg) {
        bytesSet(innerInput, HMAC_BLOCK_SIZE + i, bytesGet(msg, i))
        i = i + 1
    }
    let innerHash = sha256(innerInput)
    // outer = SHA-256(opad || innerHash)
    let outerInput = bufNew(HMAC_BLOCK_SIZE + 32)
    i = 0
    while i < HMAC_BLOCK_SIZE {
        bytesSet(outerInput, i, bytesGet(opad, i))
        i = i + 1
    }
    i = 0
    while i < 32 {
        bytesSet(outerInput, HMAC_BLOCK_SIZE + i, bytesGet(innerHash, i))
        i = i + 1
    }
    emit sha256(outerInput)
}

// ============================================================
// HKDF-Extract(salt, IKM) = HMAC-256(salt, IKM)
// ============================================================
func hkdfExtract(salt, ikm) {
    emit hmacSha256(salt, ikm)
}

// ============================================================
// HKDF-Expand(PRK, info, L) = T(0) || T(1) || ... || T(n)
// T(0) = HMAC-256(PRK, info || 0x01)
// T(i) = HMAC-256(PRK, T(i-1) || info || i)
// Returns buffer of length dklen
// ============================================================
func hkdfExpand(prk, info, dklen) {
    let n = (dklen + 31) / 32
    let result = bufNew(dklen)
    let t = bufNew(0)
    let i = 0
    while i < n {
        // T(i) = HMAC-256(PRK, T(i-1) || info || i)
        let tLen = bytesLen(t)
        let msg = bufNew(tLen + bytesLen(info) + 1)
        let k = 0
        while k < tLen {
            bytesSet(msg, k, bytesGet(t, k))
            k = k + 1
        }
        k = 0
        while k < bytesLen(info) {
            bytesSet(msg, tLen + k, bytesGet(info, k))
            k = k + 1
        }
        bytesSet(msg, tLen + bytesLen(info), i + 1)
        let ti = hmacSha256(prk, msg)
        // Copy ti into result
        let copyLen = bytesLen(ti)
        if copyLen > dklen - i * 32 {
            copyLen = dklen - i * 32
        }
        let j = 0
        while j < copyLen {
            bytesSet(result, i * 32 + j, bytesGet(ti, j))
            j = j + 1
        }
        t = ti
        i = i + 1
    }
    emit result
}

// ============================================================
// hkdf(ikm, salt, info, dklen) - full HKDF extract+expand
// ============================================================
func hkdf(ikm, salt, info, dklen) {
    let prk = hkdfExtract(salt, ikm)
    emit hkdfExpand(prk, info, dklen)
}

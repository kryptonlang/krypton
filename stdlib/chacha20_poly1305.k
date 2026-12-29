// chacha20_poly1305.k - ChaCha20-Poly1305 AEAD in pure Krypton
// RFC 8439. No native bitwise ops - uses stdlib/bitwise.k
// All 32-bit arithmetic mod 2^32

module chacha20_poly1305

import "k:sha256"
import "k:bitwise"

// ============================================================
// ROTL32 - rotate left 32-bit
// ============================================================
func rotl32(val, n) {
    let nMod = n % 32
    if nMod == 0 { emit val }
    emit bitwise.bitOr(bitwise.shiftLeft(val, nMod), bitwise.shiftRight(val, 32 - nMod))
}

// ============================================================
// CHACHA20 QUARTER ROUND
// ============================================================
// quarterRound(a, b, c, d):
//   a += b; d = rotl(d ^ a, 16)
//   c += d; b = rotl(b ^ c, 12)
//   a += b; d = rotl(d ^ a, 8)
//   c += d; b = rotl(b ^ c, 7)
func quarterRound(a, b, c, d) {
    let a1 = bitwise.add32(a, b)
    let d1 = bitwise.bitXor(d, a1)
    let d1r = bitwise.rotateRight(d1, 16, 32)
    let c1 = bitwise.add32(c, d1r)
    let b1 = bitwise.bitXor(b, c1)
    let b1r = bitwise.rotateRight(b1, 12, 32)
    let a2 = bitwise.add32(a1, b1r)
    let d2 = bitwise.bitXor(d1r, a2)
    let d2r = bitwise.rotateRight(d2, 8, 32)
    let c2 = bitwise.add32(c1, d2r)
    let b2 = bitwise.bitXor(b1, c2)
    let b2r = bitwise.rotateRight(b2, 7, 32)
    let result = bufNew(16)
    bytesWriteU32LE(result, 0, a2)
    bytesWriteU32LE(result, 4, b2r)
    bytesWriteU32LE(result, 8, c2)
    bytesWriteU32LE(result, 12, d2r)
    emit result
}

// ============================================================
// CHACHA20 BLOCK
// ============================================================
// chacha20Block(key, counter, nonce) -> 64-byte keystream block
// key: 256-bit key (32 bytes)
// counter: 32-bit block counter
// nonce: 96-bit nonce (12 bytes)
func chacha20Block(key, counter, nonce) {
    // Constants
    let c0 = 0x61707865  // "expa"
    let c1 = 0x3320646e  // "nd 3"
    let c2 = 0x79622d32  // "2-by"
    let c3 = 0x6b206574  // "te k"

    // State: 16 x 32-bit words
    let j0 = c0
    let j1 = c1
    let j2 = c2
    let j3 = c3
    let j4 = bytesReadU32LE(key, 0)
    let j5 = bytesReadU32LE(key, 4)
    let j6 = bytesReadU32LE(key, 8)
    let j7 = bytesReadU32LE(key, 12)
    let j8 = counter
    let j9 = bytesReadU32LE(key, 16)
    let j10 = bytesReadU32LE(key, 20)
    let j11 = bytesReadU32LE(key, 24)
    let j12 = bytesReadU32LE(key, 28)
    let j13 = bytesReadU32LE(nonce, 0)
    let j14 = bytesReadU32LE(nonce, 4)
    let j15 = bytesReadU32LE(nonce, 8)

    // 20 rounds = 10 double rounds
    let i = 0
    while i < 10 {
        // Column round
        let qr0 = bitwise.bitXor(0, 0) // placeholder - need to restructure
        // Actually quarterRound modifies 4 values in place
        // Let's inline the quarter round operations

        // Column 0: a=j0, b=j1, c=j2, d=j3
        let a = j0; let b = j1; let c = j2; let d = j3
        let a1 = bitwise.add32(a, b)
        let d1 = bitwise.bitXor(d, a1)
        let d1r = bitwise.rotateRight(d1, 16, 32)
        let c1 = bitwise.add32(c, d1r)
        let b1 = bitwise.bitXor(b, c1)
        let b1r = bitwise.rotateRight(b1, 12, 32)
        let a2 = bitwise.add32(a1, b1r)
        let d2 = bitwise.bitXor(d1r, a2)
        let d2r = bitwise.rotateRight(d2, 8, 32)
        let c2 = bitwise.add32(c1, d2r)
        let b2 = bitwise.bitXor(b1, c2)
        let b2r = bitwise.rotateRight(b2, 7, 32)
        j0 = a2; j1 = b2r; j2 = c2; j3 = d2r

        // Column 1: a=j1, b=j2, c=j3, d=j0
        a = j1; b = j2; c = j3; d = j0
        a1 = bitwise.add32(a, b)
        d1 = bitwise.bitXor(d, a1)
        d1r = bitwise.rotateRight(d1, 16, 32)
        c1 = bitwise.add32(c, d1r)
        b1 = bitwise.bitXor(b, c1)
        b1r = bitwise.rotateRight(b1, 12, 32)
        a2 = bitwise.add32(a1, b1r)
        d2 = bitwise.bitXor(d1r, a2)
        d2r = bitwise.rotateRight(d2, 8, 32)
        c2 = bitwise.add32(c1, d2r)
        b2 = bitwise.bitXor(b1, c2)
        b2r = bitwise.rotateRight(b2, 7, 32)
        j1 = a2; j2 = b2r; j3 = c2; j0 = d2r

        // Column 2: a=j2, b=j3, c=j0, d=j1
        a = j2; b = j3; c = j0; d = j1
        a1 = bitwise.add32(a, b)
        d1 = bitwise.bitXor(d, a1)
        d1r = bitwise.rotateRight(d1, 16, 32)
        c1 = bitwise.add32(c, d1r)
        b1 = bitwise.bitXor(b, c1)
        b1r = bitwise.rotateRight(b1, 12, 32)
        a2 = bitwise.add32(a1, b1r)
        d2 = bitwise.bitXor(d1r, a2)
        d2r = bitwise.rotateRight(d2, 8, 32)
        c2 = bitwise.add32(c1, d2r)
        b2 = bitwise.bitXor(b1, c2)
        b2r = bitwise.rotateRight(b2, 7, 32)
        j2 = a2; j3 = b2r; j0 = c2; j1 = d2r

        // Column 3: a=j3, b=j0, c=j1, d=j2
        a = j3; b = j0; c = j1; d = j2
        a1 = bitwise.add32(a, b)
        d1 = bitwise.bitXor(d, a1)
        d1r = bitwise.rotateRight(d1, 16, 32)
        c1 = bitwise.add32(c, d1r)
        b1 = bitwise.bitXor(b, c1)
        b1r = bitwise.rotateRight(b1, 12, 32)
        a2 = bitwise.add32(a1, b1r)
        d2 = bitwise.bitXor(d1r, a2)
        d2r = bitwise.rotateRight(d2, 8, 32)
        c2 = bitwise.add32(c1, d2r)
        b2 = bitwise.bitXor(b1, c2)
        b2r = bitwise.rotateRight(b2, 7, 32)
        j3 = a2; j0 = b2r; j1 = c2; j2 = d2r

        // Diagonal round: a=j0, b=j3, c=j2, d=j1
        a = j0; b = j3; c = j2; d = j1
        a1 = bitwise.add32(a, b)
        d1 = bitwise.bitXor(d, a1)
        d1r = bitwise.rotateRight(d1, 16, 32)
        c1 = bitwise.add32(c, d1r)
        b1 = bitwise.bitXor(b, c1)
        b1r = bitwise.rotateRight(b1, 12, 32)
        a2 = bitwise.add32(a1, b1r)
        d2 = bitwise.bitXor(d1r, a2)
        d2r = bitwise.rotateRight(d2, 8, 32)
        c2 = bitwise.add32(c1, d2r)
        b2 = bitwise.bitXor(b1, c2)
        b2r = bitwise.rotateRight(b2, 7, 32)
        j0 = a2; j3 = b2r; j2 = c2; j1 = d2r

        // Diagonal round: a=j1, b=j0, c=j3, d=j2
        a = j1; b = j0; c = j3; d = j2
        a1 = bitwise.add32(a, b)
        d1 = bitwise.bitXor(d, a1)
        d1r = bitwise.rotateRight(d1, 16, 32)
        c1 = bitwise.add32(c, d1r)
        b1 = bitwise.bitXor(b, c1)
        b1r = bitwise.rotateRight(b1, 12, 32)
        a2 = bitwise.add32(a1, b1r)
        d2 = bitwise.bitXor(d1r, a2)
        d2r = bitwise.rotateRight(d2, 8, 32)
        c2 = bitwise.add32(c1, d2r)
        b2 = bitwise.bitXor(b1, c2)
        b2r = bitwise.rotateRight(b2, 7, 32)
        j1 = a2; j0 = b2r; j3 = c2; j2 = d2r

        // Diagonal round: a=j2, b=j1, c=j0, d=j3
        a = j2; b = j1; c = j0; d = j3
        a1 = bitwise.add32(a, b)
        d1 = bitwise.bitXor(d, a1)
        d1r = bitwise.rotateRight(d1, 16, 32)
        c1 = bitwise.add32(c, d1r)
        b1 = bitwise.bitXor(b, c1)
        b1r = bitwise.rotateRight(b1, 12, 32)
        a2 = bitwise.add32(a1, b1r)
        d2 = bitwise.bitXor(d1r, a2)
        d2r = bitwise.rotateRight(d2, 8, 32)
        c2 = bitwise.add32(c1, d2r)
        b2 = bitwise.bitXor(b1, c2)
        b2r = bitwise.rotateRight(b2, 7, 32)
        j2 = a2; j1 = b2r; j0 = c2; j3 = d2r

        // Diagonal round: a=j3, b=j2, c=j1, d=j0
        a = j3; b = j2; c = j1; d = j0
        a1 = bitwise.add32(a, b)
        d1 = bitwise.bitXor(d, a1)
        d1r = bitwise.rotateRight(d1, 16, 32)
        c1 = bitwise.add32(c, d1r)
        b1 = bitwise.bitXor(b, c1)
        b1r = bitwise.rotateRight(b1, 12, 32)
        a2 = bitwise.add32(a1, b1r)
        d2 = bitwise.bitXor(d1r, a2)
        d2r = bitwise.rotateRight(d2, 8, 32)
        c2 = bitwise.add32(c1, d2r)
        b2 = bitwise.bitXor(b1, c2)
        b2r = bitwise.rotateRight(b2, 7, 32)
        j3 = a2; j2 = b2r; j1 = c2; j0 = d2r

        i = i + 1
    }

    // Add original key and counter
    let out = bufNew(64)
    let v0 = bitwise.add32(j0, c0)
    let v1 = bitwise.add32(j1, c1)
    let v2 = bitwise.add32(j2, c2)
    let v3 = bitwise.add32(j3, c3)
    let v4 = bitwise.add32(j4, j4)  // j4 is key[0]
    let v5 = bitwise.add32(j5, j5)
    let v6 = bitwise.add32(j6, j6)
    let v7 = bitwise.add32(j7, j7)
    let v8 = bitwise.add32(j8, j8)
    let v9 = bitwise.add32(j9, j9)
    let v10 = bitwise.add32(j10, j10)
    let v11 = bitwise.add32(j11, j11)
    let v12 = bitwise.add32(j12, j12)
    let v13 = bitwise.add32(j13, j13)
    let v14 = bitwise.add32(j14, j14)
    let v15 = bitwise.add32(j15, j15)

    bytesWriteU32LE(out, 0, v0)
    bytesWriteU32LE(out, 4, v1)
    bytesWriteU32LE(out, 8, v2)
    bytesWriteU32LE(out, 12, v3)
    bytesWriteU32LE(out, 16, v4)
    bytesWriteU32LE(out, 20, v5)
    bytesWriteU32LE(out, 24, v6)
    bytesWriteU32LE(out, 28, v7)
    bytesWriteU32LE(out, 32, v8)
    bytesWriteU32LE(out, 36, v9)
    bytesWriteU32LE(out, 40, v10)
    bytesWriteU32LE(out, 44, v11)
    bytesWriteU32LE(out, 48, v12)
    bytesWriteU32LE(out, 52, v13)
    bytesWriteU32LE(out, 56, v14)
    bytesWriteU32LE(out, 60, v15)
    emit out
}

// ============================================================
// CHACHA20 ENCRYPT/DECRYPT (XOR stream)
// ============================================================
func chacha20Encrypt(key, nonce, counterStart, plaintext) {
    let out = bufNew(bytesLen(plaintext))
    let blockCounter = counterStart
    let offset = 0
    while offset < bytesLen(plaintext) {
        let block = chacha20Block(key, blockCounter, nonce)
        let remaining = bytesLen(plaintext) - offset
        let blockLen = 64
        if remaining < 64 { blockLen = remaining }
        let i = 0
        while i < blockLen {
            bytesSet(out, offset + i, bytesGet(plaintext, offset + i) ^ bytesGet(block, i))
            i = i + 1
        }
        offset = offset + blockLen
        blockCounter = blockCounter + 1
    }
    emit out
}

// chacha20Decrypt = chacha20Encrypt (XOR stream is symmetric)
func chacha20Decrypt(key, nonce, counterStart, ciphertext) {
    emit chacha20Encrypt(key, nonce, counterStart, ciphertext)
}

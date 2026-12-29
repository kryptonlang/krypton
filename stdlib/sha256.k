// sha256.k - SHA-256 in pure Krypton
// No native bitwise ops - uses stdlib/bitwise.k for all bit manipulation
// Buffer ops via stdlib/bytes.k
// All arithmetic mod 2^32 via add32/mask32

module sha256

import "k:bitwise"

// ============================================================
// INITIAL HASH VALUES (first 32 bits of fractional parts of
// cube roots of first 8 primes: 2,3,5,7,11,13,17,19)
// ============================================================
let H0 = 1779399751   // 0x6a09e667
let H1 = 3139384837   // 0xbb67ae85
let H2 = 1014979314   // 0x3c6ef372
let H3 = 2772779322   // 0xa54ff53a
let H4 = 1361522303   // 0x510e527f
let H5 = 2603812364   // 0x9b05688c
let H6 = 530879019    // 0x1f83d9ab
let H7 = 1535067545   // 0x5be0cd19

// ============================================================
// ROUND CONSTANTS K[0..63] (first 32 bits of fractional parts of
// cube roots of first 64 primes)
// ============================================================
let K0  = 1116352408  // 0x428a2f98
let K1  = 1859775393  // 0x71374491
let K2  = 3043832911  // 0xb5c0fbcf
let K3  = 3923007517  // 0xe9b5dba5
let K4  = 961987163   // 0x3956c25b
let K5  = 1508970993  // 0x59f111f1
let K6  = 2454346436  // 0x923f82a4
let K7  = 3125887429  // 0xab1c5ed5
let K8  = 3625366328  // 0xd807aa98
let K9  = 310598401   // 0x12835b01
let K10 = 607225278   // 0x243185be
let K11 = 1426881987  // 0x550c7dc3
let K12 = 1919045514  // 0x72be5d74
let K13 = 2160950654  // 0x80deb1fe
let K14 = 2612649191  // 0x9bdc06a7
let K15 = 3248327252  // 0xc19bf174
let K16 = 3835240961  // 0xe49b69c1
let K17 = 4022224774  // 0xefbe4786
let K18 = 2051769542  // 0x0fc19dc6
let K19 = 603929676   // 0x240ca1cc
let K20 = 772388207   // 0x2de92c6f
let K21 = 1247799402  // 0x4a7484aa
let K22 = 1530377180  // 0x5cb0a9dc
let K23 = 1991432922  // 0x76f988da
let K24 = 2554047946  // 0x983e5152
let K25 = 2828405613  // 0xa831c66d
let K26 = 2949755656  // 0xb00327c8
let K27 = 3203338199  // 0xbf597fc7
let K28 = 3340443939  // 0xc6e00bf3
let K29 = 3580002567  // 0xd5a79147
let K30 = 113365377   // 0x06ca6351
let K31 = 338241895   // 0x14292967
let K32 = 666983199   // 0x27b70a85
let K33 = 775892296   // 0x2e1b2138
let K34 = 1297051164  // 0x4d2c6dfc
let K35 = 1397694251  // 0x53380d13
let K36 = 1697281540  // 0x650a7354
let K37 = 1990015819  // 0x766a0abb
let K38 = 2180452394  // 0x81c2c92e
let K39 = 2458863349  // 0x92722c85
let K40 = 2725259933  // 0xa2bfe8a1
let K41 = 2835229515  // 0xa81a664b
let K42 = 3269614032  // 0xc24b8b70
let K43 = 3334630851  // 0xc76c51a3
let K44 = 3516421913  // 0xd192e819
let K45 = 3603016900  // 0xd6990624
let K46 = 4097860405  // 0xf40e3585
let K47 = 2761340304  // 0x106aa070
let K48 = 4317816422  // 0x19a4c116
let K49 = 504890301   // 0x1e376c08
let K50 = 663121436   // 0x2748774c
let K51 = 876239997   // 0x34b0bcb5
let K52 = 956717931   // 0x391c0cb3
let K53 = 1318042442  // 0x4ed8aa4a
let K54 = 1531078619  // 0x5b9cca4f
let K55 = 1749879123  // 0x682e6ff3
let K56 = 1956640110  // 0x748f82ee
let K57 = 2022839855  // 0x78a5636f
let K58 = 2221795460  // 0x84c87814
let K59 = 2358765928  // 0x8cc70208
let K60 = 2429313498  // 0x90befffa
let K61 = 2748523291  // 0xa4506ceb
let K62 = 3205724919  // 0xbef9a3f7
let K63 = 3326517526  // 0xc67178f2

// ============================================================
// BOOLEAN FUNCTIONS
// ============================================================

// Ch(e, f, g) = (e & f) ^ (~e & g)
func Ch(e, f, g) {
    let eAndF = bitwise.bitAnd(e, f)
    let notE = bitwise.bitNot(e, 32)
    let notEAndG = bitwise.bitAnd(notE, g)
    emit bitwise.bitXor(eAndF, notEAndG)
}

// Maj(a, b, c) = (a & b) ^ (a & c) ^ (b & c)
func Maj(a, b, c) {
    let aAndB = bitwise.bitAnd(a, b)
    let aAndC = bitwise.bitAnd(a, c)
    let bAndC = bitwise.bitAnd(b, c)
    let t1 = bitwise.bitXor(aAndB, aAndC)
    emit bitwise.bitXor(t1, bAndC)
}

// Sigma0(x) = ROTR(x,2) ^ ROTR(x,13) ^ ROTR(x,22)
func Sigma0(x) {
    let r2 = bitwise.rotateRight(x, 2, 32)
    let r13 = bitwise.rotateRight(x, 13, 32)
    let r22 = bitwise.rotateRight(x, 22, 32)
    let t1 = bitwise.bitXor(r2, r13)
    emit bitwise.bitXor(t1, r22)
}

// Sigma1(x) = ROTR(x,6) ^ ROTR(x,11) ^ ROTR(x,25)
func Sigma1(x) {
    let r6 = bitwise.rotateRight(x, 6, 32)
    let r11 = bitwise.rotateRight(x, 11, 32)
    let r25 = bitwise.rotateRight(x, 25, 32)
    let t1 = bitwise.bitXor(r6, r11)
    emit bitwise.bitXor(t1, r25)
}

// sigma0(x) = ROTR(x,7) ^ ROTR(x,18) ^ (x >> 3)
func sigma0(x) {
    let r7 = bitwise.rotateRight(x, 7, 32)
    let r18 = bitwise.rotateRight(x, 18, 32)
    let x3 = bitwise.shiftRight(x, 3)
    let t1 = bitwise.bitXor(r7, r18)
    emit bitwise.bitXor(t1, x3)
}

// sigma1(x) = ROTR(x,17) ^ ROTR(x,19) ^ (x >> 10)
func sigma1(x) {
    let r17 = bitwise.rotateRight(x, 17, 32)
    let r19 = bitwise.rotateRight(x, 19, 32)
    let x10 = bitwise.shiftRight(x, 10)
    let t1 = bitwise.bitXor(r17, r19)
    emit bitwise.bitXor(t1, x10)
}

// ============================================================
// ROUND CONSTANT K[j]
// ============================================================
func K(j) {
    if j == 0 { emit K0 }
    if j == 1 { emit K1 }
    if j == 2 { emit K2 }
    if j == 3 { emit K3 }
    if j == 4 { emit K4 }
    if j == 5 { emit K5 }
    if j == 6 { emit K6 }
    if j == 7 { emit K7 }
    if j == 8 { emit K8 }
    if j == 9 { emit K9 }
    if j == 10 { emit K10 }
    if j == 11 { emit K11 }
    if j == 12 { emit K12 }
    if j == 13 { emit K13 }
    if j == 14 { emit K14 }
    if j == 15 { emit K15 }
    if j == 16 { emit K16 }
    if j == 17 { emit K17 }
    if j == 18 { emit K18 }
    if j == 19 { emit K19 }
    if j == 20 { emit K20 }
    if j == 21 { emit K21 }
    if j == 22 { emit K22 }
    if j == 23 { emit K23 }
    if j == 24 { emit K24 }
    if j == 25 { emit K25 }
    if j == 26 { emit K26 }
    if j == 27 { emit K27 }
    if j == 28 { emit K28 }
    if j == 29 { emit K29 }
    if j == 30 { emit K30 }
    if j == 31 { emit K31 }
    if j == 32 { emit K32 }
    if j == 33 { emit K33 }
    if j == 34 { emit K34 }
    if j == 35 { emit K35 }
    if j == 36 { emit K36 }
    if j == 37 { emit K37 }
    if j == 38 { emit K38 }
    if j == 39 { emit K39 }
    if j == 40 { emit K40 }
    if j == 41 { emit K41 }
    if j == 42 { emit K42 }
    if j == 43 { emit K43 }
    if j == 44 { emit K44 }
    if j == 45 { emit K45 }
    if j == 46 { emit K46 }
    if j == 47 { emit K47 }
    if j == 48 { emit K48 }
    if j == 49 { emit K49 }
    if j == 50 { emit K50 }
    if j == 51 { emit K51 }
    if j == 52 { emit K52 }
    if j == 53 { emit K53 }
    if j == 54 { emit K54 }
    if j == 55 { emit K55 }
    if j == 56 { emit K56 }
    if j == 57 { emit K57 }
    if j == 58 { emit K58 }
    if j == 59 { emit K59 }
    if j == 60 { emit K60 }
    if j == 61 { emit K61 }
    if j == 62 { emit K62 }
    if j == 63 { emit K63 }
    emit 0
}

// ============================================================
// MESSAGE SCHEDULE PREPARATION
// ============================================================

// Prepare message schedule W[0..63] from 512-bit block
// W[0..15] from big-endian bytes of input block
// W[16..63] = sigma1(W[j-2]) + W[j-7] + sigma0(W[j-15]) + W[j-16] (mod 2^32)
// W is stored as bufNew(256) - 64 dwords at offsets 0,4,8,...,252
func prepareMessageSchedule(blockBuf) {
    let W = bufNew(256)
    // W[0..15] from big-endian bytes
    let j = 0
    while j < 16 {
        let off = j * 4
        let b0 = bufGetByte(bytesRaw(blockBuf), off)
        let b1 = bufGetByte(bytesRaw(blockBuf), off + 1)
        let b2 = bufGetByte(bytesRaw(blockBuf), off + 2)
        let b3 = bufGetByte(bytesRaw(blockBuf), off + 3)
        // big-endian: b0 * 2^24 + b1 * 2^16 + b2 * 2^8 + b3
        let w = b0 * 16777216 + b1 * 65536 + b2 * 256 + b3
        bytesWriteU32LE(W, off, w)
        j = j + 1
    }
    // W[16..63]
    j = 16
    while j < 64 {
        let wj2 = bytesReadU32LE(W, (j - 2) * 4)
        let wj7 = bytesReadU32LE(W, (j - 7) * 4)
        let wj15 = bytesReadU32LE(W, (j - 15) * 4)
        let wj16 = bytesReadU32LE(W, (j - 16) * 4)
        let s1 = sigma1(wj2)
        let s0 = sigma0(wj16)
        let t1 = bitwise.add32(s1, wj7)
        let t2 = bitwise.add32(s0, wj16)
        let w = bitwise.add32(t1, t2)
        bytesWriteU32LE(W, j * 4, w)
        j = j + 1
    }
    emit W
}

// ============================================================
// SHA-256 MAIN FUNCTION
// ============================================================

// sha256(data) - compute SHA-256 hash
// Returns: digest buffer (32 bytes)
func sha256(data) {
    // Initialize hash values
    let h0 = H0
    let h1 = H1
    let h2 = H2
    let h3 = H3
    let h4 = H4
    let h5 = H5
    let h6 = H6
    let h7 = H7

    // Pad message
    let msgLen = bytesLen(data)
    let bitLen = msgLen * 8
    // paddedLen = msgLen + 1 + pad + 8
    // pad = (56 - (msgLen + 1) % 64) % 64
    let pad = (56 - ((msgLen + 1) % 64)) % 64
    let paddedLen = msgLen + 1 + pad + 8
    let padded = bufNew(paddedLen)
    // Copy data
    let i = 0
    while i < msgLen {
        bytesSet(padded, i, bytesGet(data, i))
        i = i + 1
    }
    // Append 0x80
    bytesSet(padded, msgLen, 0x80)
    // Pad with zeros
    let padStart = msgLen + 1
    i = padStart
    while i < padStart + pad {
        bytesSet(padded, i, 0)
        i = i + 1
    }
    // Append 64-bit big-endian bit length
    // bitLen is 64-bit, store high 4 bytes then low 4 bytes
    let highBits = bitLen / 4294967296
    let lowBits = bitLen % 4294967296
    // Write high bits big-endian
    let hiOff = padStart + pad
    let hb0 = (highBits / 16777216) % 256
    let hb1 = (highBits / 65536) % 256
    let hb2 = (highBits / 256) % 256
    let hb3 = highBits % 256
    bytesSet(padded, hiOff, hb0)
    bytesSet(padded, hiOff + 1, hb1)
    bytesSet(padded, hiOff + 2, hb2)
    bytesSet(padded, hiOff + 3, hb3)
    // Write low bits big-endian
    let l0 = (lowBits / 16777216) % 256
    let l1b = (lowBits / 65536) % 256
    let l2b = (lowBits / 256) % 256
    let l3b = lowBits % 256
    bytesSet(padded, hiOff + 4, l0)
    bytesSet(padded, hiOff + 5, l1b)
    bytesSet(padded, hiOff + 6, l2b)
    bytesSet(padded, hiOff + 7, l3b)

    // Process each 512-bit block
    let numBlocks = paddedLen / 64
    let blockIdx = 0
    while blockIdx < numBlocks {
        let blockOff = blockIdx * 64
        // Extract 64-byte block
        let blockBuf = bufNew(64)
        let bi = 0
        while bi < 64 {
            bytesSet(blockBuf, bi, bytesGet(padded, blockOff + bi))
            bi = bi + 1
        }

        // Prepare message schedule
        let W = prepareMessageSchedule(blockBuf)

        // Initialize working variables
        let a = h0
        let b = h1
        let c = h2
        let d = h3
        let e = h4
        let f = h5
        let g = h6
        let h = h7

        // 64 rounds
        let j = 0
        while j < 64 {
            let wj = bytesReadU32LE(W, j * 4)
            let t1 = bitwise.add32(h, Sigma1(e))
            t1 = bitwise.add32(t1, Ch(e, f, g))
            t1 = bitwise.add32(t1, K(j))
            t1 = bitwise.add32(t1, wj)
            let t2 = bitwise.add32(Sigma0(a), Maj(a, b, c))
            h = g
            g = f
            f = e
            e = bitwise.add32(d, t1)
            d = c
            c = b
            b = a
            a = bitwise.add32(t1, t2)
            j = j + 1
        }

        // Add compressed chunk to current hash value
        h0 = bitwise.add32(h0, a)
        h1 = bitwise.add32(h1, b)
        h2 = bitwise.add32(h2, c)
        h3 = bitwise.add32(h3, d)
        h4 = bitwise.add32(h4, e)
        h5 = bitwise.add32(h5, f)
        h6 = bitwise.add32(h6, g)
        h7 = bitwise.add32(h7, h)

        blockIdx = blockIdx + 1
    }

    // Produce digest
    let digest = bufNew(32)
    let writeWord = 0
    while writeWord < 8 {
        let hw2 = h0
        if writeWord == 1 { hw2 = h1 }
        if writeWord == 2 { hw2 = h2 }
        if writeWord == 3 { hw2 = h3 }
        if writeWord == 4 { hw2 = h4 }
        if writeWord == 5 { hw2 = h5 }
        if writeWord == 6 { hw2 = h6 }
        if writeWord == 7 { hw2 = h7 }
        let b0 = (hw2 / 16777216) % 256
        let b1 = (hw2 / 65536) % 256
        let b2 = (hw2 / 256) % 256
        let b3 = hw2 % 256
        bytesSet(digest, writeWord * 4, b0)
        bytesSet(digest, writeWord * 4 + 1, b1)
        bytesSet(digest, writeWord * 4 + 2, b2)
        bytesSet(digest, writeWord * 4 + 3, b3)
        writeWord = writeWord + 1
    }
    emit digest
}

// sha256Hex(data) - compute SHA-256 hash, return 64-char hex string
func sha256Hex(data) {
    let d = sha256(data)
    let out = sbNew()
    let i = 0
    while i < 32 {
        let b = bufGetByte(bytesRaw(d), i)
        let hi = (b / 16) % 16
        let lo = b % 16
        // hex digits: 0-9 = 48-57, a-f = 97-102
        let hc = if hi < 10 then 48 + hi else 87 + (hi - 10)
        let lc = if lo < 10 then 48 + lo else 87 + (lo - 10)
        sbAppend(out, charCode(hc))
        sbAppend(out, charCode(lc))
        i = i + 1
    }
    emit sbToString(out)
}

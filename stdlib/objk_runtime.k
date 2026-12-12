// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see third_party/krypton/LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// Modified in libobjk:
//   - Validate registered arity for 3..6 arguments.
//   - Phase 1: Version/ABI/capability queries and unified explicit/shared runtime.
//   - Phase 2: Rooted, typed platform attachment registry with generation/session/kind
//              validation, borrow pinning, window invalidation, and field policy 4.
//   - Phase 3: Cancellable observation subscriptions with snapshot traversal and
//              weak-target/validated-signature UI action connections.
//   - Phase 4: Thread confinement tags and ordered session/window teardown helpers.
//   - Phase 6: O(1) direct-mapped handle index, sealed-class method cache, and
//              bounded selector interning stored in the arena tail region.
// Handles are IDs, not interior pointers: the native GC scans roots, not graphs.

module objk_runtime

// Constants are accessor functions, not module-level lets: the Linux
// x86_64 seed frontend does not initialize literal module globals
// (they read as 0 and turn "% SLOT_COUNT" into a division by zero).
func _okMagic() { emit 1330006603 }
func _okAbiVersionConst() { emit 1 }
func _okApiVersionConst() { emit 1 }
func _okTailBytes() { emit 8192 }
func _okIndexSlots() { emit 256 }
func _okMcacheSlots() { emit 64 }
func _okInternSlots() { emit 120 }
func _okAttrMagic() { emit 1096045650 }

let objkSharedRuntime = 0
let objkNextRegistryId = 1
let objkReg1 = 0
let objkReg2 = 0
let objkReg3 = 0
let objkReg4 = 0
let objkReg5 = 0
let objkReg6 = 0
let objkReg7 = 0
let objkReg8 = 0

func okKFail(message) {
    print("Objective-K: " + message)
    exit("1")
}

// --- Phase 1: Version, ABI, and Capability Contract -----------------------

func okKVersion() { emit "2.5.0" }
func okKApiVersion() { emit _okApiVersionConst() }
func okKAbiVersion() { emit _okAbiVersionConst() }

func okKRequireAbi(expectedAbi) {
    if expectedAbi != _okAbiVersionConst() {
        okKFail("incompatible Objective-K ABI: expected " + toStr(expectedAbi) + " got " + toStr(_okAbiVersionConst()))
    }
    emit _okAbiVersionConst()
}

func okKHasCapability(name) {
    if name == "core" { emit 1 }
    if name == "protocols" { emit 1 }
    if name == "witnesses" { emit 1 }
    if name == "observers" { emit 1 }
    if name == "subscriptions" { emit 1 }
    if name == "attachments" { emit 1 }
    if name == "actions" { emit 1 }
    if name == "arity6" { emit 1 }
    if name == "shared-runtime" { emit 1 }
    if name == "indexed-lookup" { emit 1 }
    if name == "method-cache" { emit 1 }
    if name == "selector-intern" { emit 1 }
    if name == "thread-confinement" { emit 1 }
    emit 0
}

func okKRequireCapability(name) {
    if okKHasCapability(name) != 1 {
        okKFail("unsupported capability: " + name)
    }
    emit 1
}

// --- Arena Allocation and O(1) Indexed Handle Lookup ----------------------
// Bytes 0..capacity-1 hold the 32-byte header and arena blocks (32..used).
// Bytes capacity..capacity+8191 hold the O(1) handle index, telemetry/metadata,
// method resolution cache, and bounded selector intern table so block offsets
// and watermarks in 0..capacity remain unchanged.

func _okKMetaOff(runtime, slot) {
    emit bufGetQwordAt(runtime, 0) + 4096 + slot * 8
}

func _okKMetaGet(runtime, slot) {
    emit bufGetQwordAt(runtime, _okKMetaOff(runtime, slot))
}

func _okKMetaSet(runtime, slot, value) {
    bufSetQwordAt(runtime, _okKMetaOff(runtime, slot), value)
}

func _okKMetaInc(runtime, slot, delta) {
    let off = _okKMetaOff(runtime, slot)
    let next = bufGetQwordAt(runtime, off) + delta
    bufSetQwordAt(runtime, off, next)
    emit next
}

func okKValidateRuntime(runtime) {
    // NOTE: never compare a buf handle to "" — buf handles stringify to ""
    // in Krypton, so `runtime == ""` is always true for a live arena.
    if runtime == 0 { okKFail("invalid runtime arena") }
    let cap = bufGetQwordAt(runtime, 0)
    if cap < 64 || cap > 1048576 { okKFail("invalid runtime arena") }
    if bufGetQwordAt(runtime, cap + 4096) != _okMagic() { okKFail("invalid runtime arena") }
    emit runtime
}

func okKRuntime(capacity) {
    if capacity < 64 || capacity > 1048576 { okKFail("arena capacity out of range") }
    let runtime = bufNew(capacity + _okTailBytes())
    bufSetQwordAt(runtime, 0, capacity)
    bufSetQwordAt(runtime, 8, 32)
    bufSetQwordAt(runtime, 16, 24)
    bufSetQwordAt(runtime, 24, _okAbiVersionConst())
    _okKMetaSet(runtime, 0, _okMagic())
    _okKMetaSet(runtime, 1, _okAbiVersionConst())
    _okKMetaSet(runtime, 2, _okApiVersionConst())
    _okKMetaSet(runtime, 3, 0)
    if objkSharedRuntime == 0 {
        objkSharedRuntime = runtime
    }
    emit runtime
}

func _okKIndexOff(runtime, handle) {
    let cap = bufGetQwordAt(runtime, 0)
    let slot = ((handle - 24) / 16) % _okIndexSlots()
    emit cap + slot * 16
}

func okKAllocate(runtime, bytes) {
    let used = bufGetQwordAt(runtime, 8)
    let size = ((bytes + 7) / 8) * 8 + 16
    let cursor = 32
    while cursor < used {
        if bufGetQwordAt(runtime, cursor + 16) == 0 {
            let next = cursor + bufGetQwordAt(runtime, cursor)
            while next < used && bufGetQwordAt(runtime, next + 16) == 0 {
                bufSetQwordAt(runtime, cursor, bufGetQwordAt(runtime, cursor) + bufGetQwordAt(runtime, next))
                next = cursor + bufGetQwordAt(runtime, cursor)
            }
            let available = bufGetQwordAt(runtime, cursor)
            if available >= size {
                if available - size >= 24 {
                    let remainder = cursor + size
                    bufSetQwordAt(runtime, remainder, available - size)
                    bufSetQwordAt(runtime, remainder + 8, 0)
                    bufSetQwordAt(runtime, remainder + 16, 0)
                    bufSetQwordAt(runtime, cursor, size)
                }
                break
            }
        }
        cursor += bufGetQwordAt(runtime, cursor)
    }
    if cursor == used {
        if cursor + size > bufGetQwordAt(runtime, 0) { okKFail("arena full") }
        bufSetQwordAt(runtime, cursor, size)
        bufSetQwordAt(runtime, 8, cursor + size)
    }
    let handle = bufGetQwordAt(runtime, 16)
    if handle > 999999984 { okKFail("handle ID exhausted") }
    bufSetQwordAt(runtime, 16, handle + 16)
    bufSetQwordAt(runtime, cursor + 8, handle)
    bufSetQwordAt(runtime, cursor + 16, 6)
    let idxOff = _okKIndexOff(runtime, handle)
    bufSetQwordAt(runtime, idxOff, handle)
    bufSetQwordAt(runtime, idxOff + 8, cursor)
    emit handle
}

func okKLookup(runtime, handle) {
    if handle < 24 || handle >= bufGetQwordAt(runtime, 16) || handle % 16 != 8 { okKFail("invalid handle") }
    let idxOff = _okKIndexOff(runtime, handle)
    if bufGetQwordAt(runtime, idxOff) == handle {
        let cachedCursor = bufGetQwordAt(runtime, idxOff + 8)
        if cachedCursor == 0 {
            _okKMetaInc(runtime, 7, 1)
            emit 0
        }
        if cachedCursor >= 32 && cachedCursor < bufGetQwordAt(runtime, 8) {
            if bufGetQwordAt(runtime, cachedCursor + 8) == handle && bufGetQwordAt(runtime, cachedCursor + 16) != 0 {
                _okKMetaInc(runtime, 7, 1)
                emit cachedCursor + 16
            }
        }
        _okKMetaInc(runtime, 7, 1)
        emit 0
    }
    _okKMetaInc(runtime, 8, 1)
    let cursor = 32
    let used = bufGetQwordAt(runtime, 8)
    while cursor < used {
        if bufGetQwordAt(runtime, cursor + 8) == handle && bufGetQwordAt(runtime, cursor + 16) != 0 {
            bufSetQwordAt(runtime, idxOff, handle)
            bufSetQwordAt(runtime, idxOff + 8, cursor)
            emit cursor + 16
        }
        cursor += bufGetQwordAt(runtime, cursor)
    }
    emit 0
}

func okKOffset(runtime, handle) {
    let offset = okKLookup(runtime, handle)
    if offset == 0 { okKFail("object released or stale handle") }
    emit offset
}

func okKRead(runtime, handle, offset) {
    emit bufGetQwordAt(runtime, okKOffset(runtime, handle) + offset)
}

func okKWrite(runtime, handle, offset, value) {
    bufSetQwordAt(runtime, okKOffset(runtime, handle) + offset, value)
}

func okKRequire(runtime, handle, kind) {
    if okKRead(runtime, handle, 0) != kind { okKFail("wrong handle kind") }
    emit handle
}

func doKFree(runtime, handle) {
    let offset = okKOffset(runtime, handle)
    bufSetQwordAt(runtime, offset, 0)
    let idxOff = _okKIndexOff(runtime, handle)
    if bufGetQwordAt(runtime, idxOff) == handle {
        bufSetQwordAt(runtime, idxOff + 8, 0)
    }
    let cursor = 32
    let freeTail = 0
    let used = bufGetQwordAt(runtime, 8)
    while cursor < used {
        if bufGetQwordAt(runtime, cursor + 16) == 0 {
            if freeTail == 0 { freeTail = cursor }
        } else {
            freeTail = 0
        }
        cursor += bufGetQwordAt(runtime, cursor)
    }
    if freeTail != 0 { bufSetQwordAt(runtime, 8, freeTail) }
}

// --- Phase 4: Thread Confinement & Runtime Introspection ------------------

func okKBindThread(runtime, threadTag) {
    okKValidateRuntime(runtime)
    if threadTag <= 0 || threadTag > 1000000000 { okKFail("invalid thread tag") }
    let current = _okKMetaGet(runtime, 3)
    if current != 0 && current != threadTag { okKFail("runtime already bound to another thread") }
    _okKMetaSet(runtime, 3, threadTag)
    emit threadTag
}

func okKThreadTag(runtime) {
    okKValidateRuntime(runtime)
    emit _okKMetaGet(runtime, 3)
}

func okKCheckThread(runtime, threadTag) {
    okKValidateRuntime(runtime)
    let current = _okKMetaGet(runtime, 3)
    if current != 0 && current != threadTag {
        okKFail("cross-thread runtime access denied")
    }
    emit 1
}

func okKLiveObjects(runtime)       { okKValidateRuntime(runtime); emit _okKMetaGet(runtime, 4) }
func okKLiveSubscriptions(runtime) { okKValidateRuntime(runtime); emit _okKMetaGet(runtime, 5) }
func okKLiveConnections(runtime)   { okKValidateRuntime(runtime); emit _okKMetaGet(runtime, 6) }
func okKIndexHits(runtime)         { okKValidateRuntime(runtime); emit _okKMetaGet(runtime, 7) }
func okKIndexMisses(runtime)       { okKValidateRuntime(runtime); emit _okKMetaGet(runtime, 8) }
func okKMethodCacheHits(runtime)   { okKValidateRuntime(runtime); emit _okKMetaGet(runtime, 9) }
func okKMethodCacheMisses(runtime) { okKValidateRuntime(runtime); emit _okKMetaGet(runtime, 10) }

// Record layouts: class {kind,parent,name,methods,sealed,cleanup,protocols,observers};
// method {kind,next,name,arity,fn,argClassA,argClassB,resultClass};
// object {kind,class,refs,fields,alive,observers};
// field {kind,next,name,value,policy};
// text {kind,length,refs,state,bytes...}.
// Field policy: 0 borrowed, 1 owned object, 2 weak object, 3 owned text, 4 platform attachment token.

func okKText(runtime, text) {
    let n = len(text)
    let handle = okKAllocate(runtime, 32 + n)
    okKWrite(runtime, handle, 0, 5)
    okKWrite(runtime, handle, 8, n)
    okKWrite(runtime, handle, 16, 1)
    okKWrite(runtime, handle, 24, 1)
    let base = okKOffset(runtime, handle) + 32
    let i = 0
    while i < n {
        bufSetByte(runtime, base + i, charCode(text[i]))
        i += 1
    }
    emit handle
}

func okKTextEquals(runtime, handle, text) {
    okKRequire(runtime, handle, 5)
    let n = okKRead(runtime, handle, 8)
    if n != len(text) { emit 0 }
    let base = okKOffset(runtime, handle) + 32
    let i = 0
    while i < n {
        if bufGetByte(runtime, base + i) != charCode(text[i]) { emit 0 }
        i += 1
    }
    emit 1
}

func _okKTextEqualsTrimColon(runtime, handle, textWithColon) {
    okKRequire(runtime, handle, 5)
    let m = len(textWithColon)
    if m < 2 { emit 0 }
    if charCode(textWithColon[m - 1]) != 58 { emit 0 }
    let n = okKRead(runtime, handle, 8)
    if n != m - 1 { emit 0 }
    let base = okKOffset(runtime, handle) + 32
    let i = 0
    while i < n {
        if bufGetByte(runtime, base + i) != charCode(textWithColon[i]) { emit 0 }
        i += 1
    }
    emit 1
}

func okKTextValue(runtime, handle) {
    okKRequire(runtime, handle, 5)
    let n = okKRead(runtime, handle, 8)
    let base = okKOffset(runtime, handle) + 32
    let text = ""
    let i = 0
    while i < n {
        text = text + fromCharCode(bufGetByte(runtime, base + i))
        i += 1
    }
    emit text
}

func okKRetainText(runtime, text) {
    okKRequire(runtime, text, 5)
    if okKRead(runtime, text, 24) != 1 { okKFail("text released") }
    let refs = okKRead(runtime, text, 16)
    if refs >= 1000000000 { okKFail("reference count overflow") }
    okKWrite(runtime, text, 16, refs + 1)
    emit text
}

func okKTextRefCount(runtime, text) {
    if okKLookup(runtime, text) == 0 { emit 0 }
    okKRequire(runtime, text, 5)
    emit okKRead(runtime, text, 16)
}

func doKReleaseText(runtime, text) {
    okKRequire(runtime, text, 5)
    if okKRead(runtime, text, 24) != 1 { okKFail("text released") }
    let refs = okKRead(runtime, text, 16) - 1
    okKWrite(runtime, text, 16, refs)
    if refs == 0 {
        okKWrite(runtime, text, 24, 0)
        doKFree(runtime, text)
    }
    emit refs
}

// --- Phase 6: Bounded Selector Interning & Sealed-Class Method Cache ------

func okKInternSelector(runtime, name) {
    okKValidateRuntime(runtime)
    if name == "" { okKFail("empty selector") }
    let cap = bufGetQwordAt(runtime, 0)
    let count = _okKMetaGet(runtime, 13)
    let i = 0
    while i < count {
        let sOff = cap + 6272 + i * 16
        let h = bufGetQwordAt(runtime, sOff)
        if h != 0 && okKLookup(runtime, h) != 0 && okKTextEquals(runtime, h, name) == 1 {
            emit h
        }
        i += 1
    }
    if count >= _okInternSlots() { okKFail("selector intern table full") }
    let handle = okKText(runtime, name)
    let sOff = cap + 6272 + count * 16
    bufSetQwordAt(runtime, sOff, handle)
    bufSetQwordAt(runtime, sOff + 8, len(name))
    _okKMetaSet(runtime, 13, count + 1)
    emit handle
}

func okKInternedSelectorCount(runtime) {
    okKValidateRuntime(runtime)
    emit _okKMetaGet(runtime, 13)
}

func _okKMethodCacheSlot(klass, name) {
    let n = len(name)
    let c0 = 0
    let c1 = 0
    if n > 0 { c0 = charCode(name[0]) }
    if n > 1 { c1 = charCode(name[n - 1]) }
    let h = ((klass / 16) * 31 + n * 17 + c0 * 13 + c1 * 7) % _okMcacheSlots()
    if h < 0 { h = 0 - h }
    emit h
}

func doKClearMethodCache(runtime) {
    let cap = bufGetQwordAt(runtime, 0)
    let i = 0
    while i < _okMcacheSlots() {
        let mOff = cap + 4224 + i * 32
        bufSetQwordAt(runtime, mOff, 0)
        bufSetQwordAt(runtime, mOff + 8, 0)
        bufSetQwordAt(runtime, mOff + 16, 0)
        bufSetQwordAt(runtime, mOff + 24, 0)
        i += 1
    }
    emit 0
}

// --- Classes, Methods, Protocols, Witnesses -------------------------------

func okKClass(runtime, name, parent) {
    if name == "" { okKFail("empty class name") }
    if parent != 0 {
        okKRequire(runtime, parent, 1)
        if okKRead(runtime, parent, 32) != 1 { okKFail("parent class not registered") }
    }
    let storedName = okKText(runtime, name)
    let handle = okKAllocate(runtime, 64)
    okKWrite(runtime, handle, 0, 1)
    okKWrite(runtime, handle, 8, parent)
    okKWrite(runtime, handle, 16, storedName)
    okKWrite(runtime, handle, 24, 0)
    okKWrite(runtime, handle, 32, 0)
    okKWrite(runtime, handle, 40, 0)
    okKWrite(runtime, handle, 48, 0)
    okKWrite(runtime, handle, 56, 0)
    emit handle
}

func okKClassName(runtime, klass) {
    okKRequire(runtime, klass, 1)
    emit okKTextValue(runtime, okKRead(runtime, klass, 16))
}

func okKOwnMethod(runtime, klass, name) {
    okKRequire(runtime, klass, 1)
    let method = okKRead(runtime, klass, 24)
    while method != 0 {
        if okKTextEquals(runtime, okKRead(runtime, method, 16), name) { emit method }
        method = okKRead(runtime, method, 8)
    }
    emit 0
}

func _okKOwnMethodTrimColon(runtime, klass, nameWithColon) {
    okKRequire(runtime, klass, 1)
    let method = okKRead(runtime, klass, 24)
    while method != 0 {
        if okKRead(runtime, method, 24) >= 1 && _okKTextEqualsTrimColon(runtime, okKRead(runtime, method, 16), nameWithColon) == 1 {
            emit method
        }
        method = okKRead(runtime, method, 8)
    }
    emit 0
}

func okKMethod(runtime, klass, name, arity, fnPtr) {
    okKRequire(runtime, klass, 1)
    if okKRead(runtime, klass, 32) != 0 { okKFail("class already registered") }
    if name == "" || fnPtr == 0 { okKFail("invalid method") }
    if arity < 0 || arity > 2 { okKFail("method arity out of range") }
    if okKOwnMethod(runtime, klass, name) != 0 { okKFail("duplicate method") }
    let inherited = okKFindMethod(runtime, okKRead(runtime, klass, 8), name)
    let firstClass = 0
    let secondClass = 0
    let resultClass = 0
    if inherited != 0 {
        firstClass = okKRead(runtime, inherited, 40)
        secondClass = okKRead(runtime, inherited, 48)
        resultClass = okKRead(runtime, inherited, 56)
        if firstClass != 0 || secondClass != 0 || resultClass != 0 {
            if arity != okKRead(runtime, inherited, 24) { okKFail("typed override argument count") }
        }
    }
    let storedName = okKText(runtime, name)
    let method = okKAllocate(runtime, 64)
    okKWrite(runtime, method, 0, 2)
    okKWrite(runtime, method, 8, okKRead(runtime, klass, 24))
    okKWrite(runtime, method, 16, storedName)
    okKWrite(runtime, method, 24, arity)
    okKWrite(runtime, method, 32, fnPtr)
    okKWrite(runtime, method, 40, firstClass)
    okKWrite(runtime, method, 48, secondClass)
    okKWrite(runtime, method, 56, resultClass)
    okKWrite(runtime, klass, 24, method)
    emit method
}

func okKObjectMethod(runtime, klass, name, arity, fnPtr, firstClass, secondClass, resultClass) {
    if arity < 1 && firstClass != 0 { okKFail("type for absent argument") }
    if arity < 2 && secondClass != 0 { okKFail("type for absent argument") }
    okKCheckSignatureType(runtime, firstClass)
    okKCheckSignatureType(runtime, secondClass)
    okKCheckSignatureType(runtime, resultClass)
    let method = okKMethod(runtime, klass, name, arity, fnPtr)
    let inherited = okKFindMethod(runtime, okKRead(runtime, klass, 8), name)
    if inherited != 0 {
        let oldFirst = okKRead(runtime, inherited, 40)
        let oldSecond = okKRead(runtime, inherited, 48)
        let oldResult = okKRead(runtime, inherited, 56)
        if oldFirst != 0 || oldSecond != 0 || oldResult != 0 {
            if oldFirst != firstClass || oldSecond != secondClass || oldResult != resultClass {
                okKFail("typed override signature")
            }
        }
    }
    okKWrite(runtime, method, 40, firstClass)
    okKWrite(runtime, method, 48, secondClass)
    okKWrite(runtime, method, 56, resultClass)
    emit method
}

func okKTypeInteger() { emit 0 - 1 }
func okKTypeText() { emit 0 - 2 }

func okKCheckSignatureType(runtime, expected) {
    if expected == 0 || expected == okKTypeInteger() || expected == okKTypeText() { emit expected }
    let offset = okKLookup(runtime, expected)
    if offset == 0 { okKFail("invalid method type") }
    let kind = okKRead(runtime, expected, 0)
    if kind != 1 && kind != 7 { okKFail("invalid method type") }
    emit expected
}

func okKTypedMethod(runtime, klass, name, arity, fnPtr, firstType, secondType, resultType) {
    emit okKObjectMethod(runtime, klass, name, arity, fnPtr, firstType, secondType, resultType)
}

func okKCheckObjectType(runtime, value, expected) {
    if expected == 0 { emit value }
    if expected == okKTypeInteger() {
        if value < (0 - 1000000000) || value > 1000000000 { okKFail("method integer type mismatch") }
        emit value
    }
    if expected == okKTypeText() {
        if okKLookup(runtime, value) == 0 || okKRead(runtime, value, 0) != 5 { okKFail("method text type mismatch") }
        emit value
    }
    let expectedKind = okKRead(runtime, expected, 0)
    if expectedKind == 1 {
        if okKIsA(runtime, value, expected) != 1 { okKFail("method object type mismatch") }
        emit value
    }
    if expectedKind == 7 {
        if okKLookup(runtime, value) == 0 || okKRead(runtime, value, 0) != 3 { okKFail("method protocol type mismatch") }
        if okKConforms(runtime, value, expected) != 1 { okKFail("method protocol type mismatch") }
        emit value
    }
    okKFail("invalid method type")
}

func okKBuildWitness(runtime, klass, protocol) {
    let count = okKSlotCount(runtime, protocol)
    let table = okKAllocate(runtime, 16 + count * 16)
    okKWrite(runtime, table, 0, 10)
    okKWrite(runtime, table, 8, count)
    let current = protocol
    while current != 0 {
        okKRequire(runtime, current, 7)
        let requirement = okKRead(runtime, current, 24)
        while requirement != 0 {
            let slot = okKRead(runtime, requirement, 32)
            let name = okKTextValue(runtime, okKRead(runtime, requirement, 16))
            let method = okKFindMethod(runtime, klass, name)
            if method == 0 { okKFail("protocol witness missing method: " + name) }
            okKWrite(runtime, table, 16 + (slot - 1) * 16, requirement)
            okKWrite(runtime, table, 24 + (slot - 1) * 16, okKRead(runtime, method, 32))
            requirement = okKRead(runtime, requirement, 8)
        }
        current = okKRead(runtime, current, 8)
    }
    emit table
}

func doKRegister(runtime, klass) {
    okKRequire(runtime, klass, 1)
    let current = klass
    while current != 0 {
        let declaration = okKRead(runtime, current, 48)
        while declaration != 0 {
            okKCheckProtocol(runtime, klass, okKRead(runtime, declaration, 16))
            declaration = okKRead(runtime, declaration, 8)
        }
        current = okKRead(runtime, current, 8)
    }
    let own = okKRead(runtime, klass, 48)
    while own != 0 {
        if okKRead(runtime, own, 24) == 0 {
            okKWrite(runtime, own, 24, okKBuildWitness(runtime, klass, okKRead(runtime, own, 16)))
        }
        own = okKRead(runtime, own, 8)
    }
    okKWrite(runtime, klass, 32, 1)
    emit klass
}

func okKProtocol(runtime, name, parent) {
    if name == "" { okKFail("empty protocol name") }
    if parent != 0 {
        okKRequire(runtime, parent, 7)
        if okKRead(runtime, parent, 32) != 1 { okKFail("parent protocol not registered") }
    }
    let storedName = okKText(runtime, name)
    let protocol = okKAllocate(runtime, 40)
    okKWrite(runtime, protocol, 0, 7)
    okKWrite(runtime, protocol, 8, parent)
    okKWrite(runtime, protocol, 16, storedName)
    okKWrite(runtime, protocol, 24, 0)
    okKWrite(runtime, protocol, 32, 0)
    emit protocol
}

func okKProtocolRequirement(runtime, protocol, name) {
    let current = protocol
    while current != 0 {
        okKRequire(runtime, current, 7)
        let requirement = okKRead(runtime, current, 24)
        while requirement != 0 {
            if okKTextEquals(runtime, okKRead(runtime, requirement, 16), name) { emit requirement }
            requirement = okKRead(runtime, requirement, 8)
        }
        current = okKRead(runtime, current, 8)
    }
    emit 0
}

func doKRequireMethod(runtime, protocol, name, arity, firstClass, secondClass, resultClass) {
    okKRequire(runtime, protocol, 7)
    if okKRead(runtime, protocol, 32) != 0 { okKFail("protocol already registered") }
    if name == "" { okKFail("empty requirement name") }
    if arity < 0 || arity > 2 { okKFail("method arity out of range") }
    if arity < 1 && firstClass != 0 { okKFail("type for absent argument") }
    if arity < 2 && secondClass != 0 { okKFail("type for absent argument") }
    okKCheckSignatureType(runtime, firstClass)
    okKCheckSignatureType(runtime, secondClass)
    okKCheckSignatureType(runtime, resultClass)
    if okKProtocolRequirement(runtime, protocol, name) != 0 { okKFail("duplicate requirement") }
    let storedName = okKText(runtime, name)
    let requirement = okKAllocate(runtime, 64)
    okKWrite(runtime, requirement, 0, 8)
    okKWrite(runtime, requirement, 8, okKRead(runtime, protocol, 24))
    okKWrite(runtime, requirement, 16, storedName)
    okKWrite(runtime, requirement, 24, arity)
    okKWrite(runtime, requirement, 32, 0)
    okKWrite(runtime, requirement, 40, firstClass)
    okKWrite(runtime, requirement, 48, secondClass)
    okKWrite(runtime, requirement, 56, resultClass)
    okKWrite(runtime, protocol, 24, requirement)
    emit protocol
}

func okKSlotCount(runtime, protocol) {
    okKRequire(runtime, protocol, 7)
    let count = 0
    let current = protocol
    while current != 0 {
        okKRequire(runtime, current, 7)
        let requirement = okKRead(runtime, current, 24)
        while requirement != 0 {
            if okKRead(runtime, requirement, 32) > count { count = okKRead(runtime, requirement, 32) }
            requirement = okKRead(runtime, requirement, 8)
        }
        current = okKRead(runtime, current, 8)
    }
    emit count
}

func doKRegisterProtocol(runtime, protocol) {
    okKRequire(runtime, protocol, 7)
    if okKRead(runtime, protocol, 32) != 0 { emit protocol }
    let parent = okKRead(runtime, protocol, 8)
    let total = 0
    let requirement = okKRead(runtime, protocol, 24)
    while requirement != 0 {
        total += 1
        requirement = okKRead(runtime, requirement, 8)
    }
    let slot = total
    if parent != 0 { slot = slot + okKSlotCount(runtime, parent) }
    requirement = okKRead(runtime, protocol, 24)
    while requirement != 0 {
        okKWrite(runtime, requirement, 32, slot)
        slot -= 1
        requirement = okKRead(runtime, requirement, 8)
    }
    okKWrite(runtime, protocol, 32, 1)
    emit protocol
}

func doKConform(runtime, klass, protocol) {
    okKRequire(runtime, klass, 1)
    okKRequire(runtime, protocol, 7)
    if okKRead(runtime, klass, 32) != 0 { okKFail("class already registered") }
    if okKRead(runtime, protocol, 32) != 1 { okKFail("protocol not registered") }
    let declaration = okKRead(runtime, klass, 48)
    while declaration != 0 {
        if okKRead(runtime, declaration, 16) == protocol { okKFail("duplicate conformance") }
        declaration = okKRead(runtime, declaration, 8)
    }
    declaration = okKAllocate(runtime, 32)
    okKWrite(runtime, declaration, 0, 9)
    okKWrite(runtime, declaration, 8, okKRead(runtime, klass, 48))
    okKWrite(runtime, declaration, 16, protocol)
    okKWrite(runtime, declaration, 24, 0)
    okKWrite(runtime, klass, 48, declaration)
    emit klass
}

func okKCheckProtocol(runtime, klass, protocol) {
    let current = protocol
    while current != 0 {
        let requirement = okKRead(runtime, current, 24)
        while requirement != 0 {
            let name = okKTextValue(runtime, okKRead(runtime, requirement, 16))
            let method = okKFindMethod(runtime, klass, name)
            if method == 0 { okKFail("protocol missing method: " + name) }
            if okKRead(runtime, method, 24) != okKRead(runtime, requirement, 24) { okKFail("protocol method arity: " + name) }
            if okKRead(runtime, method, 40) != okKRead(runtime, requirement, 40) ||
                okKRead(runtime, method, 48) != okKRead(runtime, requirement, 48) ||
                okKRead(runtime, method, 56) != okKRead(runtime, requirement, 56) {
                okKFail("protocol method signature: " + name)
            }
            requirement = okKRead(runtime, requirement, 8)
        }
        current = okKRead(runtime, current, 8)
    }
    emit klass
}

func okKProtocolIsAncestor(runtime, protocol, expected) {
    okKRequire(runtime, protocol, 7)
    let current = protocol
    while current != 0 {
        if current == expected { emit 1 }
        current = okKRead(runtime, current, 8)
    }
    emit 0
}

func okKConforms(runtime, object, protocol) {
    okKRequire(runtime, protocol, 7)
    if okKRead(runtime, protocol, 32) != 1 { okKFail("protocol not registered") }
    let klass = okKObjectClass(runtime, object)
    while klass != 0 {
        let declaration = okKRead(runtime, klass, 48)
        while declaration != 0 {
            if okKProtocolIsAncestor(runtime, okKRead(runtime, declaration, 16), protocol) == 1 { emit 1 }
            declaration = okKRead(runtime, declaration, 8)
        }
        klass = okKRead(runtime, klass, 8)
    }
    emit 0
}

func doKCleanup(runtime, klass, fnPtr) {
    okKRequire(runtime, klass, 1)
    if okKRead(runtime, klass, 32) != 0 { okKFail("class already registered") }
    if fnPtr == 0 { okKFail("invalid cleanup callback") }
    if okKRead(runtime, klass, 40) != 0 { okKFail("cleanup already registered") }
    okKWrite(runtime, klass, 40, fnPtr)
    emit klass
}

func okKNew(runtime, klass) {
    okKRequire(runtime, klass, 1)
    if okKRead(runtime, klass, 32) != 1 { okKFail("class not registered") }
    let object = okKAllocate(runtime, 48)
    okKWrite(runtime, object, 0, 3)
    okKWrite(runtime, object, 8, klass)
    okKWrite(runtime, object, 16, 1)
    okKWrite(runtime, object, 24, 0)
    okKWrite(runtime, object, 32, 1)
    okKWrite(runtime, object, 40, 0)
    _okKMetaInc(runtime, 4, 1)
    emit object
}

func okKAlive(runtime, object) {
    okKRequire(runtime, object, 3)
    if okKRead(runtime, object, 32) == 0 { okKFail("object released") }
    emit object
}

func okKWritable(runtime, object) {
    okKAlive(runtime, object)
    if okKRead(runtime, object, 32) != 1 { okKFail("object releasing") }
    emit object
}

func okKObjectClass(runtime, object) {
    okKAlive(runtime, object)
    emit okKRead(runtime, object, 8)
}

func okKIsA(runtime, object, klass) {
    okKRequire(runtime, klass, 1)
    let current = okKObjectClass(runtime, object)
    while current != 0 {
        if current == klass { emit 1 }
        current = okKRead(runtime, current, 8)
    }
    emit 0
}

func okKFindMethod(runtime, klass, name) {
    if klass == 0 { emit 0 }
    okKRequire(runtime, klass, 1)
    let sealed = okKRead(runtime, klass, 32)
    let cap = bufGetQwordAt(runtime, 0)
    let slot = _okKMethodCacheSlot(klass, name)
    let mOff = cap + 4224 + slot * 32
    if sealed == 1 && bufGetQwordAt(runtime, mOff) == klass {
        let cachedMethod = bufGetQwordAt(runtime, mOff + 8)
        let cachedText = bufGetQwordAt(runtime, mOff + 16)
        let trimMode = bufGetQwordAt(runtime, mOff + 24)
        if cachedMethod != 0 && okKLookup(runtime, cachedMethod) != 0 {
            if trimMode == 0 && okKTextEquals(runtime, cachedText, name) == 1 {
                _okKMetaInc(runtime, 9, 1)
                emit cachedMethod
            }
            if trimMode == 1 && _okKTextEqualsTrimColon(runtime, cachedText, name) == 1 {
                _okKMetaInc(runtime, 9, 1)
                emit cachedMethod
            }
        }
    }
    _okKMetaInc(runtime, 10, 1)
    let current = klass
    while current != 0 {
        let method = okKOwnMethod(runtime, current, name)
        if method != 0 {
            if sealed == 1 {
                bufSetQwordAt(runtime, mOff, klass)
                bufSetQwordAt(runtime, mOff + 8, method)
                bufSetQwordAt(runtime, mOff + 16, okKRead(runtime, method, 16))
                bufSetQwordAt(runtime, mOff + 24, 0)
            }
            emit method
        }
        current = okKRead(runtime, current, 8)
    }
    let m = len(name)
    if m > 1 && charCode(name[m - 1]) == 58 {
        current = klass
        while current != 0 {
            let trimmed = _okKOwnMethodTrimColon(runtime, current, name)
            if trimmed != 0 {
                if sealed == 1 {
                    bufSetQwordAt(runtime, mOff, klass)
                    bufSetQwordAt(runtime, mOff + 8, trimmed)
                    bufSetQwordAt(runtime, mOff + 16, okKRead(runtime, trimmed, 16))
                    bufSetQwordAt(runtime, mOff + 24, 1)
                }
                emit trimmed
            }
            current = okKRead(runtime, current, 8)
        }
    }
    emit 0
}

func okKResponds(runtime, object, name) {
    emit okKFindMethod(runtime, okKObjectClass(runtime, object), name) != 0
}

func okKInvoke(runtime, object, klass, name, arity, a, b) {
    okKAlive(runtime, object)
    let method = okKFindMethod(runtime, klass, name)
    if method == 0 { okKFail("unknown method: " + name) }
    if okKRead(runtime, method, 24) != arity { okKFail("method argument count: " + name) }
    if arity > 0 { okKCheckObjectType(runtime, a, okKRead(runtime, method, 40)) }
    if arity > 1 { okKCheckObjectType(runtime, b, okKRead(runtime, method, 48)) }
    let fnPtr = okKRead(runtime, method, 32)
    let result = 0
    if arity == 0 { result = callPtr(fnPtr, runtime, object) }
    else if arity == 1 { result = callPtr(fnPtr, runtime, object, a) }
    else { result = callPtr(fnPtr, runtime, object, a, b) }
    emit okKCheckObjectType(runtime, result, okKRead(runtime, method, 56))
}

func okKSend(runtime, object, name) {
    emit okKInvoke(runtime, object, okKObjectClass(runtime, object), name, 0, 0, 0)
}
func okKSend1(runtime, object, name, a) {
    emit okKInvoke(runtime, object, okKObjectClass(runtime, object), name, 1, a, 0)
}
func okKSend2(runtime, object, name, a, b) {
    emit okKInvoke(runtime, object, okKObjectClass(runtime, object), name, 2, a, b)
}
func okKSuper(runtime, object, definingClass, name) {
    if okKIsA(runtime, object, definingClass) != 1 { okKFail("super class not in object ancestry") }
    let parent = okKRead(runtime, definingClass, 8)
    emit okKInvoke(runtime, object, parent, name, 0, 0, 0)
}
func okKSuper1(runtime, object, definingClass, name, a) {
    if okKIsA(runtime, object, definingClass) != 1 { okKFail("super class not in object ancestry") }
    let parent = okKRead(runtime, definingClass, 8)
    emit okKInvoke(runtime, object, parent, name, 1, a, 0)
}
func okKSuper2(runtime, object, definingClass, name, a, b) {
    if okKIsA(runtime, object, definingClass) != 1 { okKFail("super class not in object ancestry") }
    let parent = okKRead(runtime, definingClass, 8)
    emit okKInvoke(runtime, object, parent, name, 2, a, b)
}

// --- Phase 2: Safe Platform Attachments -----------------------------------

func okKResourceView()    { emit 1 }
func okKResourceWindow()  { emit 2 }
func okKResourceSession() { emit 3 }
func okKResourceSurface() { emit 4 }
func okKResourceControl() { emit 5 }
func okKResourceMenu()    { emit 6 }
func okKResourceCustom()  { emit 7 }

func okKAttachmentBorrowed() { emit 0 }
func okKAttachmentOwned()    { emit 1 }

func _okKStoreRegistryRef(regId, registry) {
    if regId == 1 { objkReg1 = registry }
    else if regId == 2 { objkReg2 = registry }
    else if regId == 3 { objkReg3 = registry }
    else if regId == 4 { objkReg4 = registry }
    else if regId == 5 { objkReg5 = registry }
    else if regId == 6 { objkReg6 = registry }
    else if regId == 7 { objkReg7 = registry }
    else if regId == 8 { objkReg8 = registry }
    emit 0
}

func _okKLookupRegistryById(regId) {
    if regId == 1 { emit objkReg1 }
    if regId == 2 { emit objkReg2 }
    if regId == 3 { emit objkReg3 }
    if regId == 4 { emit objkReg4 }
    if regId == 5 { emit objkReg5 }
    if regId == 6 { emit objkReg6 }
    if regId == 7 { emit objkReg7 }
    if regId == 8 { emit objkReg8 }
    emit 0
}

func okKAttachmentRegistry(maxSlots) {
    if maxSlots < 1 || maxSlots > 512 { okKFail("attachment registry capacity out of range") }
    let regId = objkNextRegistryId
    if regId < 1 { regId = 1 }
    if regId > 999 { okKFail("attachment registry ID exhausted") }
    objkNextRegistryId = regId + 1
    let registry = bufNew(64 + maxSlots * 64)
    bufSetQwordAt(registry, 0, _okAttrMagic())
    bufSetQwordAt(registry, 8, regId)
    bufSetQwordAt(registry, 16, maxSlots)
    bufSetQwordAt(registry, 24, 0)
    bufSetQwordAt(registry, 32, 0)
    bufSetQwordAt(registry, 40, 0)
    bufSetQwordAt(registry, 48, 0)
    bufSetQwordAt(registry, 56, 0)
    let s = 1
    while s <= maxSlots {
        let sOff = 64 + (s - 1) * 64
        bufSetQwordAt(registry, sOff, 0)
        bufSetQwordAt(registry, sOff + 16, 1)
        s += 1
    }
    _okKStoreRegistryRef((regId - 1) % 8 + 1, registry)
    emit registry
}

func okKValidateRegistry(registry) {
    if registry == 0 { okKFail("invalid attachment registry") }
    if bufGetQwordAt(registry, 0) != _okAttrMagic() { okKFail("invalid attachment registry") }
    emit registry
}

func okKBindRegistry(runtime, registry) {
    okKValidateRuntime(runtime)
    okKValidateRegistry(registry)
    _okKMetaSet(runtime, 11, registry)
    emit registry
}

func okKBoundRegistry(runtime) {
    okKValidateRuntime(runtime)
    emit _okKMetaGet(runtime, 11)
}

func doKRegistrySetScratchRange(registry, scratchBase, scratchLimit) {
    okKValidateRegistry(registry)
    bufSetQwordAt(registry, 48, scratchBase)
    bufSetQwordAt(registry, 56, scratchLimit)
    emit registry
}

func okKRegistryId(registry) {
    okKValidateRegistry(registry)
    emit bufGetQwordAt(registry, 8)
}

func okKRegistryActiveCount(registry) {
    okKValidateRegistry(registry)
    emit bufGetQwordAt(registry, 24)
}

func okKRegistryDisposedCount(registry) {
    okKValidateRegistry(registry)
    emit bufGetQwordAt(registry, 40)
}

func okKRegisterAttachment(registry, kind, resourceId, policy, disposer, windowTag, isScratch) {
    okKValidateRegistry(registry)
    if bufGetQwordAt(registry, 32) != 0 { okKFail("attachment registry closed") }
    if kind < 1 || kind > 15 { okKFail("invalid attachment resource kind") }
    if policy != 0 && policy != 1 { okKFail("invalid attachment policy") }
    if isScratch != 0 { okKFail("cannot attach frame scratch resource") }
    let sBase = bufGetQwordAt(registry, 48)
    let sLimit = bufGetQwordAt(registry, 56)
    if sLimit > sBase && resourceId >= sBase && resourceId < sLimit {
        okKFail("cannot attach frame scratch resource")
    }
    let maxSlots = bufGetQwordAt(registry, 16)
    let slot = 1
    let found = 0
    while slot <= maxSlots {
        let sOff = 64 + (slot - 1) * 64
        if bufGetQwordAt(registry, sOff) == 0 {
            found = slot
            break
        }
        slot += 1
    }
    if found == 0 { okKFail("attachment registry full") }
    let sOff = 64 + (found - 1) * 64
    let gen = bufGetQwordAt(registry, sOff + 16)
    if gen < 1 { gen = 1 }
    if gen > 999 { okKFail("attachment slot generation exhausted") }
    bufSetQwordAt(registry, sOff, 1)
    bufSetQwordAt(registry, sOff + 8, kind)
    bufSetQwordAt(registry, sOff + 16, gen)
    bufSetQwordAt(registry, sOff + 24, policy)
    bufSetQwordAt(registry, sOff + 32, resourceId)
    bufSetQwordAt(registry, sOff + 40, disposer)
    bufSetQwordAt(registry, sOff + 48, 0)
    bufSetQwordAt(registry, sOff + 56, windowTag)
    bufSetQwordAt(registry, 24, bufGetQwordAt(registry, 24) + 1)
    let regId = bufGetQwordAt(registry, 8)
    emit regId * 1000000 + gen * 1000 + found
}

func okKAttachBorrowed(registry, kind, resourceId, windowTag) {
    emit okKRegisterAttachment(registry, kind, resourceId, 0, 0, windowTag, 0)
}

func okKAttachOwned(registry, kind, resourceId, disposer, windowTag) {
    emit okKRegisterAttachment(registry, kind, resourceId, 1, disposer, windowTag, 0)
}

func _okKAttachmentSlotOff(registry, token, allowClosing) {
    okKValidateRegistry(registry)
    if token <= 0 { emit 0 }
    let regId = token / 1000000
    let gen = (token / 1000) % 1000
    let slot = token % 1000
    if regId != bufGetQwordAt(registry, 8) { emit 0 - 1 }
    if slot < 1 || slot > bufGetQwordAt(registry, 16) { emit 0 - 2 }
    let sOff = 64 + (slot - 1) * 64
    let state = bufGetQwordAt(registry, sOff)
    let slotGen = bufGetQwordAt(registry, sOff + 16)
    if slotGen != gen { emit 0 }
    if state == 1 { emit sOff }
    if allowClosing == 1 && state == 2 { emit sOff }
    emit 0
}

func okKAttachmentAlive(registry, token) {
    if registry == 0 || token <= 0 { emit 0 }
    let sOff = _okKAttachmentSlotOff(registry, token, 0)
    if sOff > 0 { emit 1 }
    emit 0
}

func okKTryResolveAttachment(registry, token, expectedKind) {
    if registry == 0 || token <= 0 { emit 0 }
    let sOff = _okKAttachmentSlotOff(registry, token, 0)
    if sOff <= 0 { emit 0 }
    if expectedKind != 0 && bufGetQwordAt(registry, sOff + 8) != expectedKind { emit 0 }
    emit bufGetQwordAt(registry, sOff + 32)
}

func okKResolveAttachment(registry, token, expectedKind) {
    let sOff = _okKAttachmentSlotOff(registry, token, 0)
    if sOff == 0 - 1 { okKFail("attachment token from different registry") }
    if sOff == 0 - 2 { okKFail("attachment slot out of range") }
    if sOff <= 0 { okKFail("stale or detached attachment token") }
    if expectedKind != 0 && bufGetQwordAt(registry, sOff + 8) != expectedKind {
        okKFail("wrong attachment resource kind")
    }
    emit bufGetQwordAt(registry, sOff + 32)
}

func okKBorrowAttachment(registry, token, expectedKind) {
    let sOff = _okKAttachmentSlotOff(registry, token, 0)
    if sOff == 0 - 1 { okKFail("attachment token from different registry") }
    if sOff == 0 - 2 { okKFail("attachment slot out of range") }
    if sOff <= 0 { okKFail("stale or detached attachment token") }
    if expectedKind != 0 && bufGetQwordAt(registry, sOff + 8) != expectedKind {
        okKFail("wrong attachment resource kind")
    }
    bufSetQwordAt(registry, sOff + 48, bufGetQwordAt(registry, sOff + 48) + 1)
    emit bufGetQwordAt(registry, sOff + 32)
}

func _okKFinalizeAttachmentSlot(registry, sOff, token) {
    let policy = bufGetQwordAt(registry, sOff + 24)
    let resourceId = bufGetQwordAt(registry, sOff + 32)
    let disposer = bufGetQwordAt(registry, sOff + 40)
    let windowTag = bufGetQwordAt(registry, sOff + 56)
    let gen = bufGetQwordAt(registry, sOff + 16)
    bufSetQwordAt(registry, sOff, 0)
    bufSetQwordAt(registry, sOff + 16, gen + 1)
    bufSetQwordAt(registry, sOff + 24, 0)
    bufSetQwordAt(registry, sOff + 32, 0)
    bufSetQwordAt(registry, sOff + 40, 0)
    bufSetQwordAt(registry, sOff + 48, 0)
    bufSetQwordAt(registry, sOff + 56, 0)
    bufSetQwordAt(registry, 24, bufGetQwordAt(registry, 24) - 1)
    if policy == 1 {
        bufSetQwordAt(registry, 40, bufGetQwordAt(registry, 40) + 1)
        if disposer != 0 {
            callPtr(disposer, registry, token, resourceId, windowTag)
        }
    }
    emit 1
}

func doKReleaseAttachmentBorrow(registry, token) {
    let sOff = _okKAttachmentSlotOff(registry, token, 1)
    if sOff == 0 - 1 { okKFail("attachment token from different registry") }
    if sOff == 0 - 2 { okKFail("attachment slot out of range") }
    if sOff <= 0 { okKFail("stale or detached attachment token") }
    let borrows = bufGetQwordAt(registry, sOff + 48)
    if borrows <= 0 { okKFail("attachment borrow underflow") }
    borrows = borrows - 1
    bufSetQwordAt(registry, sOff + 48, borrows)
    if borrows == 0 && bufGetQwordAt(registry, sOff) == 2 {
        _okKFinalizeAttachmentSlot(registry, sOff, token)
    }
    emit borrows
}

func doKDetachAttachment(registry, token) {
    let sOff = _okKAttachmentSlotOff(registry, token, 1)
    if sOff == 0 - 1 { okKFail("attachment token from different registry") }
    if sOff == 0 - 2 { okKFail("attachment slot out of range") }
    if sOff <= 0 { emit 0 }
    let state = bufGetQwordAt(registry, sOff)
    if state == 2 { emit 0 }
    if bufGetQwordAt(registry, sOff + 48) > 0 {
        bufSetQwordAt(registry, sOff, 2)
        emit 1
    }
    emit _okKFinalizeAttachmentSlot(registry, sOff, token)
}

func doKInvalidateWindowAttachments(registry, windowTag) {
    okKValidateRegistry(registry)
    let maxSlots = bufGetQwordAt(registry, 16)
    let regId = bufGetQwordAt(registry, 8)
    let count = 0
    let slot = 1
    while slot <= maxSlots {
        let sOff = 64 + (slot - 1) * 64
        if bufGetQwordAt(registry, sOff) == 1 && bufGetQwordAt(registry, sOff + 56) == windowTag {
            let gen = bufGetQwordAt(registry, sOff + 16)
            let token = regId * 1000000 + gen * 1000 + slot
            doKDetachAttachment(registry, token)
            count += 1
        }
        slot += 1
    }
    emit count
}

func doKCloseAttachmentRegistry(registry) {
    okKValidateRegistry(registry)
    bufSetQwordAt(registry, 32, 1)
    let maxSlots = bufGetQwordAt(registry, 16)
    let regId = bufGetQwordAt(registry, 8)
    let slot = 1
    while slot <= maxSlots {
        let sOff = 64 + (slot - 1) * 64
        if bufGetQwordAt(registry, sOff) == 1 {
            let gen = bufGetQwordAt(registry, sOff + 16)
            let token = regId * 1000000 + gen * 1000 + slot
            doKDetachAttachment(registry, token)
        }
        slot += 1
    }
    emit 0
}

func _okKRegistryForToken(runtime, token) {
    if token <= 0 { emit 0 }
    let bound = _okKMetaGet(runtime, 11)
    let regId = token / 1000000
    if bound != 0 && bufGetQwordAt(bound, 0) == _okAttrMagic() && bufGetQwordAt(bound, 8) == regId {
        emit bound
    }
    let reg = _okKLookupRegistryById((regId - 1) % 8 + 1)
    if reg != 0 && bufGetQwordAt(reg, 0) == _okAttrMagic() && bufGetQwordAt(reg, 8) == regId {
        emit reg
    }
    emit 0
}

// --- Fields & Ownership Policies (0..4) -----------------------------------

func okKField(runtime, object, name) {
    okKAlive(runtime, object)
    let field = okKRead(runtime, object, 24)
    while field != 0 {
        if okKTextEquals(runtime, okKRead(runtime, field, 16), name) { emit field }
        field = okKRead(runtime, field, 8)
    }
    emit 0
}

func okKWriteField(runtime, object, name, value, policy) {
    okKWritable(runtime, object)
    if (policy == 1 || policy == 2) && value != 0 { okKWritable(runtime, value) }
    if policy == 3 && value != 0 { okKRequire(runtime, value, 5) }
    let field = okKField(runtime, object, name)
    let previous = 0
    let previousPolicy = 0
    if field != 0 { previous = okKRead(runtime, field, 24) }
    if field != 0 { previousPolicy = okKRead(runtime, field, 32) }
    if field != 0 && previousPolicy == 1 {
        if policy != 1 { okKFail("owned field needs doKOwn") }
        previous = okKRead(runtime, field, 24)
    }
    if field != 0 && previousPolicy == 2 && policy != 2 {
        okKFail("weak field needs doKWeak")
    }
    if field != 0 && previousPolicy == 3 {
        if policy != 3 { okKFail("text field needs doKText") }
        previous = okKRead(runtime, field, 24)
    }
    if field != 0 && previousPolicy == 4 {
        if policy != 4 { okKFail("attachment field needs doKAttach") }
        previous = okKRead(runtime, field, 24)
    }
    if field != 0 && previousPolicy == 0 && policy == 4 {
        okKFail("attachment field needs doKAttach")
    }
    if field == 0 {
        let storedName = okKText(runtime, name)
        field = okKAllocate(runtime, 40)
        okKWrite(runtime, field, 0, 4)
        okKWrite(runtime, field, 8, okKRead(runtime, object, 24))
        okKWrite(runtime, field, 16, storedName)
        okKWrite(runtime, object, 24, field)
    }
    // Retain before replacement so assigning the same child cannot destroy it.
    if policy == 1 && value != 0 { okKRetain(runtime, value) }
    if policy == 3 && value != 0 { okKRetainText(runtime, value) }
    okKWrite(runtime, field, 24, value)
    okKWrite(runtime, field, 32, policy)
    let notifying = okKHasFieldObservers(runtime, object)
    if notifying == 1 {
        okKRetain(runtime, object)
        if policy == 1 && value != 0 { okKRetain(runtime, value) }
        if policy == 3 && value != 0 { okKRetainText(runtime, value) }
        okKFireFieldObservers(runtime, object, name, previous, value)
        if policy == 1 && value != 0 { doKRelease(runtime, value) }
        if policy == 3 && value != 0 { doKReleaseText(runtime, value) }
    }
    if previous != 0 && previousPolicy == 1 { doKRelease(runtime, previous) }
    if previous != 0 && previousPolicy == 3 { doKReleaseText(runtime, previous) }
    if previous != 0 && previousPolicy == 4 && previous != value {
        let prevReg = _okKRegistryForToken(runtime, previous)
        if prevReg != 0 { doKDetachAttachment(prevReg, previous) }
    }
    if notifying == 1 { doKRelease(runtime, object) }
    emit value
}

func doKSet(runtime, object, name, value) {
    // Store integer values/arena handles only, never external heap pointers.
    if value < (0 - 1000000000) || value > 1000000000 { okKFail("field needs integer or arena handle") }
    emit okKWriteField(runtime, object, name, value, 0)
}

func doKOwn(runtime, object, name, child) {
    emit okKWriteField(runtime, object, name, child, 1)
}

func doKWeak(runtime, object, name, target) {
    emit okKWriteField(runtime, object, name, target, 2)
}

func doKText(runtime, object, name, text) {
    emit okKWriteField(runtime, object, name, text, 3)
}

func doKAttach(runtime, object, name, registry, token) {
    okKValidateRegistry(registry)
    if _okKMetaGet(runtime, 11) == 0 {
        _okKMetaSet(runtime, 11, registry)
    }
    if token != 0 {
        okKResolveAttachment(registry, token, 0)
    }
    emit okKWriteField(runtime, object, name, token, 4)
}

func okKHas(runtime, object, name) { emit okKField(runtime, object, name) != 0 }
func okKGet(runtime, object, name) {
    let field = okKField(runtime, object, name)
    if field == 0 { okKFail("unknown field: " + name) }
    let value = okKRead(runtime, field, 24)
    let policy = okKRead(runtime, field, 32)
    if policy == 2 && value != 0 {
        if okKLookup(runtime, value) == 0 { emit 0 }
        if okKRead(runtime, value, 32) != 1 { emit 0 }
    }
    if policy == 4 && value != 0 {
        let reg = _okKRegistryForToken(runtime, value)
        if reg == 0 || okKAttachmentAlive(reg, value) != 1 { emit 0 }
    }
    emit value
}

func okKRetain(runtime, object) {
    okKWritable(runtime, object)
    let refs = okKRead(runtime, object, 16)
    if refs >= 1000000000 { okKFail("reference count overflow") }
    okKWrite(runtime, object, 16, refs + 1)
    emit object
}

func okKRefCount(runtime, object) {
    if okKLookup(runtime, object) == 0 { emit 0 }
    okKRequire(runtime, object, 3)
    emit okKRead(runtime, object, 16)
}

func doKRelease(runtime, object) {
    okKWritable(runtime, object)
    let refs = okKRead(runtime, object, 16) - 1
    okKWrite(runtime, object, 16, refs)
    if refs == 0 {
        // State 2 permits cleanup reads, but blocks resurrection and mutation.
        okKWrite(runtime, object, 32, 2)
        let klass = okKRead(runtime, object, 8)
        while klass != 0 {
            let cleanup = okKRead(runtime, klass, 40)
            if cleanup != 0 { callPtr(cleanup, runtime, object) }
            klass = okKRead(runtime, klass, 8)
        }
        let observer = okKRead(runtime, object, 40)
        while observer != 0 {
            let onext = okKRead(runtime, observer, 8)
            if okKRead(runtime, observer, 32) == 1 {
                okKWrite(runtime, observer, 32, 0)
                _okKMetaInc(runtime, 5, 0 - 1)
                let ctx = okKRead(runtime, observer, 48)
                let ctxPol = okKRead(runtime, observer, 56)
                okKWrite(runtime, observer, 48, 0)
                okKWrite(runtime, observer, 56, 0)
                if ctx != 0 && ctxPol == 1 && okKLookup(runtime, ctx) != 0 { doKRelease(runtime, ctx) }
                if ctx != 0 && ctxPol == 3 && okKLookup(runtime, ctx) != 0 { doKReleaseText(runtime, ctx) }
            }
            let nameText = okKRead(runtime, observer, 16)
            if nameText != 0 {
                okKWrite(runtime, observer, 16, 0)
                doKReleaseText(runtime, nameText)
            }
            doKFree(runtime, observer)
            observer = onext
        }
        okKWrite(runtime, object, 40, 0)
        let field = okKRead(runtime, object, 24)
        while field != 0 {
            let policy = okKRead(runtime, field, 32)
            if policy == 1 {
                let child = okKRead(runtime, field, 24)
                okKWrite(runtime, field, 24, 0)
                if child != 0 { doKRelease(runtime, child) }
            }
            if policy == 3 {
                let text = okKRead(runtime, field, 24)
                okKWrite(runtime, field, 24, 0)
                if text != 0 { doKReleaseText(runtime, text) }
            }
            if policy == 4 {
                let tok = okKRead(runtime, field, 24)
                okKWrite(runtime, field, 24, 0)
                if tok != 0 {
                    let reg = _okKRegistryForToken(runtime, tok)
                    if reg != 0 { doKDetachAttachment(reg, tok) }
                }
            }
            field = okKRead(runtime, field, 8)
        }
        // Child hooks can still read their releasing owner's entire field list.
        field = okKRead(runtime, object, 24)
        while field != 0 {
            let next = okKRead(runtime, field, 8)
            doKReleaseText(runtime, okKRead(runtime, field, 16))
            doKFree(runtime, field)
            field = next
        }
        okKWrite(runtime, object, 24, 0)
        _okKMetaInc(runtime, 4, 0 - 1)
        doKFree(runtime, object)
    }
    emit refs
}

// --- Witness tables -------------------------------------------------------

func okKWitness(runtime, object, protocol) {
    okKRequire(runtime, protocol, 7)
    if okKRead(runtime, protocol, 32) != 1 { okKFail("protocol not registered") }
    let klass = okKObjectClass(runtime, object)
    while klass != 0 {
        let declaration = okKRead(runtime, klass, 48)
        while declaration != 0 {
            if okKProtocolIsAncestor(runtime, okKRead(runtime, declaration, 16), protocol) == 1 {
                let table = okKRead(runtime, declaration, 24)
                if table == 0 { okKFail("witness table not built") }
                emit table
            }
            declaration = okKRead(runtime, declaration, 8)
        }
        klass = okKRead(runtime, klass, 8)
    }
    okKFail("object does not conform to protocol")
    emit 0
}

func okKWitnessCount(runtime, object, protocol) {
    okKWitness(runtime, object, protocol)
    emit okKSlotCount(runtime, protocol)
}

func okKWitnessSlot(runtime, object, protocol, slot) {
    let table = okKWitness(runtime, object, protocol)
    let count = okKSlotCount(runtime, protocol)
    if slot < 1 || slot > count { okKFail("witness slot out of range") }
    emit okKRead(runtime, table, 16 + (slot - 1) * 16)
}

func okKWitnessImplementation(runtime, object, protocol, slot) {
    let table = okKWitness(runtime, object, protocol)
    let count = okKSlotCount(runtime, protocol)
    if slot < 1 || slot > count { okKFail("witness slot out of range") }
    emit okKRead(runtime, table, 24 + (slot - 1) * 16)
}

func okKSlotRequirement(runtime, object, protocol, slot) {
    emit okKWitnessSlot(runtime, object, protocol, slot)
}

func okKSlotSend(runtime, object, protocol, slot) {
    let requirement = okKSlotRequirement(runtime, object, protocol, slot)
    if okKRead(runtime, requirement, 24) != 0 { okKFail("witness slot arity: " + toStr(slot)) }
    let name = okKTextValue(runtime, okKRead(runtime, requirement, 16))
    emit okKInvoke(runtime, object, okKObjectClass(runtime, object), name, 0, 0, 0)
}

func okKSlotSend1(runtime, object, protocol, slot, a) {
    let requirement = okKSlotRequirement(runtime, object, protocol, slot)
    if okKRead(runtime, requirement, 24) != 1 { okKFail("witness slot arity: " + toStr(slot)) }
    let name = okKTextValue(runtime, okKRead(runtime, requirement, 16))
    emit okKInvoke(runtime, object, okKObjectClass(runtime, object), name, 1, a, 0)
}

func okKSlotSend2(runtime, object, protocol, slot, a, b) {
    let requirement = okKSlotRequirement(runtime, object, protocol, slot)
    if okKRead(runtime, requirement, 24) != 2 { okKFail("witness slot arity: " + toStr(slot)) }
    let name = okKTextValue(runtime, okKRead(runtime, requirement, 16))
    emit okKInvoke(runtime, object, okKObjectClass(runtime, object), name, 2, a, b)
}

// --- Phase 3: Field Write Observers & Cancellable Subscriptions -----------
// Observer/subscription record (kind 11, 32 bytes for legacy or 64 bytes with
// cancellation metadata):
//   +0  kind (11)
//   +8  next
//   +16 name (owned arena text handle)
//   +24 fnPtr
//   +32 active (1 = active, 0 = cancelled)
//   +40 owner (object or class handle)
//   +48 context (integer or handle)
//   +56 contextPolicy (0 plain, 1 owned object, 3 owned text)

func _okKCreateSubscription(runtime, owner, isClass, field, fnPtr, context, contextPolicy) {
    if field == "" { okKFail("empty field") }
    if fnPtr == 0 { okKFail("invalid observer") }
    if contextPolicy == 1 && context != 0 { okKRetain(runtime, context) }
    if contextPolicy == 3 && context != 0 { okKRetainText(runtime, context) }
    let listOffset = 40
    if isClass == 1 { listOffset = 56 }
    let name = okKText(runtime, field)
    let node = okKAllocate(runtime, 64)
    okKWrite(runtime, node, 0, 11)
    okKWrite(runtime, node, 8, okKRead(runtime, owner, listOffset))
    okKWrite(runtime, node, 16, name)
    okKWrite(runtime, node, 24, fnPtr)
    okKWrite(runtime, node, 32, 1)
    okKWrite(runtime, node, 40, owner)
    okKWrite(runtime, node, 48, context)
    okKWrite(runtime, node, 56, contextPolicy)
    okKWrite(runtime, owner, listOffset, node)
    _okKMetaInc(runtime, 5, 1)
    emit node
}

func okKSubscribe(runtime, object, field, fnPtr, context) {
    okKWritable(runtime, object)
    emit _okKCreateSubscription(runtime, object, 0, field, fnPtr, context, 0)
}

func okKSubscribeOwnedContext(runtime, object, field, fnPtr, contextObject) {
    okKWritable(runtime, object)
    if contextObject != 0 { okKWritable(runtime, contextObject) }
    emit _okKCreateSubscription(runtime, object, 0, field, fnPtr, contextObject, 1)
}

func okKSubscribeClass(runtime, klass, field, fnPtr, context) {
    okKRequire(runtime, klass, 1)
    emit _okKCreateSubscription(runtime, klass, 1, field, fnPtr, context, 0)
}

func okKSubscriptionActive(runtime, subToken) {
    if subToken <= 0 || okKLookup(runtime, subToken) == 0 { emit 0 }
    if okKRead(runtime, subToken, 0) != 11 { emit 0 }
    emit okKRead(runtime, subToken, 32) == 1
}

func okKSubscriptionContext(runtime, subToken) {
    if okKSubscriptionActive(runtime, subToken) != 1 { okKFail("subscription not active") }
    emit okKRead(runtime, subToken, 48)
}

func doKCancelSubscription(runtime, subToken) {
    if subToken <= 0 || okKLookup(runtime, subToken) == 0 { emit 0 }
    okKRequire(runtime, subToken, 11)
    if okKRead(runtime, subToken, 32) != 1 { emit 0 }
    okKWrite(runtime, subToken, 32, 0)
    _okKMetaInc(runtime, 5, 0 - 1)
    let owner = okKRead(runtime, subToken, 40)
    let ctx = okKRead(runtime, subToken, 48)
    let ctxPol = okKRead(runtime, subToken, 56)
    okKWrite(runtime, subToken, 48, 0)
    okKWrite(runtime, subToken, 56, 0)
    if owner != 0 && okKLookup(runtime, owner) != 0 {
        let ownerKind = okKRead(runtime, owner, 0)
        let listOffset = 40
        if ownerKind == 1 { listOffset = 56 }
        let prev = 0
        let cur = okKRead(runtime, owner, listOffset)
        while cur != 0 {
            let next = okKRead(runtime, cur, 8)
            if cur == subToken {
                if prev == 0 { okKWrite(runtime, owner, listOffset, next) }
                else { okKWrite(runtime, prev, 8, next) }
                break
            }
            prev = cur
            cur = next
        }
    }
    let nameText = okKRead(runtime, subToken, 16)
    if nameText != 0 {
        okKWrite(runtime, subToken, 16, 0)
        doKReleaseText(runtime, nameText)
    }
    doKFree(runtime, subToken)
    if ctx != 0 && ctxPol == 1 && okKLookup(runtime, ctx) != 0 { doKRelease(runtime, ctx) }
    if ctx != 0 && ctxPol == 3 && okKLookup(runtime, ctx) != 0 { doKReleaseText(runtime, ctx) }
    emit 1
}

func doKObserve(runtime, object, field, fnPtr) {
    okKWritable(runtime, object)
    if field == "" { okKFail("empty field") }
    if fnPtr == 0 { okKFail("invalid observer") }
    let name = okKText(runtime, field)
    let node = okKAllocate(runtime, 64)
    okKWrite(runtime, node, 0, 11)
    okKWrite(runtime, node, 8, okKRead(runtime, object, 40))
    okKWrite(runtime, node, 16, name)
    okKWrite(runtime, node, 24, fnPtr)
    okKWrite(runtime, node, 32, 1)
    okKWrite(runtime, node, 40, object)
    okKWrite(runtime, node, 48, 0)
    okKWrite(runtime, node, 56, 0)
    okKWrite(runtime, object, 40, node)
    _okKMetaInc(runtime, 5, 1)
    emit object
}

func okBind(runtime, object, field, fnPtr) {
    emit doKObserve(runtime, object, field, fnPtr)
}

func doKClassObserve(runtime, klass, field, fnPtr) {
    okKRequire(runtime, klass, 1)
    if field == "" { okKFail("empty field") }
    if fnPtr == 0 { okKFail("invalid observer") }
    let name = okKText(runtime, field)
    let node = okKAllocate(runtime, 64)
    okKWrite(runtime, node, 0, 11)
    okKWrite(runtime, node, 8, okKRead(runtime, klass, 56))
    okKWrite(runtime, node, 16, name)
    okKWrite(runtime, node, 24, fnPtr)
    okKWrite(runtime, node, 32, 1)
    okKWrite(runtime, node, 40, klass)
    okKWrite(runtime, node, 48, 0)
    okKWrite(runtime, node, 56, 0)
    okKWrite(runtime, klass, 56, node)
    _okKMetaInc(runtime, 5, 1)
    emit klass
}

func okKHasFieldObservers(runtime, object) {
    if okKRead(runtime, object, 40) != 0 { emit 1 }
    let klass = okKRead(runtime, object, 8)
    while klass != 0 {
        if okKRead(runtime, klass, 56) != 0 { emit 1 }
        klass = okKRead(runtime, klass, 8)
    }
    emit 0
}

func okKFireObserver(runtime, node, object, field, oldValue, newValue) {
    if okKLookup(runtime, node) == 0 { emit 0 }
    if okKRead(runtime, node, 0) != 11 || okKRead(runtime, node, 32) != 1 { emit 0 }
    let name = okKRead(runtime, node, 16)
    if name != 0 && okKTextEquals(runtime, name, field) == 1 {
        let fnPtr = okKRead(runtime, node, 24)
        okKRetainText(runtime, name)
        callPtr(fnPtr, runtime, object, name, oldValue, newValue)
        doKReleaseText(runtime, name)
    }
    emit 0
}

func okKFireFieldObservers(runtime, object, field, oldValue, newValue) {
    // Snapshot active matching subscriptions first so adding or cancelling
    // subscriptions during notification cannot corrupt traversal.
    let total = 0
    let node = okKRead(runtime, object, 40)
    while node != 0 {
        total += 1
        node = okKRead(runtime, node, 8)
    }
    let klass = okKRead(runtime, object, 8)
    while klass != 0 {
        let cnode = okKRead(runtime, klass, 56)
        while cnode != 0 {
            total += 1
            cnode = okKRead(runtime, cnode, 8)
        }
        klass = okKRead(runtime, klass, 8)
    }
    if total == 0 { emit 0 }
    let snap = bufNew(total * 8)
    let count = 0
    node = okKRead(runtime, object, 40)
    while node != 0 {
        if okKRead(runtime, node, 32) == 1 {
            bufSetQwordAt(snap, count * 8, node)
            count += 1
        }
        node = okKRead(runtime, node, 8)
    }
    klass = okKRead(runtime, object, 8)
    while klass != 0 {
        let cnode = okKRead(runtime, klass, 56)
        while cnode != 0 {
            if okKRead(runtime, cnode, 32) == 1 {
                bufSetQwordAt(snap, count * 8, cnode)
                count += 1
            }
            cnode = okKRead(runtime, cnode, 8)
        }
        klass = okKRead(runtime, klass, 8)
    }
    let i = 0
    while i < count {
        let sub = bufGetQwordAt(snap, i * 8)
        okKFireObserver(runtime, sub, object, field, oldValue, newValue)
        i += 1
    }
    emit 0
}

// --- Phase 3: Target/Action Connections -----------------------------------
// Connection record (kind 13, 64 bytes):
//   +0  kind (13)
//   +8  next (in runtime metadata slot 12)
//   +16 target (weak object handle)
//   +24 selectorText (owned arena text handle)
//   +32 arity (0..2)
//   +40 registry (attachment registry or 0)
//   +48 sourceToken (attachment token or window tag)
//   +56 active (1 = connected, 0 = disconnected)

func okKConnectAction(runtime, target, selector, arity, registry, sourceToken) {
    okKWritable(runtime, target)
    if selector == "" { okKFail("empty action selector") }
    if arity < 0 || arity > 2 { okKFail("action arity out of range") }
    let method = okKFindMethod(runtime, okKObjectClass(runtime, target), selector)
    if method == 0 { okKFail("action target missing method: " + selector) }
    if okKRead(runtime, method, 24) != arity { okKFail("action method arity mismatch: " + selector) }
    if registry != 0 {
        okKValidateRegistry(registry)
        if sourceToken != 0 && okKAttachmentAlive(registry, sourceToken) != 1 {
            okKFail("inactive action source attachment")
        }
    }
    let selText = okKText(runtime, selector)
    let conn = okKAllocate(runtime, 64)
    okKWrite(runtime, conn, 0, 13)
    okKWrite(runtime, conn, 8, _okKMetaGet(runtime, 12))
    okKWrite(runtime, conn, 16, target)
    okKWrite(runtime, conn, 24, selText)
    okKWrite(runtime, conn, 32, arity)
    okKWrite(runtime, conn, 40, registry)
    okKWrite(runtime, conn, 48, sourceToken)
    okKWrite(runtime, conn, 56, 1)
    _okKMetaSet(runtime, 12, conn)
    _okKMetaInc(runtime, 6, 1)
    emit conn
}

func okKActionActive(runtime, conn) {
    if conn <= 0 || okKLookup(runtime, conn) == 0 { emit 0 }
    if okKRead(runtime, conn, 0) != 13 { emit 0 }
    if okKRead(runtime, conn, 56) != 1 { emit 0 }
    let target = okKRead(runtime, conn, 16)
    if target == 0 || okKLookup(runtime, target) == 0 { emit 0 }
    if okKRead(runtime, target, 32) != 1 { emit 0 }
    let reg = okKRead(runtime, conn, 40)
    let srcTok = okKRead(runtime, conn, 48)
    if reg != 0 && srcTok != 0 {
        if okKAttachmentAlive(reg, srcTok) != 1 { emit 0 }
    }
    emit 1
}

func doKDisconnectAction(runtime, conn) {
    if conn <= 0 || okKLookup(runtime, conn) == 0 { emit 0 }
    okKRequire(runtime, conn, 13)
    if okKRead(runtime, conn, 56) != 1 { emit 0 }
    okKWrite(runtime, conn, 56, 0)
    _okKMetaInc(runtime, 6, 0 - 1)
    let prev = 0
    let cur = _okKMetaGet(runtime, 12)
    while cur != 0 {
        let next = okKRead(runtime, cur, 8)
        if cur == conn {
            if prev == 0 { _okKMetaSet(runtime, 12, next) }
            else { okKWrite(runtime, prev, 8, next) }
            break
        }
        prev = cur
        cur = next
    }
    let selText = okKRead(runtime, conn, 24)
    if selText != 0 {
        okKWrite(runtime, conn, 24, 0)
        doKReleaseText(runtime, selText)
    }
    doKFree(runtime, conn)
    emit 1
}

func doKDisconnectSourceActions(runtime, registry, sourceToken) {
    okKValidateRuntime(runtime)
    let count = 0
    let cur = _okKMetaGet(runtime, 12)
    while cur != 0 {
        let next = okKRead(runtime, cur, 8)
        if okKRead(runtime, cur, 40) == registry && okKRead(runtime, cur, 48) == sourceToken {
            doKDisconnectAction(runtime, cur)
            count += 1
        }
        cur = next
    }
    emit count
}

func doKDisconnectWindowActions(runtime, registry, windowTag) {
    okKValidateRuntime(runtime)
    let count = 0
    let cur = _okKMetaGet(runtime, 12)
    while cur != 0 {
        let next = okKRead(runtime, cur, 8)
        let reg = okKRead(runtime, cur, 40)
        let tok = okKRead(runtime, cur, 48)
        let isMatch = 0
        if registry == 0 && reg == 0 && tok == windowTag {
            isMatch = 1
        } else if reg == registry && reg != 0 && tok > 0 {
            let sOff = _okKAttachmentSlotOff(reg, tok, 1)
            if sOff <= 0 { isMatch = 1 }
            else if bufGetQwordAt(reg, sOff + 56) == windowTag { isMatch = 1 }
        }
        if isMatch == 1 {
            doKDisconnectAction(runtime, cur)
            count += 1
        }
        cur = next
    }
    emit count
}

func okKDispatchAction(runtime, conn, sender, eventArg) {
    if conn <= 0 || okKLookup(runtime, conn) == 0 { emit 0 }
    okKRequire(runtime, conn, 13)
    if okKActionActive(runtime, conn) != 1 {
        if okKRead(runtime, conn, 56) == 1 {
            doKDisconnectAction(runtime, conn)
        }
        emit 0
    }
    let target = okKRead(runtime, conn, 16)
    let selText = okKRead(runtime, conn, 24)
    let arity = okKRead(runtime, conn, 32)
    let reg = okKRead(runtime, conn, 40)
    let srcTok = okKRead(runtime, conn, 48)
    okKRetain(runtime, target)
    okKRetainText(runtime, selText)
    if reg != 0 && srcTok != 0 {
        okKBorrowAttachment(reg, srcTok, 0)
    }
    let pinSender = 0
    if arity >= 1 && sender >= 24 && sender < bufGetQwordAt(runtime, 16) && sender % 16 == 8 {
        if okKLookup(runtime, sender) != 0 && okKRead(runtime, sender, 0) == 3 && okKRead(runtime, sender, 32) == 1 {
            okKRetain(runtime, sender)
            pinSender = 1
        }
    }
    let pinEvent = 0
    if arity >= 2 && eventArg >= 24 && eventArg < bufGetQwordAt(runtime, 16) && eventArg % 16 == 8 {
        if okKLookup(runtime, eventArg) != 0 && okKRead(runtime, eventArg, 0) == 3 && okKRead(runtime, eventArg, 32) == 1 {
            okKRetain(runtime, eventArg)
            pinEvent = 1
        }
    }
    let sel = okKTextValue(runtime, selText)
    let result = 0
    if arity == 0 { result = okKSend(runtime, target, sel) }
    else if arity == 1 { result = okKSend1(runtime, target, sel, sender) }
    else { result = okKSend2(runtime, target, sel, sender, eventArg) }
    if pinEvent == 1 { doKRelease(runtime, eventArg) }
    if pinSender == 1 { doKRelease(runtime, sender) }
    if reg != 0 && srcTok != 0 {
        doKReleaseAttachmentBorrow(reg, srcTok)
    }
    doKReleaseText(runtime, selText)
    doKRelease(runtime, target)
    emit result
}

// ── Shared implicit runtime (milestone 1/2) ──────────────────────────────────
// The objective-k bracket syntax `[obj sel:args]` has no explicit runtime
// argument, so the lowering dispatches through one module-level arena.
// When `objk` declarations run `LOCAL __objkRuntime; PUSH 65536; CALL okKRuntime 1`,
// `okKRuntime` binds `objkSharedRuntime` if not yet set, so `__objkRuntime` and
// `objkRuntime()` resolve to the exact same arena. Platform sessions can also
// bind an explicit arena via `objkSetRuntime(runtime)` / `okKUseRuntime(runtime)`.

func objkRuntime() {
    if objkSharedRuntime == 0 {
        objkSharedRuntime = okKRuntime(1048576)
    }
    emit objkSharedRuntime
}

func objkSetRuntime(runtime) {
    okKValidateRuntime(runtime)
    objkSharedRuntime = runtime
    emit runtime
}

func okKUseRuntime(runtime) {
    emit objkSetRuntime(runtime)
}

// ── Shared-runtime send family ───────────────────────────────────────────────
// Arity-capped parallels of okKSend*/objkMethod so brackets work everywhere.
func okKInvoke3(runtime, object, klass, name, arity, a, b, c) {
    okKAlive(runtime, object)
    let method = okKFindMethod(runtime, klass, name)
    if method == 0 { okKFail("unknown method: " + name) }
    if arity != 3 || okKRead(runtime, method, 24) != arity { okKFail("method argument count: " + name) }
    let fnPtr = okKRead(runtime, method, 32)
    emit callPtr(fnPtr, runtime, object, a, b, c)
}
func okKInvoke4(runtime, object, klass, name, arity, a, b, c, d) {
    okKAlive(runtime, object)
    let method = okKFindMethod(runtime, klass, name)
    if method == 0 { okKFail("unknown method: " + name) }
    if arity != 4 || okKRead(runtime, method, 24) != arity { okKFail("method argument count: " + name) }
    let fnPtr = okKRead(runtime, method, 32)
    emit callPtr(fnPtr, runtime, object, a, b, c, d)
}
func okKInvoke5(runtime, object, klass, name, arity, a, b, c, d, e) {
    okKAlive(runtime, object)
    let method = okKFindMethod(runtime, klass, name)
    if method == 0 { okKFail("unknown method: " + name) }
    if arity != 5 || okKRead(runtime, method, 24) != arity { okKFail("method argument count: " + name) }
    let fnPtr = okKRead(runtime, method, 32)
    emit callPtr(fnPtr, runtime, object, a, b, c, d, e)
}
func okKInvoke6(runtime, object, klass, name, arity, a, b, c, d, e, f) {
    okKAlive(runtime, object)
    let method = okKFindMethod(runtime, klass, name)
    if method == 0 { okKFail("unknown method: " + name) }
    if arity != 6 || okKRead(runtime, method, 24) != arity { okKFail("method argument count: " + name) }
    let fnPtr = okKRead(runtime, method, 32)
    emit callPtr(fnPtr, runtime, object, a, b, c, d, e, f)
}
func okKSend3(runtime, object, name, a, b, c) {
    emit okKInvoke3(runtime, object, okKObjectClass(runtime, object), name, 3, a, b, c)
}
func okKSend4(runtime, object, name, a, b, c, d) {
    emit okKInvoke4(runtime, object, okKObjectClass(runtime, object), name, 4, a, b, c, d)
}
func okKSend5(runtime, object, name, a, b, c, d, e) {
    emit okKInvoke5(runtime, object, okKObjectClass(runtime, object), name, 5, a, b, c, d, e)
}
func okKSend6(runtime, object, name, a, b, c, d, e, f) {
    emit okKInvoke6(runtime, object, okKObjectClass(runtime, object), name, 6, a, b, c, d, e, f)
}

// Methods with arity 3..6 (okKMethod caps at 2 for backwards compatibility).
func objkMethod(runtime, klass, name, arity, fnPtr) {
    okKRequire(runtime, klass, 1)
    if okKRead(runtime, klass, 32) != 0 { okKFail("class already registered") }
    if name == "" || fnPtr == 0 { okKFail("invalid method") }
    if arity < 0 || arity > 6 { okKFail("method arity out of range") }
    if okKOwnMethod(runtime, klass, name) != 0 { okKFail("duplicate method") }
    let storedName = okKText(runtime, name)
    let method = okKAllocate(runtime, 64)
    okKWrite(runtime, method, 0, 2)
    okKWrite(runtime, method, 8, okKRead(runtime, klass, 24))
    okKWrite(runtime, method, 16, storedName)
    okKWrite(runtime, method, 24, arity)
    okKWrite(runtime, method, 32, fnPtr)
    okKWrite(runtime, method, 40, 0)
    okKWrite(runtime, method, 48, 0)
    okKWrite(runtime, method, 56, 0)
    okKWrite(runtime, klass, 24, method)
    emit method
}

// Shared-runtime bracket entry points used by the compiler lowering:
//   [obj sel:a b]  →  CALL objkMsgSend2 4
func objkMsgSend(object, name)                      { emit okKSend(objkRuntime(), object, name) }
func objkMsgSend1(object, name, a)                  { emit okKSend1(objkRuntime(), object, name, a) }
func objkMsgSend2(object, name, a, b)               { emit okKSend2(objkRuntime(), object, name, a, b) }
func objkMsgSend3(object, name, a, b, c)            { emit okKSend3(objkRuntime(), object, name, a, b, c) }
func objkMsgSend4(object, name, a, b, c, d)         { emit okKSend4(objkRuntime(), object, name, a, b, c, d) }
func objkMsgSend5(object, name, a, b, c, d, e)      { emit okKSend5(objkRuntime(), object, name, a, b, c, d, e) }
func objkMsgSend6(object, name, a, b, c, d, e, f)   { emit okKSend6(objkRuntime(), object, name, a, b, c, d, e, f) }

// Class-side allocation: [Foo alloc] → runtime lookup of the class handle,
// then instance allocation (objkRuntime registers classes at startup).
func objkAllocClass(name) {
    let rt = objkRuntime()
    let klass = objkClassNamed(rt, name)
    if klass == 0 { okKFail("unknown objective-k class: " + name) }
    emit okKNew(rt, klass)
}

// Find a registered/pending class by name by walking arena block headers.
// Handles are virtual (not memory offsets); read them from the block headers.
func objkClassNamed(runtime, name) {
    let used = bufGetQwordAt(runtime, 8)
    let cursor = 32
    while cursor < used {
        let size = bufGetQwordAt(runtime, cursor)
        let kind = bufGetQwordAt(runtime, cursor + 16)
        if kind == 1 {
            let handle = bufGetQwordAt(runtime, cursor + 8)
            if okKTextEquals(runtime, okKRead(runtime, handle, 16), name) { emit handle }
        }
        if size == 0 { emit 0 }
        cursor += size
    }
    emit 0
}

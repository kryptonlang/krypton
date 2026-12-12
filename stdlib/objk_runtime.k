// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see third_party/krypton/LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// Modified in libobjk to validate registered arity for three to six arguments.
// Handles are IDs, not interior pointers: the native GC scans roots, not graphs.

module objk_runtime

// Linux 2.4.6 shipped bufSetQwordAt/bufGetQwordAt as stubs (stores never land,
// reads return garbage). Current backends implement them, but libobjk keeps a
// byte-wise LE pack/unpack for compatibility with shipped KryptOS compilers.
// Handles and sizes stay far below 2^53.
func okKPutQ(b, off, v) {
    // Byte-wise copy via an 8-byte scratch qword: arithmetic pack
    // (r - r/256*256) corrupts values >= 2^31 (e.g. code pointers stored
    // as method fn pointers), which then fail equality and dispatch.
    // The on-arena byte format is unchanged (little-endian qword).
    let tmp = bufNew(8)
    bufSetQwordAt(tmp, 0, v)
    let i = 0
    while i < 8 {
        bufSetByte(b, off + i, bufGetByte(tmp, i))
        i += 1
    }
    emit 1
}
func okKGetQ(b, off) {
    let tmp = bufNew(8)
    let i = 0
    while i < 8 {
        bufSetByte(tmp, i, bufGetByte(b, off + i))
        i += 1
    }
    emit bufGetQwordAt(tmp, 0)
}

func okKFail(message) {
    print("Objective-K: " + message)
    exit("1")
}

func okKRuntime(capacity) {
    if capacity < 64 || capacity > 1048576 { okKFail("arena capacity out of range") }
    let runtime = bufNew(capacity)
    okKPutQ(runtime, 0, capacity)
    okKPutQ(runtime, 8, 32)
    okKPutQ(runtime, 16, 24)
    emit runtime
}

func okKAllocate(runtime, bytes) {
    let used = okKGetQ(runtime, 8)
    let size = ((bytes + 7) / 8) * 8 + 16
    let cursor = 32
    while cursor < used {
        if okKGetQ(runtime, cursor + 16) == 0 {
            let next = cursor + okKGetQ(runtime, cursor)
            while next < used && okKGetQ(runtime, next + 16) == 0 {
                okKPutQ(runtime, cursor, okKGetQ(runtime, cursor) + okKGetQ(runtime, next))
                next = cursor + okKGetQ(runtime, cursor)
            }
            let available = okKGetQ(runtime, cursor)
            if available >= size {
                if available - size >= 24 {
                    let remainder = cursor + size
                    okKPutQ(runtime, remainder, available - size)
                    okKPutQ(runtime, remainder + 8, 0)
                    okKPutQ(runtime, remainder + 16, 0)
                    okKPutQ(runtime, cursor, size)
                }
                break
            }
        }
        cursor += okKGetQ(runtime, cursor)
    }
    if cursor == used {
        if cursor + size > okKGetQ(runtime, 0) { okKFail("arena full") }
        okKPutQ(runtime, cursor, size)
        okKPutQ(runtime, 8, cursor + size)
    }
    let handle = okKGetQ(runtime, 16)
    if handle > 999999984 { okKFail("handle ID exhausted") }
    okKPutQ(runtime, 16, handle + 16)
    okKPutQ(runtime, cursor + 8, handle)
    okKPutQ(runtime, cursor + 16, 6)
    emit handle
}

func okKLookup(runtime, handle) {
    if handle < 24 || handle >= okKGetQ(runtime, 16) || handle % 16 != 8 { okKFail("invalid handle") }
    let cursor = 32
    while cursor < okKGetQ(runtime, 8) {
        if okKGetQ(runtime, cursor + 8) == handle && okKGetQ(runtime, cursor + 16) != 0 { emit cursor + 16 }
        cursor += okKGetQ(runtime, cursor)
    }
    emit 0
}

func okKOffset(runtime, handle) {
    let offset = okKLookup(runtime, handle)
    if offset == 0 { okKFail("object released or stale handle") }
    emit offset
}

func okKRead(runtime, handle, offset) {
    emit okKGetQ(runtime, okKOffset(runtime, handle) + offset)
}

func okKWrite(runtime, handle, offset, value) {
    okKPutQ(runtime, okKOffset(runtime, handle) + offset, value)
}

func okKRequire(runtime, handle, kind) {
    if okKRead(runtime, handle, 0) != kind { okKFail("wrong handle kind") }
    emit handle
}

func doKFree(runtime, handle) {
    okKPutQ(runtime, okKOffset(runtime, handle), 0)
    let cursor = 32
    let freeTail = 0
    let used = okKGetQ(runtime, 8)
    while cursor < used {
        if okKGetQ(runtime, cursor + 16) == 0 {
            if freeTail == 0 { freeTail = cursor }
        } else {
            freeTail = 0
        }
        cursor += okKGetQ(runtime, cursor)
    }
    if freeTail != 0 { okKPutQ(runtime, 8, freeTail) }
}

// Record layouts: class {kind,parent,name,methods,sealed,cleanup,protocols}; method
// {kind,next,name,arity,fn,argClassA,argClassB,resultClass}; object
// {kind,class,refs,fields,alive}; field {kind,next,name,value,policy};
// text {kind,length,refs,state,bytes...}.
// Field policy: 0 borrowed, 1 owned object, 2 weak object, 3 owned text.
func okKText(runtime, text) {
    let n = len(text)
    let handle = okKAllocate(runtime, 32 + n)
    okKWrite(runtime, handle, 0, 5)
    okKWrite(runtime, handle, 8, n)
    okKWrite(runtime, handle, 16, 1)
    okKWrite(runtime, handle, 24, 1)
    let i = 0
    while i < n {
        bufSetByte(runtime, okKOffset(runtime, handle) + 32 + i, charCode(text[i]))
        i += 1
    }
    emit handle
}

func okKTextEquals(runtime, handle, text) {
    okKRequire(runtime, handle, 5)
    let n = okKRead(runtime, handle, 8)
    if n != len(text) { emit 0 }
    let i = 0
    while i < n {
        if bufGetByte(runtime, okKOffset(runtime, handle) + 32 + i) != charCode(text[i]) { emit 0 }
        i += 1
    }
    emit 1
}

func okKTextValue(runtime, handle) {
    okKRequire(runtime, handle, 5)
    let n = okKRead(runtime, handle, 8)
    let text = ""
    let i = 0
    while i < n {
        text = text + fromCharCode(bufGetByte(runtime, okKOffset(runtime, handle) + 32 + i))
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
    // Build one witness table per (declaring class, protocol) pair. Tables are
    // stored on the conformance declaration; inherited conformances keep the
    // declaring class's table. Dispatch through okKSlotSend stays virtual
    // (receiver-class lookup), identical in behavior to okKSend.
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
    // Own requirements are prepended as they are added, so assign slots from
    // the tail upward: first-declared requirements take the lowest slots
    // after the parent's requirement range.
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
    let current = klass
    while current != 0 {
        let method = okKOwnMethod(runtime, current, name)
        if method != 0 { emit method }
        current = okKRead(runtime, current, 8)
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

func okKHas(runtime, object, name) { emit okKField(runtime, object, name) != 0 }
func okKGet(runtime, object, name) {
    let field = okKField(runtime, object, name)
    if field == 0 { okKFail("unknown field: " + name) }
    let value = okKRead(runtime, field, 24)
    if okKRead(runtime, field, 32) == 2 && value != 0 {
        if okKLookup(runtime, value) == 0 { emit 0 }
        if okKRead(runtime, value, 32) != 1 { emit 0 }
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
            doKReleaseText(runtime, okKRead(runtime, observer, 16))
            doKFree(runtime, observer)
            observer = onext
        }
        okKWrite(runtime, object, 40, 0)
        let field = okKRead(runtime, object, 24)
        while field != 0 {
            if okKRead(runtime, field, 32) == 1 {
                let child = okKRead(runtime, field, 24)
                okKWrite(runtime, field, 24, 0)
                if child != 0 { doKRelease(runtime, child) }
            }
            if okKRead(runtime, field, 32) == 3 {
                let text = okKRead(runtime, field, 24)
                okKWrite(runtime, field, 24, 0)
                if text != 0 { doKReleaseText(runtime, text) }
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
        doKFree(runtime, object)
    }
    emit refs
}

// --- Witness tables -------------------------------------------------------
// A witness table is built for each (declaring class, protocol) conformance
// at doKRegister time. The table maps 1-based requirement slots to ABI
// records: offset 16 + (slot - 1) * 16 holds the requirement handle, offset
// 24 + (slot - 1) * 16 holds the resolved method implementation (fnPtr) for
// the declaring class. Tables are validated and introspected through
// okKWitness*; okKSlotSend* dispatches virtually from the receiver's class
// (identical behavior to okKSend*) so subclassed overrides always win.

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

// --- Field write observers -------------------------------------------------
// Observers are lightweight records (kind 11) attached either to an instance
// (object offset 40) or to a class (offset 56). An observer is {next, name,
// fnPtr}; fnPtr receives (runtime, object, name, oldValue, newValue), where
// `name` is an arena text handle (okKTextValue() it). Observers fire on every
// committed write to the matching field — including writes through doKSet,
// doKOwn, doKWeak and doKText — after the new value is stored and before the
// previous value is released (so the callback may still read it). Writes are
// rejected during final release/cleanup, so observers never see a releasing
// object. Instance observers fire before class observers; class observers
// fire most-derived first. Firing into user code is re-entrant: an observer
// that writes another field triggers that field's observers recursively.
// The receiver and owned values stay alive for the current notification.
// Callback handles are borrowed; release only references you own.
// No observer removal yet — register only what the object's lifetime can
// afford. Instance observers do not fire for writes to other instances.

func doKObserve(runtime, object, field, fnPtr) {
    okKWritable(runtime, object)
    if field == "" { okKFail("empty field") }
    if fnPtr == 0 { okKFail("invalid observer") }
    let name = okKText(runtime, field)
    let node = okKAllocate(runtime, 32)
    okKWrite(runtime, node, 0, 11)
    okKWrite(runtime, node, 8, okKRead(runtime, object, 40))
    okKWrite(runtime, node, 16, name)
    okKWrite(runtime, node, 24, fnPtr)
    okKWrite(runtime, object, 40, node)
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
    let node = okKAllocate(runtime, 32)
    okKWrite(runtime, node, 0, 11)
    okKWrite(runtime, node, 8, okKRead(runtime, klass, 56))
    okKWrite(runtime, node, 16, name)
    okKWrite(runtime, node, 24, fnPtr)
    okKWrite(runtime, klass, 56, node)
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
    let name = okKRead(runtime, node, 16)
    if okKTextEquals(runtime, name, field) == 1 {
        callPtr(okKRead(runtime, node, 24), runtime, object, name, oldValue, newValue)
    }
    emit 0
}

func okKFireFieldObservers(runtime, object, field, oldValue, newValue) {
    let node = okKRead(runtime, object, 40)
    while node != 0 {
        okKFireObserver(runtime, node, object, field, oldValue, newValue)
        node = okKRead(runtime, node, 8)
    }
    let klass = okKRead(runtime, object, 8)
    while klass != 0 {
        let cnode = okKRead(runtime, klass, 56)
        while cnode != 0 {
            okKFireObserver(runtime, cnode, object, field, oldValue, newValue)
            cnode = okKRead(runtime, cnode, 8)
        }
        klass = okKRead(runtime, klass, 8)
    }
    emit 0
}

// ── Shared implicit runtime (milestone 1/2) ──────────────────────────────────
// The objective-k bracket syntax `[obj sel:args]` has no explicit runtime
// argument, so the lowering dispatches through one module-level arena.
// Explicit `okKRuntime(...)` arenas remain available for tests and
// isolated runtimes; the two paths share the same object/class layout.
let objkSharedRuntime = okKRuntime(1048576)

func objkRuntime() { emit objkSharedRuntime }

// Each method stores an arena-owned copy of its selector. Lookup compares
// the selector bytes against the method name.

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
func objkMsgSend(object, name)                      { emit okKSend(objkSharedRuntime, object, name) }
func objkMsgSend1(object, name, a)                  { emit okKSend1(objkSharedRuntime, object, name, a) }
func objkMsgSend2(object, name, a, b)               { emit okKSend2(objkSharedRuntime, object, name, a, b) }
func objkMsgSend3(object, name, a, b, c)            { emit okKSend3(objkSharedRuntime, object, name, a, b, c) }
func objkMsgSend4(object, name, a, b, c, d)         { emit okKSend4(objkSharedRuntime, object, name, a, b, c, d) }
func objkMsgSend5(object, name, a, b, c, d, e)      { emit okKSend5(objkSharedRuntime, object, name, a, b, c, d, e) }
func objkMsgSend6(object, name, a, b, c, d, e, f)   { emit okKSend6(objkSharedRuntime, object, name, a, b, c, d, e, f) }

// Class-side allocation: [Foo alloc] → runtime lookup of the class handle,
// then instance allocation (objkRuntime registers classes at startup).
func objkAllocClass(name) {
    let klass = objkClassNamed(objkSharedRuntime, name)
    if klass == 0 { okKFail("unknown objective-k class: " + name) }
    emit okKNew(objkSharedRuntime, klass)
}

// Find a registered/pending class by name by walking arena block headers.
// Handles are virtual (not memory offsets); read them from the block headers.
func objkClassNamed(runtime, name) {
    let used = okKGetQ(runtime, 8)
    let cursor = 32
    while cursor < used {
        let size = okKGetQ(runtime, cursor)
        let kind = okKGetQ(runtime, cursor + 16)
        if kind == 1 {
            let handle = okKGetQ(runtime, cursor + 8)
            if okKTextEquals(runtime, okKRead(runtime, handle, 16), name) { emit handle }
        }
        if size == 0 { emit 0 }
        cursor += size
    }
    emit 0
}

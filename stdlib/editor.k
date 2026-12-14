// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE).
// stdlib/editor.k — shared editor component (Brain IDE + KWeb Pro).
//
// One highlighting engine used by every Krypton GUI editor: keyword /
// number / string / comment colouring over an NSTextStorage, with
// UTF-8 byte offsets correctly mapped to UTF-16 ranges. Extracted from
// Brain IDE (brain.ks highlightLang) and generalized: the caller passes
// an `owner` object whose associated storage holds the offset tables,
// and a base text colour, so no application-specific globals are needed.
// Improvements here benefit Brain IDE and KWeb Pro together; neither
// app keeps a private copy.
//
//   import "k:editor"
//   edApplyHighlight(owner, editorView, "htk", baseNSColor)

module editor

import "k:cocoa"
import "k:objc"

func edIsIdentCh(c) {
    if c >= 48 { if c <= 57 { emit 1 } }
    if c >= 65 { if c <= 90 { emit 1 } }
    if c >= 97 { if c <= 122 { emit 1 } }
    if c == 95 { emit 1 }
    emit 0
}

func edExtOf(path) {
    let n = len(path)
    let i = n - 1
    while i >= 0 {
        let ch = substring(path, i, i + 1)
        if ch == "." { emit substring(path, i + 1, n) }
        if ch == "/" { emit "" }
        i = i - 1
    }
    emit ""
}

// Keyword sets per extension. htk templates use the Krypton set plus the
// ht* builder vocabulary; cfg data files highlight only via strings,
// numbers, and # comments.
func edLangKeywords(ext) {
    if ext == "k" { emit "func let if else while return emit import module const just run excite for break continue true false" }
    if ext == "ks" { emit "func let if else while return emit import module const just run excite for break continue true false" }
    if ext == "htk" { emit "func let if else while return emit import module const just run excite for break continue true false htPage htMain htHead htBody htH1 htH2 htH3 htH4 htH5 htH6 htP htA htDiv htSpan htSection htArticle htHeader htFooter htNav htAside htStrong htEm htEl htElA htVoid htStyle htEscape htAttr htClass htId htHref htSrc htType htName htValue htFor htAction htMethod htPlaceholder" }
    if ext == "cfg" { emit "" }
    if ext == "html" { emit "html head body div span script style link meta title a img" }
    if ext == "css" { emit "color background margin padding border font display position width height" }
    if ext == "js" { emit "function let const var if else while for return class new this import export from default async await yield try catch finally throw typeof instanceof true false null undefined" }
    if ext == "sh" { emit "if then else elif fi for while until do done case esac function return export local echo read source" }
    if ext == "py" { emit "def class if elif else while for return import from as try except finally with lambda async await pass break continue yield global nonlocal raise assert True False None and or not in is" }
    if ext == "json" { emit "true false null" }
    emit "func let if else while return import class def function"
}

func edLineCommentPrefix(ext) {
    if ext == "py" { emit "#" }
    if ext == "sh" { emit "#" }
    if ext == "cfg" { emit "#" }
    if ext == "html" { emit "<!--" }
    emit "//"
}

// Sparse UTF-8/UTF-16 offsets avoid rescanning every token's entire prefix.
func edPrepareUTF8Offsets(owner, src) {
    let ends = cocoaArray()
    let deltas = cocoaArray()
    let i = 0
    let delta = 0
    let n = len(src)
    while i < n {
        let c = charCode(src[i])
        let width = 1
        let units = 1
        if c >= 192 { width = 2 }
        if c >= 224 { width = 3 }
        if c >= 240 { width = 4  units = 2 }
        if width > 1 {
            delta = delta + width - units
            cocoaArrayAdd(ends, cocoaNumber(i + width))
            cocoaArrayAdd(deltas, cocoaNumber(delta))
        }
        i = i + width
    }
    cocoaSetAssocKey(owner, "editor.utf8ends", ends)
    cocoaSetAssocKey(owner, "editor.utf8deltas", deltas)
    emit "1"
}

func edUtf16Offset(owner, byte) {
    let ends = cocoaGetAssocKey(owner, "editor.utf8ends")
    let low = 0
    let high = cocoaArrayCount(ends)
    while low < high {
        let mid = (low + high) / 2
        if cocoaNumberVal(cocoaArrayGet(ends, mid)) <= byte { low = mid + 1 }
        else { high = mid }
    }
    let delta = 0
    if low > 0 { delta = cocoaNumberVal(cocoaArrayGet(cocoaGetAssocKey(owner, "editor.utf8deltas"), low - 1)) }
    emit byte - delta
}

func edColorRange(owner, ts, src, color, start, count) {
    let location = edUtf16Offset(owner, start)
    let units = edUtf16Offset(owner, start + count) - location
    if location + units <= cocoaTSLength(ts) { cocoaTSColorRange(ts, color, location, units) }
    emit "1"
}

func edHlWord(owner, ts, src, word, color) {
    let n = len(src)
    let wl = len(word)
    let pos = 0
    while pos < n {
        let i = indexOf(substring(src, pos, n), word)
        if i < 0 { emit "1" }
        let at = pos + i
        let bOk = 1
        if at > 0 { if edIsIdentCh(charCode(substring(src, at - 1, at))) == 1 { bOk = 0 } }
        let aIdx = at + wl
        let aOk = 1
        if aIdx < n { if edIsIdentCh(charCode(substring(src, aIdx, aIdx + 1))) == 1 { aOk = 0 } }
        if bOk == 1 { if aOk == 1 { edColorRange(owner, ts, src, color, at, wl) } }
        pos = at + wl
    }
    emit "1"
}

func edHlKeywords(owner, ts, src, kws, color) {
    let n = len(kws)
    let start = 0
    let i = 0
    while i <= n {
        let sep = 0
        if i == n { sep = 1 }
        else { if substring(kws, i, i + 1) == " " { sep = 1 } }
        if sep == 1 { if i > start { edHlWord(owner, ts, src, substring(kws, start, i), color) }  start = i + 1 }
        i = i + 1
    }
    emit "1"
}

func edHlNumbers(owner, ts, src, color) {
    let n = len(src)
    let i = 0
    while i < n {
        let c = charCode(substring(src, i, i + 1))
        let before = 0
        if i > 0 { before = charCode(substring(src, i - 1, i)) }
        if c >= 48 { if c <= 57 { if edIsIdentCh(before) == 0 {
            let j = i + 1
            let scanning = 1
            while scanning == 1 {
                if j >= n { scanning = 0 }
                else { let d = charCode(substring(src, j, j + 1))  if (d >= 48 && d <= 57) || d == 46 { j = j + 1 } else { scanning = 0 } }
            }
            edColorRange(owner, ts, src, color, i, j - i)
            i = j - 1
        } } }
        i = i + 1
    }
    emit "1"
}

// Colour quoted strings bounded to a single line — an unterminated
// quote must not colour the rest of the file.
func edHlDelim(owner, ts, src, q, color) {
    let n = len(src)
    let pos = 0
    while pos < n {
        let i = indexOf(substring(src, pos, n), q)
        if i < 0 { emit "1" }
        let start = pos + i
        let rest = substring(src, start + 1, n)
        let j = indexOf(rest, q)
        let nl = indexOf(rest, "\n")
        let closeAbs = 0 - 1
        if j >= 0 { closeAbs = start + 1 + j }
        let nlAbs = 0 - 1
        if nl >= 0 { nlAbs = start + 1 + nl }
        let useClose = 0
        if closeAbs >= 0 {
            if nlAbs < 0 { useClose = 1 }
            else { if closeAbs < nlAbs { useClose = 1 } }
        }
        if useClose == 1 {
            let end = closeAbs + 1
            edColorRange(owner, ts, src, color, start, end - start)
            pos = end
        } else {
            let end = n
            if nlAbs >= 0 { end = nlAbs }
            edColorRange(owner, ts, src, color, start, end - start)
            pos = end + 1
        }
    }
    emit "1"
}

func edHlLineComment(owner, ts, src, prefix, color) {
    if prefix == "" { emit "1" }
    let n = len(src)
    let pos = 0
    while pos < n {
        let i = indexOf(substring(src, pos, n), prefix)
        if i < 0 { emit "1" }
        let start = pos + i
        let nl = indexOf(substring(src, start, n), "\n")
        let end = n
        if nl >= 0 { end = start + nl }
        edColorRange(owner, ts, src, color, start, end - start)
        pos = end + 1
    }
    emit "1"
}

func edHighlightLang(owner, ts, src, ext, dark) {
    edPrepareUTF8Offsets(owner, src)
    let kwColor = cocoaRGB(3, 105, 161)
    if toInt(dark) == 1 { kwColor = cocoaRGB(103, 232, 249) }
    edHlKeywords(owner, ts, src, edLangKeywords(ext), kwColor)
    edHlNumbers(owner, ts, src, cocoaColorNamed("systemOrangeColor"))
    edHlDelim(owner, ts, src, "\"", cocoaColorNamed("systemGreenColor"))
    edHlDelim(owner, ts, src, "'", cocoaColorNamed("systemGreenColor"))
    edHlLineComment(owner, ts, src, edLineCommentPrefix(ext), cocoaColorNamed("systemGrayColor"))
    emit "1"
}

// Colour an editor's whole storage: base colour everywhere, then syntax
// tokens for `ext`. Call after setting text, and on text change.
func edApplyHighlight(owner, editor, ext, baseColor, dark) {
    let ts = msg(editor, "textStorage")
    cocoaTSColorRange(ts, baseColor, 0, cocoaTSLength(ts))
    let source = cocoaTSString(ts)
    if len(source) <= 262144 { edHighlightLang(owner, ts, source, ext, dark) }
    emit "1"
}

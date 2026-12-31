// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// stdlib/kapsuleui/mail.k - KapsuleUI mail controls, first slice (pure Krypton).
//
//  Three controls on top of the existing view hierarchy:
//
//    1. messageList(...)   virtualized message list: only the rows inside the
//                          viewport (plus optional overscan) are materialized
//                          as views; scrolling moves a window over the source.
//    2. threePane(...)     folders | message list | reading pane layout with
//                          resizable boundaries and minimum widths.
//    3. unread/badges      folder badges, row unread dots, and counts, all
//                          derived from the same message source.
//
//  Data interface (the seam the Socam IMAP client feeds later)
//  ------------------------------------------------------------
//  A message source is an opaque adapter value. The protocol is:
//    sourceFolders(src)              CSV of folder names
//    sourceMessages(src, folder)     message chain for one folder
//    sourceMessageById(src, id)      one message record
//    sourceMarkRead(src, id, read)    updated source
//    sourceMove(src, id, folder)      updated source
//  plus ordered access (sourceCount/sourceAt) and the derived helpers
//  sourceUnread/sourceUnreadInFolder/sourceFilter/sourceUpdateField.
//  The original fake inbox is the "memory" adapter; the "table" adapter
//  indexes records by id. Controls read a source only through the protocol,
//  so an IMAP-backed source (FETCH pages, offline cache) can be swapped in
//  without touching them. The message record contract is the field set
//  documented at message(): id, sender, subject, preview, body, timestamp,
//  folder, unread, next. No mailbox, credential, socket, or network code
//  lives in this module.
//
//  Like view.k, controls are Krypton structs updated through setField, so
//  updates return the control and callers must reassign:
//      list = messageListSetScroll(list, 96)
//  Treat a control as owned: do not keep two aliases of one value and expect
//  them to update independently.

module kapsuleui_mail

import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/imap"

// ── internal numeric helpers ────────────────────────────────────
//  min/max are x86_64-Linux-only runtime builtins; inline them like
//  geometry.k does so this module runs on every backend.

func _mailMin(a, b) {
    if toInt(a) < toInt(b) { emit a }
    emit b
}
func _mailMax(a, b) {
    if toInt(a) > toInt(b) { emit a }
    emit b
}
func _mailClamp(v, lo, hi) {
    let x = toInt(v)
    if x < toInt(lo) { emit toInt(lo) }
    if x > toInt(hi) { emit toInt(hi) }
    emit x
}


// ── Message records ─────────────────────────────────────────────
//  Contract fields: id, sender, subject, preview, body, timestamp,
//  folder, unread (0/1), next (internal chain link).

func message(id, sender, subject, preview, body, timestamp, folderName, unread) {
    let m = structNew()
    m = setField(m, "id", id)
    m = setField(m, "sender", sender)
    m = setField(m, "subject", subject)
    m = setField(m, "preview", preview)
    m = setField(m, "body", body)
    m = setField(m, "timestamp", timestamp)
    m = setField(m, "folder", folderName)
    let u = 0
    if toInt(unread) != 0 { u = 1 }
    m = setField(m, "unread", u)
    m = setField(m, "next", "")
    emit m
}

func messageId(m)        { if m == "" { emit "" }  emit getField(m, "id") }
func messageSender(m)    { if m == "" { emit "" }  emit getField(m, "sender") }
func messageSubject(m)   { if m == "" { emit "" }  emit getField(m, "subject") }
func messagePreview(m)   { if m == "" { emit "" }  emit getField(m, "preview") }
func messageBody(m)      { if m == "" { emit "" }  emit getField(m, "body") }
func messageTimestamp(m) { if m == "" { emit "" }  emit getField(m, "timestamp") }
func messageFolder(m)    { if m == "" { emit "" }  emit getField(m, "folder") }

// 1 when unread, 0 when read (also 0 for an empty record).
func messageUnread(m) {
    if m == "" { emit 0 }
    if toInt(getField(m, "unread")) != 0 { emit 1 }
    emit 0
}


// ── Message source (the data interface) ─────────────────────────

func messageSource() {
    let s = structNew()
    s = setField(s, "kind", "memory")
    s = setField(s, "folders", "")
    s = setField(s, "count", 0)
    s = setField(s, "head", "")
    emit s
}

func messageSourceSetFolders(src, foldersCsv) {
    emit setField(src, "folders", foldersCsv)
}

func messageSourceCount(src) {
    if src == "" { emit 0 }
    emit toInt(getField(src, "count"))
}

func messageSourceHead(src) {
    if src == "" { emit "" }
    emit getField(src, "head")
}

// i-th record in insertion order. "" when out of range.
func messageSourceAt(src, i) {
    let idx = toInt(i)
    if idx < 0 { emit "" }
    let cur = messageSourceHead(src)
    let k = 0
    while cur != "" {
        if k == idx { emit cur }
        cur = getField(cur, "next")
        k += 1
    }
    emit ""
}

// Rebuild a chain with item linked at its tail (value semantics: the whole
// spine from the first changed node is rebuilt).
func _sourceChainAppend(node, item) {
    if node == "" { emit item }
    let next = getField(node, "next")
    if next == "" { emit setField(node, "next", item) }
    emit setField(node, "next", _sourceChainAppend(next, item))
}

// Copy a record into a fresh struct (env structs alias, so linking a
// record that already lives in another chain must never rewrite its next).
func _messageCopy(m) {
    emit message(messageId(m), messageSender(m), messageSubject(m), messagePreview(m), messageBody(m), messageTimestamp(m), messageFolder(m), messageUnread(m))
}

// Append one record; returns the new source. The record is copied first:
// env structs alias, and linking a record that already lives in another
// source would otherwise rewrite its "next" and truncate that chain.
func messageSourceAppend(src, m) {
    if src == "" { src = messageSource() }
    let item = _messageCopy(m)
    let head = _sourceChainAppend(getField(src, "head"), item)
    let s = setField(src, "head", head)
    s = setField(s, "count", toInt(getField(src, "count")) + 1)
    emit s
}

// Total unread records in a source.
func messageSourceUnread(src) {
    let n = 0
    let total = messageSourceCount(src)
    let i = 0
    while i < total {
        if messageUnread(messageSourceAt(src, i)) == 1 { n += 1 }
        i += 1
    }
    emit n
}

// Unread records in one folder.
func messageSourceUnreadInFolder(src, folderName) {
    let n = 0
    let total = messageSourceCount(src)
    let i = 0
    while i < total {
        let m = messageSourceAt(src, i)
        if messageFolder(m) == folderName && messageUnread(m) == 1 { n += 1 }
        i += 1
    }
    emit n
}


// ── Message source interface (adapter protocol) ────────────────
//  Controls read mail data only through these functions. An adapter is an
//  opaque source value with a kind tag:
//
//    "memory" - ordered record chain (the original fake-data adapter)
//    "table"  - an id index over a record chain (second adapter shape)
//
//  Protocol (the five mail operations):
//    sourceFolders(src)              -> CSV of folder names
//    sourceMessages(src, folder)     -> message chain for a folder ("" = all)
//    sourceMessageById(src, id)      -> one record, or ""
//    sourceMarkRead(src, id, unread)  -> updated source (0 = read, 1 = unread)
//    sourceMove(src, id, folderName)  -> updated source
//
//  Ordered access the list/thread/search controls build on:
//    sourceCount(src), sourceAt(src, i)
//    sourceUnread, sourceUnreadInFolder, sourceFilter, sourceUpdateField
//
//  The adapter only owns storage: ordered record access plus field updates.
//  Everything else is written once against the protocol.

func sourceKind(src) {
    if src == "" { emit "memory" }
    let k = getField(src, "kind")
    if k == "" { emit "memory" }
    emit k
}

func sourceCount(src) {
    if sourceKind(src) == "table" { emit toInt(getField(src, "count")) }
    emit messageSourceCount(src)
}

func sourceAt(src, i) {
    if sourceKind(src) == "table" { emit _tableSourceAt(src, i) }
    emit messageSourceAt(src, i)
}

// Folder names: the adapter's declared list, else folders seen in messages.
func sourceFolders(src) {
    if src != "" {
        let declared = getField(src, "folders")
        if declared != "" { emit declared }
    }
    let out = ""
    let i = 0
    while i < sourceCount(src) {
        let name = messageFolder(sourceAt(src, i))
        if name != "" && _csvContains(out, name) == 0 {
            if out == "" {
                out = name
            } else {
                out = out + "," + name
            }
        }
        i += 1
    }
    emit out
}

func sourceMessages(src, folderName) {
    let out = messageSource()
    let i = 0
    while i < sourceCount(src) {
        let m = sourceAt(src, i)
        if folderName == "" || messageFolder(m) == folderName {
            out = messageSourceAppend(out, m)
        }
        i += 1
    }
    emit out
}

func _sourceIndexOfId(src, id) {
    let i = 0
    while i < sourceCount(src) {
        if messageId(sourceAt(src, i)) == id { emit i }
        i += 1
    }
    emit 0 - 1
}

func sourceMessageById(src, id) {
    let i = _sourceIndexOfId(src, id)
    if i < 0 { emit "" }
    emit sourceAt(src, i)
}

func sourceUpdateField(src, indexesCsv, fieldName, value) {
    if sourceKind(src) != "table" { emit messageSourceUpdateField(src, indexesCsv, fieldName, value) }
    let out = src
    if indexesCsv == "" { emit out }
    let n = count(indexesCsv)
    let i = 0
    while i < n {
        let res = _sourceUpdateField(getField(out, "records"), toInt(split(indexesCsv, i)), fieldName, value, 0)
        out = setField(out, "records", getField(res, "node"))
        i += 1
    }
    emit out
}

func sourceMarkRead(src, id, read) {
    let idx = _sourceIndexOfId(src, id)
    if idx < 0 { emit src }
    let value = 0
    if toInt(read) != 0 { value = 1 }
    emit sourceUpdateField(src, "" + idx, "unread", value)
}

func sourceMove(src, id, folderName) {
    let idx = _sourceIndexOfId(src, id)
    if idx < 0 { emit src }
    emit sourceUpdateField(src, "" + idx, "folder", folderName)
}

func sourceUnread(src) {
    let n = 0
    let i = 0
    while i < sourceCount(src) {
        if messageUnread(sourceAt(src, i)) == 1 { n += 1 }
        i += 1
    }
    emit n
}

func sourceUnreadInFolder(src, folderName) {
    let n = 0
    let i = 0
    while i < sourceCount(src) {
        let m = sourceAt(src, i)
        if messageFolder(m) == folderName && messageUnread(m) == 1 { n += 1 }
        i += 1
    }
    emit n
}

func sourceFilter(src, indexesCsv) {
    let out = messageSource()
    if indexesCsv == "" { emit out }
    let n = count(indexesCsv)
    let i = 0
    while i < n {
        let m = sourceAt(src, toInt(split(indexesCsv, i)))
        if m != "" { out = messageSourceAppend(out, m) }
        i += 1
    }
    emit out
}

// ── second adapter: id-indexed table over a record chain ──────

func tableMessageSource(foldersCsv) {
    let s = structNew()
    s = setField(s, "kind", "table")
    s = setField(s, "folders", foldersCsv)
    s = setField(s, "ids", "")
    s = setField(s, "records", "")
    s = setField(s, "count", 0)
    emit s
}

func tableMessageSourceAdd(src, m) {
    let id = messageId(m)
    let ids = getField(src, "ids")
    if ids == "" {
        ids = id
    } else {
        ids = ids + "," + id
    }
    let recs = _sourceChainAppend(getField(src, "records"), _messageCopy(m))
    let s = setField(src, "ids", ids)
    s = setField(s, "records", recs)
    s = setField(s, "count", toInt(getField(src, "count")) + 1)
    emit s
}

func _chainFindById(node, id) {
    if node == "" { emit "" }
    if getField(node, "id") == id { emit node }
    emit _chainFindById(getField(node, "next"), id)
}

func _tableSourceAt(src, i) {
    if toInt(i) < 0 || toInt(i) >= toInt(getField(src, "count")) { emit "" }
    let ids = getField(src, "ids")
    if ids == "" { emit "" }
    emit _chainFindById(getField(src, "records"), split(ids, i))
}

// Adapt any source into the table representation (same records, same order).
func tableSourceFromSource(src) {
    let t = tableMessageSource(sourceFolders(src))
    let i = 0
    while i < sourceCount(src) {
        t = tableMessageSourceAdd(t, sourceAt(src, i))
        i += 1
    }
    emit t
}


// ── Folders ─────────────────────────────────────────────────────
//  A folder list is a prepend-free chain (head = first row, like a view's
//  sibling chain) carrying the unread count for the badge.

func folder(name, unread) {
    let f = structNew()
    f = setField(f, "name", name)
    f = setField(f, "unread", toInt(unread))
    f = setField(f, "next", "")
    emit f
}

func folderName(f)   { if f == "" { emit "" }  emit getField(f, "name") }
func folderUnread(f) { if f == "" { emit 0 }   emit toInt(getField(f, "unread")) }

func folderListCount(head) {
    let n = 0
    let cur = head
    while cur != "" {
        n += 1
        cur = getField(cur, "next")
    }
    emit n
}

func folderAt(head, i) {
    let cur = head
    let k = 0
    while cur != "" {
        if k == toInt(i) { emit cur }
        cur = getField(cur, "next")
        k += 1
    }
    emit ""
}

func folderFind(head, name) {
    let cur = head
    while cur != "" {
        if getField(cur, "name") == name { emit cur }
        cur = getField(cur, "next")
    }
    emit ""
}

func folderListUnread(head) {
    let n = 0
    let cur = head
    while cur != "" {
        n += toInt(getField(cur, "unread"))
        cur = getField(cur, "next")
    }
    emit n
}

// Build the folder chain for a CSV of names, counting unread per folder
// from the same source the message list renders.
func folderListForSource(src, namesCsv) {
    let head = ""
    if namesCsv == "" { emit head }
    let n = count(namesCsv)
    let i = 0
    while i < n {
        let name = split(namesCsv, i)
        head = _sourceChainAppend(head, folder(name, sourceUnreadInFolder(src, name)))
        i += 1
    }
    emit head
}


// ── Unread indicators and badges ────────────────────────────────
//  Badge labels are plain text; a badge view is a filled rect whose width
//  encodes the label (this toolkit has no text renderer yet). The count is
//  also carried on the view tag so a renderer can draw the number later.

func badgeText(n) {
    let v = toInt(n)
    if v <= 0 { emit "" }
    if v > 99 { emit "99+" }
    emit "" + v
}

// 7 px per character + 8 px horizontal padding; 0 when there is no badge.
func badgeWidth(n) {
    let t = badgeText(n)
    if t == "" { emit 0 }
    emit len(t) * 7 + 8
}

func unreadDot(x, y, dark) {
    emit view(x, y, 6, 6, iceAccent(dark))
}

// "" when count is 0, else a 16 px tall accent badge.
func badgeView(x, y, n, dark) {
    let t = badgeText(n)
    if t == "" { emit "" }
    let b = view(x, y, badgeWidth(n), 16, iceAccent(dark))
    b = setViewTag(b, toInt(_mailMin(toInt(n), 99)))
    emit b
}

// One folder row with its badge (tag = folder index + 1, badge tag = count).
func folderRowView(f, i, x, y, width, height, dark) {
    let row = view(x, y, width, height, iceSurface(dark))
    row = setViewTag(row, toInt(i) + 1)
    if folderUnread(f) > 0 {
        let bw = badgeWidth(folderUnread(f))
        row = addSubview(row, badgeView(toInt(width) - bw - 8, (toInt(height) - 16) / 2, folderUnread(f), dark))
    }
    emit row
}

func folderListBuild(head, x, y, width, rowHeight, dark) {
    let rh = toInt(rowHeight)
    if rh < 1 { rh = 1 }
    let n = folderListCount(head)
    let box = view(x, y, width, n * rh, iceSurface(dark))
    let i = n - 1
    while i >= 0 {
        box = addSubview(box, folderRowView(folderAt(head, i), i, 0, i * rh, width, rh, dark))
        i -= 1
    }
    emit box
}


// ── Virtualized message list ───────────────────────────────────
//  Window math (half-open [first, end)):
//    first = floor(scroll / rowHeight) - overscan
//    end   = ceil((scroll + height) / rowHeight) + overscan
//  clamped to [0, count] and to an empty window when the viewport has no
//  height or the source is empty. Only [first, end) is materialized.

func messageList(x, y, width, height, rowHeight, src) {
    let rh = toInt(rowHeight)
    if rh < 1 { rh = 1 }
    let l = structNew()
    l = setField(l, "x", toInt(x))
    l = setField(l, "y", toInt(y))
    l = setField(l, "width", toInt(width))
    l = setField(l, "height", toInt(height))
    l = setField(l, "rowHeight", rh)
    l = setField(l, "scroll", 0)
    l = setField(l, "overscan", 0)
    l = setField(l, "selected", 0 - 1)
    l = setField(l, "source", src)
    emit l
}

func messageListX(l)         { if l == "" { emit 0 }  emit getField(l, "x") }
func messageListY(l)         { if l == "" { emit 0 }  emit getField(l, "y") }
func messageListWidth(l)     { if l == "" { emit 0 }  emit getField(l, "width") }
func messageListHeight(l)    { if l == "" { emit 0 }  emit getField(l, "height") }
func messageListRowHeight(l) { if l == "" { emit 0 }  emit getField(l, "rowHeight") }
func messageListScroll(l)    { if l == "" { emit 0 }  emit getField(l, "scroll") }
func messageListOverscan(l)  { if l == "" { emit 0 }  emit getField(l, "overscan") }
func messageListSelected(l)  { if l == "" { emit 0 - 1 }  emit getField(l, "selected") }
func messageListSource(l)    { if l == "" { emit "" }  emit getField(l, "source") }
func messageListCount(l)     { emit sourceCount(messageListSource(l)) }

func messageListContentHeight(l) {
    emit sourceCount(messageListSource(l)) * toInt(messageListRowHeight(l))
}

func messageListMaxScroll(l) {
    emit _mailMax(0, messageListContentHeight(l) - messageListHeight(l))
}

// Scroll offset clamped to the content.
func messageListSetScroll(l, offset) {
    l = setField(l, "scroll", _mailClamp(offset, 0, messageListMaxScroll(l)))
    emit l
}

func messageListScrollBy(l, delta) {
    emit messageListSetScroll(l, messageListScroll(l) + toInt(delta))
}

func messageListSetOverscan(l, rows) {
    let r = toInt(rows)
    if r < 0 { r = 0 }
    emit setField(l, "overscan", r)
}

// Shared row-window math: half-open [first, end) for a count of fixed-height
// rows in a viewport at a scroll offset (used by the message list and by the
// grouped thread list).
func _rowWindowFirst(count, rowHeight, scroll, overscan) {
    let n = toInt(count)
    if n <= 0 { emit 0 }
    let rh = toInt(rowHeight)
    if rh < 1 { rh = 1 }
    let f = toInt(scroll) / rh
    f -= toInt(overscan)
    if f < 0 { f = 0 }
    emit f
}

func _rowWindowEnd(count, rowHeight, height, scroll, overscan) {
    let n = toInt(count)
    if n <= 0 { emit 0 }
    let rh = toInt(rowHeight)
    if rh < 1 { rh = 1 }
    if toInt(height) <= 0 { emit _rowWindowFirst(n, rh, scroll, overscan) }
    let bottom = toInt(scroll) + toInt(height)
    let e = (bottom + rh - 1) / rh
    e += toInt(overscan)
    if e > n { e = n }
    let f = _rowWindowFirst(n, rh, scroll, overscan)
    if e < f { e = f }
    emit e
}

func messageListFirstRow(l) {
    emit _rowWindowFirst(messageListCount(l), messageListRowHeight(l), messageListScroll(l), messageListOverscan(l))
}

func messageListEndRow(l) {
    emit _rowWindowEnd(messageListCount(l), messageListRowHeight(l), messageListHeight(l), messageListScroll(l), messageListOverscan(l))
}

func messageListVisibleRows(l) {
    emit messageListEndRow(l) - messageListFirstRow(l)
}

// Row frame in the list's own coordinate space (0,0 = list origin).
func messageListRowRect(l, i) {
    let rh = toInt(messageListRowHeight(l))
    emit rect(0, toInt(i) * rh - messageListScroll(l), messageListWidth(l), rh)
}

// Row under a y coordinate in list space; -1 outside the viewport/content.
func messageListRowAt(l, py) {
    let y = toInt(py)
    if y < 0 || y >= messageListHeight(l) { emit 0 - 1 }
    let idx = (messageListScroll(l) + y) / toInt(messageListRowHeight(l))
    if idx >= messageListCount(l) { emit 0 - 1 }
    emit idx
}

func messageListSelect(l, i) {
    let n = messageListCount(l)
    if n <= 0 { emit setField(l, "selected", 0 - 1) }
    emit setField(l, "selected", _mailClamp(i, 0, n - 1))
}

func messageListSelectedMessage(l) {
    let i = messageListSelected(l)
    if i < 0 { emit "" }
    emit sourceAt(messageListSource(l), i)
}

func messageListUnread(l) {
    emit sourceUnread(messageListSource(l))
}

func messageListVisibleUnread(l) {
    let n = 0
    let i = messageListFirstRow(l)
    let e = messageListEndRow(l)
    let src = messageListSource(l)
    while i < e {
        if messageUnread(sourceAt(src, i)) == 1 { n += 1 }
        i += 1
    }
    emit n
}

func messageListRowBg(l, i, dark) {
    if messageListSelected(l) == toInt(i) { emit iceSelection(dark) }
    if messageUnread(sourceAt(messageListSource(l), i)) == 1 { emit iceRaised(dark) }
    emit iceSurface(dark)
}

// One row view: background by state, unread dot, tag = row index + 1.
func messageListRowView(l, i, dark) {
    let rh = toInt(messageListRowHeight(l))
    let y = toInt(i) * rh - messageListScroll(l)
    let row = view(0, y, messageListWidth(l), rh, messageListRowBg(l, i, dark))
    row = setViewTag(row, toInt(i) + 1)
    if messageUnread(sourceAt(messageListSource(l), i)) == 1 {
        row = addSubview(row, unreadDot(8, _mailMax(2, rh / 2 - 3), dark))
    }
    emit row
}

// Materialize only the visible window. Head subview = first visible row.
func messageListBuild(l, dark) {
    let first = messageListFirstRow(l)
    let end = messageListEndRow(l)
    let box = view(messageListX(l), messageListY(l), messageListWidth(l), messageListHeight(l), iceWindowBg(dark))
    let i = end - 1
    while i >= first {
        box = addSubview(box, messageListRowView(l, i, dark))
        i -= 1
    }
    emit box
}


// ── Three-pane layout ──────────────────────────────────────────
//  folders | message list | reading pane. Widths always tile the total
//  width. Minimums are honored whenever the container is at least as wide
//  as their sum; below that the panes split proportionally (degenerate)
//  and drags have no lasting effect.

func threePane(totalWidth) {
    let p = structNew()
    p = setField(p, "total", toInt(totalWidth))
    p = setField(p, "folder", 220)
    p = setField(p, "list", 340)
    p = setField(p, "reading", 0)
    p = setField(p, "minFolder", 140)
    p = setField(p, "minList", 240)
    p = setField(p, "minReading", 320)
    emit _threePaneNormalize(p)
}

func threePaneTotal(p)       { if p == "" { emit 0 }  emit getField(p, "total") }
func threePaneFolderWidth(p) { if p == "" { emit 0 }  emit getField(p, "folder") }
func threePaneListWidth(p)   { if p == "" { emit 0 }  emit getField(p, "list") }
func threePaneReadingWidth(p){ if p == "" { emit 0 }  emit getField(p, "reading") }
func threePaneMinFolder(p)   { if p == "" { emit 0 }  emit getField(p, "minFolder") }
func threePaneMinList(p)     { if p == "" { emit 0 }  emit getField(p, "minList") }
func threePaneMinReading(p)  { if p == "" { emit 0 }  emit getField(p, "minReading") }

func _threePaneNormalize(p) {
    let total = toInt(getField(p, "total"))
    if total < 1 { total = 1 }
    let mf = toInt(getField(p, "minFolder"))
    let ml = toInt(getField(p, "minList"))
    let mr = toInt(getField(p, "minReading"))
    let f = toInt(getField(p, "folder"))
    let l = toInt(getField(p, "list"))
    let r = toInt(getField(p, "reading"))
    f = _mailMax(f, mf)
    l = _mailMax(l, ml)
    r = _mailMax(r, mr)
    let sumMins = mf + ml + mr
    if total < sumMins {
        // Not enough room for the minimums: split proportionally.
        f = total * mf / sumMins
        l = total * ml / sumMins
        r = total - f - l
        if r < 0 { r = 0 }
    } else {
        let sum = f + l + r
        if sum > total {
            // Shrink reading first, then list, then folders - never below a min.
            let excess = sum - total
            let take = _mailMin(excess, r - mr)
            r -= take
            excess -= take
            take = _mailMin(excess, l - ml)
            l -= take
            excess -= take
            take = _mailMin(excess, f - mf)
            f -= take
            excess -= take
        } else if sum < total {
            r += total - sum
        }
    }
    let out = setField(p, "total", total)
    out = setField(out, "folder", f)
    out = setField(out, "list", l)
    out = setField(out, "reading", r)
    emit out
}

func threePaneSetTotal(p, totalWidth) {
    p = setField(p, "total", toInt(totalWidth))
    emit _threePaneNormalize(p)
}

// Drag the folders|list boundary: folders and list trade width, reading
// stays fixed. No-op in a degenerate (sub-minimum) container.
func threePaneResizeFolder(p, delta) {
    p = _threePaneNormalize(p)
    let f = toInt(getField(p, "folder"))
    let l = toInt(getField(p, "list"))
    let mf = toInt(getField(p, "minFolder"))
    let ml = toInt(getField(p, "minList"))
    let pair = f + l
    let maxF = pair - ml
    if maxF < mf { maxF = mf }
    let nf = _mailClamp(f + toInt(delta), mf, maxF)
    let nl = pair - nf
    if nl < 0 { nl = 0 }
    let out = setField(p, "folder", nf)
    out = setField(out, "list", nl)
    emit _threePaneNormalize(out)
}

// Drag the list|reading boundary: list and reading trade width, folders
// stay fixed. No-op in a degenerate container.
func threePaneResizeList(p, delta) {
    p = _threePaneNormalize(p)
    let l = toInt(getField(p, "list"))
    let r = toInt(getField(p, "reading"))
    let ml = toInt(getField(p, "minList"))
    let mr = toInt(getField(p, "minReading"))
    let pair = l + r
    let maxL = pair - mr
    if maxL < ml { maxL = ml }
    let nl = _mailClamp(l + toInt(delta), ml, maxL)
    let nr = pair - nl
    if nr < 0 { nr = 0 }
    let out = setField(p, "list", nl)
    out = setField(out, "reading", nr)
    emit _threePaneNormalize(out)
}

// splitter 0 = folders|list, 1 = list|reading.
func threePaneDrag(p, splitter, delta) {
    if toInt(splitter) == 0 { emit threePaneResizeFolder(p, delta) }
    if toInt(splitter) == 1 { emit threePaneResizeList(p, delta) }
    emit p
}

func threePaneFolderRect(p, height) {
    emit rect(0, 0, threePaneFolderWidth(p), height)
}
func threePaneListRect(p, height) {
    emit rect(threePaneFolderWidth(p), 0, threePaneListWidth(p), height)
}
func threePaneReadingRect(p, height) {
    emit rect(threePaneFolderWidth(p) + threePaneListWidth(p), 0, threePaneReadingWidth(p), height)
}

// 6 px hit target centred on the boundary.
func threePaneFolderSplitterRect(p, height) {
    emit rect(_mailMax(0, threePaneFolderWidth(p) - 3), 0, 6, height)
}
func threePaneListSplitterRect(p, height) {
    let bx = threePaneFolderWidth(p) + threePaneListWidth(p)
    emit rect(_mailMax(0, bx - 3), 0, 6, height)
}

// Which splitter is at x within tolerance: 0 folders|list, 1 list|reading,
// -1 none. The nearest boundary wins when both are in range.
func threePaneSplitterAt(p, px, tolerance) {
    let x = toInt(px)
    let tol = toInt(tolerance)
    if tol < 0 { tol = 0 }
    let b1 = threePaneFolderWidth(p)
    let b2 = b1 + threePaneListWidth(p)
    let d1 = x - b1
    if d1 < 0 { d1 = 0 - d1 }
    let d2 = x - b2
    if d2 < 0 { d2 = 0 - d2 }
    if d1 <= tol && d1 <= d2 { emit 0 }
    if d2 <= tol { emit 1 }
    emit 0 - 1
}


// ── Fake mailbox data (demo/tests only, no credentials) ────────

func fakeMessageSource() {
    let src = messageSource()
    src = messageSourceAppend(src, message("m01", "Ava Chen", "Design review notes", "Latest KapsuleUI mockups attached", "The three-pane mock is in. Folder badges should cap at 99+. Feedback by Friday please.", "09:12", "Inbox", 1))
    src = messageSourceAppend(src, message("m02", "Marcus Webb", "Re: patch set v3", "Two nits on the compositor diff", "Patch set v3 looks good. Two nits: guard the stride math and add a test for the clipped fill path.", "09:04", "Inbox", 1))
    src = messageSourceAppend(src, message("m03", "Priya Raman", "Lunch Friday?", "Somewhere near the office", "Are you free Friday? There is a new place two blocks from the office.", "08:40", "Inbox", 0))
    src = messageSourceAppend(src, message("m04", "Build Bot", "Nightly build failed", "kcc exited 1 on aarch64", "The nightly aarch64 job failed in test_kapsuleui_mail. Log tail is in the shared drive.", "07:55", "Inbox", 1))
    src = messageSourceAppend(src, message("m05", "Nora Okafor", "Kryptic Ice tokens", "Light-mode table approved", "The light-mode token table is approved. Dark mode stays true black.", "Yesterday", "Inbox", 0))
    src = messageSourceAppend(src, message("m06", "Sam Lee", "Trip photos", "Album link inside", "Finally sorted the photos from the coast trip. Link is in the shared album.", "Yesterday", "Inbox", 0))
    src = messageSourceAppend(src, message("m07", "Dev mailing list", "[krypton] struct value semantics", "Long thread summary", "Summary of the thread on setField and value semantics, plus the benchmarks.", "Yesterday", "Inbox", 1))
    src = messageSourceAppend(src, message("m08", "Imani Brooks", "Quarterly numbers", "Draft attached for review", "Draft deck is attached. Please check the storage section before Thursday.", "Tue", "Inbox", 0))
    src = messageSourceAppend(src, message("m09", "Kai Tanaka", "Wayland damage tracking", "Proposal for the next slice", "Short proposal for damage tracking on the Linux backend. Feedback welcome.", "Tue", "Inbox", 1))
    src = messageSourceAppend(src, message("m10", "Rosa Martinez", "Garden update", "Tomatoes are in", "The tomatoes finally ripened. Bringing some over on the weekend.", "Mon", "Inbox", 0))
    src = messageSourceAppend(src, message("m11", "Leo Fischer", "Book recommendation", "The one you asked about", "Here is the title you asked about at the meetup. It is a slow read but worth it.", "Mon", "Inbox", 0))
    src = messageSourceAppend(src, message("m12", "Ops", "Disk alert cleared", "Usage back under 95%", "The data volume is back under the alert threshold after cleanup.", "Sun", "Inbox", 0))
    src = messageSourceAppend(src, message("m13", "Ava Chen", "KapsuleUI docs", "Mail controls section", "I added a docs section skeleton for the mail controls. Fill in the API list when the slice lands.", "Sun", "Archive", 1))
    src = messageSourceAppend(src, message("m14", "Marcus Webb", "Old patch set v2", "Superseded", "Superseded by v3, keeping for the record.", "Sat", "Archive", 0))
    src = messageSourceAppend(src, message("m15", "Priya Raman", "Receipt", "Expensed already", "Receipt for the team lunch. Already expensed.", "Sat", "Archive", 0))
    src = messageSourceAppend(src, message("m16", "Build Bot", "Nightly build passed", "All backends green", "All backends green after the cache fix.", "Fri", "Archive", 0))
    src = messageSourceAppend(src, message("m17", "Nora Okafor", "Material alpha table", "For the archive", "Old alpha table, archived after the Kryptic Ice rename.", "Fri", "Archive", 1))
    src = messageSourceAppend(src, message("m18", "Me", "Re: Design review notes", "Sent reply", "Replied with the list of open questions.", "Thu", "Sent", 0))
    src = messageSourceAppend(src, message("m19", "Me", "Re: patch set v3", "Sent reply", "Landed both nits in the follow-up.", "Thu", "Sent", 0))
    src = messageSourceAppend(src, message("m20", "Me", "Lunch Friday?", "Sent reply", "Friday works. See you at noon.", "Wed", "Sent", 0))
    src = messageSourceAppend(src, message("m21", "Me", "Release notes draft", "Sent to the list", "Draft release notes sent to the mailing list.", "Wed", "Sent", 0))
    src = messageSourceAppend(src, message("m22", "Me", "Draft: mail controls slice", "Half written", "First slice notes: list, panes, badges. Still to write: tests section.", "Tue", "Drafts", 0))
    src = messageSourceAppend(src, message("m23", "Me", "Draft: demo harness", "Idea parking lot", "Idea: ASCII render of the painted surface so the demo is visible headless.", "Mon", "Drafts", 0))
    src = messageSourceAppend(src, message("m24", "Spam", "You won a prize", "Do not open", "Unsolicited junk, kept only so Trash has a row.", "Mon", "Trash", 0))
    src = messageSourceSetFolders(src, "Inbox,Archive,Sent,Drafts,Trash")
    emit src
}

// The original adapter: the fake inbox as a memory-chain source.
func fakeMailbox() {
    let src = fakeMessageSource()
    let mb = structNew()
    mb = setField(mb, "source", src)
    mb = setField(mb, "folderNames", "Inbox,Archive,Sent,Drafts,Trash")
    mb = setField(mb, "folders", folderListForSource(src, "Inbox,Archive,Sent,Drafts,Trash"))
    emit mb
}

// The same fake mailbox behind the table adapter: a second, different
// source shape proving the controls use only the interface.
func fakeMailboxTable() {
    let mb = fakeMailbox()
    mb = setField(mb, "source", tableSourceFromSource(mailboxSource(mb)))
    emit mb
}

func mailboxSource(mb)  { if mb == "" { emit "" }  emit getField(mb, "source") }
func mailboxFolders(mb) { if mb == "" { emit "" }  emit getField(mb, "folders") }


// ── Thread and grouped views ───────────────────────────────────
//  A grouped view folds a message source into rows by a key: "thread"
//  (normalized subject, so Re:/Fwd: collapse), or any record field name
//  ("sender", "folder", ...). Each group keeps its message indexes so the
//  caller can open it in a message list later.

// Strip leading Re:/Fwd:/Fw: prefixes (case-insensitive) and whitespace.
func _stripThreadPrefix(s) {
    let t = trim(s)
    let changed = 1
    while changed == 1 {
        changed = 0
        let low = toLower(t)
        if startsWith(low, "re:") {
            t = trim(substring(t, 3, len(t)))
            changed = 1
        } else if startsWith(low, "fwd:") {
            t = trim(substring(t, 4, len(t)))
            changed = 1
        } else if startsWith(low, "fw:") {
            t = trim(substring(t, 3, len(t)))
            changed = 1
        }
    }
    emit t
}

// Stable thread identity: lowercased subject without reply/forward prefixes.
func threadKey(m) {
    let s = _stripThreadPrefix(messageSubject(m))
    if s == "" { emit "(no subject)" }
    emit toLower(s)
}

func messageGroupKey(m, mode) {
    if mode == "thread" { emit threadKey(m) }
    if mode == "sender" { emit messageSender(m) }
    if mode == "folder" { emit messageFolder(m) }
    emit "" + getField(m, mode)
}

func messageGroupLabel(m, mode) {
    if mode == "thread" { emit messageSubject(m) }
    if mode == "sender" { emit messageSender(m) }
    if mode == "folder" { emit messageFolder(m) }
    emit "" + getField(m, mode)
}

func group(key, label) {
    let g = structNew()
    g = setField(g, "key", key)
    g = setField(g, "label", label)
    g = setField(g, "count", 0)
    g = setField(g, "unread", 0)
    g = setField(g, "first", 0 - 1)
    g = setField(g, "last", 0 - 1)
    g = setField(g, "indexes", "")
    g = setField(g, "expanded", 0)
    g = setField(g, "next", "")
    emit g
}

func groupKey(g)      { if g == "" { emit "" }  emit getField(g, "key") }
func groupLabel(g)    { if g == "" { emit "" }  emit getField(g, "label") }
func groupCount(g)    { if g == "" { emit 0 }   emit toInt(getField(g, "count")) }
func groupUnread(g)   { if g == "" { emit 0 }   emit toInt(getField(g, "unread")) }
func groupFirst(g)    { if g == "" { emit 0 - 1 }  emit toInt(getField(g, "first")) }
func groupLast(g)     { if g == "" { emit 0 - 1 }  emit toInt(getField(g, "last")) }
func groupIndexes(g)  { if g == "" { emit "" }  emit getField(g, "indexes") }
func groupExpanded(g) { if g == "" { emit 0 }   emit toInt(getField(g, "expanded")) }

func groupListCount(head) {
    let n = 0
    let cur = head
    while cur != "" {
        n += 1
        cur = getField(cur, "next")
    }
    emit n
}

func groupAt(head, i) {
    let cur = head
    let k = 0
    while cur != "" {
        if k == toInt(i) { emit cur }
        cur = getField(cur, "next")
        k += 1
    }
    emit ""
}

func groupFind(head, key) {
    let cur = head
    while cur != "" {
        if getField(cur, "key") == key { emit cur }
        cur = getField(cur, "next")
    }
    emit ""
}

func groupUnreadTotal(head) {
    let n = 0
    let cur = head
    while cur != "" {
        n += toInt(getField(cur, "unread"))
        cur = getField(cur, "next")
    }
    emit n
}

func _groupAccumulate(head, key, index, unread) {
    if head == "" { emit head }
    if getField(head, "key") == key {
        head = setField(head, "count", toInt(getField(head, "count")) + 1)
        head = setField(head, "unread", toInt(getField(head, "unread")) + toInt(unread))
        head = setField(head, "last", toInt(index))
        head = setField(head, "indexes", getField(head, "indexes") + "," + toInt(index))
        emit head
    }
    emit setField(head, "next", _groupAccumulate(getField(head, "next"), key, index, unread))
}

// Fold a source into groups. Order = first appearance in the source.
func groupMessages(src, mode) {
    let groups = ""
    let i = 0
    let n = sourceCount(src)
    while i < n {
        let m = sourceAt(src, i)
        let key = messageGroupKey(m, mode)
        if groupFind(groups, key) == "" {
            let g = group(key, messageGroupLabel(m, mode))
            g = setField(g, "count", 1)
            g = setField(g, "unread", messageUnread(m))
            g = setField(g, "first", i)
            g = setField(g, "last", i)
            g = setField(g, "indexes", "" + i)
            groups = _sourceChainAppend(groups, g)
        } else {
            groups = _groupAccumulate(groups, key, i, messageUnread(m))
        }
        i += 1
    }
    emit groups
}

// Fold a source into groups, keeping only one folder. Indexes stay in the
// full source's coordinate space so actions can address the original source.
func groupMessagesInFolder(src, folderName, mode) {
    let groups = ""
    let i = 0
    let n = sourceCount(src)
    while i < n {
        let m = sourceAt(src, i)
        if messageFolder(m) == folderName {
            let key = messageGroupKey(m, mode)
            if groupFind(groups, key) == "" {
                let g = group(key, messageGroupLabel(m, mode))
                g = setField(g, "count", 1)
                g = setField(g, "unread", messageUnread(m))
                g = setField(g, "first", i)
                g = setField(g, "last", i)
                g = setField(g, "indexes", "" + i)
                groups = _sourceChainAppend(groups, g)
            } else {
                groups = _groupAccumulate(groups, key, i, messageUnread(m))
            }
        }
        i += 1
    }
    emit groups
}

func threadList(src) {
    emit groupMessages(src, "thread")
}

// A source holding only the messages at the given CSV of indexes, in order.
// Kept as the Slice 1 name; the work goes through the interface.
func messageSourceFilter(src, indexesCsv) {
    emit sourceFilter(src, indexesCsv)
}

func _groupSetExpanded(head, key, value) {
    if head == "" { emit head }
    if getField(head, "key") == key {
        emit setField(head, "expanded", toInt(value))
    }
    emit setField(head, "next", _groupSetExpanded(getField(head, "next"), key, value))
}

func groupSetExpanded(head, key, value) {
    emit _groupSetExpanded(head, key, value)
}

func groupToggle(head, key) {
    let g = groupFind(head, key)
    if g == "" { emit head }
    if groupExpanded(g) == 1 { emit _groupSetExpanded(head, key, 0) }
    emit _groupSetExpanded(head, key, 1)
}

// One grouped row: unread badge (tag = unread) and a count chip when the
// group holds more than one message (tag = 100 + count).
func groupRowView(g, i, x, y, width, height, dark) {
    let bg = iceSurface(dark)
    if groupExpanded(g) == 1 { bg = iceRaised(dark) }
    let row = view(x, y, width, height, bg)
    row = setViewTag(row, toInt(i) + 1)
    if groupUnread(g) > 0 {
        let bw = badgeWidth(groupUnread(g))
        row = addSubview(row, badgeView(toInt(width) - bw - 8, (toInt(height) - 16) / 2, groupUnread(g), dark))
    }
    if groupCount(g) > 1 {
        let cw = groupCount(g) * 6
        if cw > 48 { cw = 48 }
        let chip = view(8, toInt(height) / 2 - 2, cw, 4, iceBorder(dark))
        chip = setViewTag(chip, 100 + groupCount(g))
        row = addSubview(row, chip)
    }
    emit row
}

func groupListBuild(head, x, y, width, rowHeight, dark) {
    let rh = toInt(rowHeight)
    if rh < 1 { rh = 1 }
    let n = groupListCount(head)
    let box = view(x, y, width, n * rh, iceSurface(dark))
    let i = n - 1
    while i >= 0 {
        box = addSubview(box, groupRowView(groupAt(head, i), i, 0, i * rh, width, rh, dark))
        i -= 1
    }
    emit box
}

// ── virtualized grouped list ───────────────────────────────────
//  Same window math as the message list, applied to group rows: only the
//  rows inside the viewport (plus overscan) are materialized.

func groupListContentHeight(head, rowHeight) {
    emit groupListCount(head) * toInt(rowHeight)
}

func groupListMaxScroll(head, rowHeight, height) {
    emit _mailMax(0, groupListContentHeight(head, rowHeight) - toInt(height))
}

func groupListScrollClamped(head, rowHeight, height, scroll) {
    emit _mailClamp(scroll, 0, groupListMaxScroll(head, rowHeight, height))
}

func groupListFirstRow(head, height, rowHeight, scroll, overscan) {
    emit _rowWindowFirst(groupListCount(head), rowHeight, groupListScrollClamped(head, rowHeight, height, scroll), overscan)
}

func groupListEndRow(head, height, rowHeight, scroll, overscan) {
    emit _rowWindowEnd(groupListCount(head), rowHeight, height, groupListScrollClamped(head, rowHeight, height, scroll), overscan)
}

func groupListVisibleRows(head, height, rowHeight, scroll, overscan) {
    emit groupListEndRow(head, height, rowHeight, scroll, overscan) - groupListFirstRow(head, height, rowHeight, scroll, overscan)
}

// Rows keep their group index as tag (i + 1); head subview = first visible.
func groupListVirtual(head, x, y, width, height, rowHeight, scroll, overscan, dark) {
    let h = toInt(height)
    if h < 0 { h = 0 }
    let rh = toInt(rowHeight)
    if rh < 1 { rh = 1 }
    let off = groupListScrollClamped(head, rh, h, scroll)
    let first = _rowWindowFirst(groupListCount(head), rh, off, overscan)
    let end = _rowWindowEnd(groupListCount(head), rh, h, off, overscan)
    let box = view(x, y, width, h, iceSurface(dark))
    let i = end - 1
    while i >= first {
        box = addSubview(box, groupRowView(groupAt(head, i), i, 0, i * rh - off, width, rh, dark))
        i -= 1
    }
    emit box
}


// ── Small CSV helpers (compose attachments, token field) ───────

func _csvContains(csv, value) {
    if csv == "" { emit 0 }
    let n = count(csv)
    let i = 0
    while i < n {
        if split(csv, i) == value { emit 1 }
        i += 1
    }
    emit 0
}

func _csvRemove(csv, value) {
    let out = ""
    let n = 0
    if csv != "" { n = count(csv) }
    let i = 0
    while i < n {
        let item = split(csv, i)
        if item != value {
            if out == "" {
                out = item
            } else {
                out = out + "," + item
            }
        }
        i += 1
    }
    emit out
}

func _csvDropLast(csv) {
    if csv == "" { emit "" }
    let n = count(csv)
    if n <= 1 { emit "" }
    let out = split(csv, 0)
    let i = 1
    while i < n - 1 {
        out = out + "," + split(csv, i)
        i += 1
    }
    emit out
}


// ── Rich compose and edit control ──────────────────────────────
//  Header fields (to/cc/bcc/subject), an editable body with a caret,
//  style spans (bold/italic/code/quote), attachments, undo/redo, and
//  validation. Spans are a flat CSV of start,end,styleCode triples so
//  snapshots stay scalar and safe to restore.

func _styleCode(style) {
    if style == "bold" { emit 1 }
    if style == "italic" { emit 2 }
    if style == "code" { emit 3 }
    if style == "quote" { emit 4 }
    emit 0
}

func _styleName(code) {
    if toInt(code) == 1 { emit "bold" }
    if toInt(code) == 2 { emit "italic" }
    if toInt(code) == 3 { emit "code" }
    if toInt(code) == 4 { emit "quote" }
    emit "plain"
}

func _spanCount(spans) {
    if spans == "" { emit 0 }
    emit count(spans) / 3
}

func _spanAppend(out, s, e, code) {
    if toInt(e) <= toInt(s) { emit out }
    if out == "" { emit toInt(s) + "," + toInt(e) + "," + toInt(code) }
    emit out + "," + toInt(s) + "," + toInt(e) + "," + toInt(code)
}

func _spanAdd(spans, start, end, code) {
    if toInt(code) == 0 { emit spans }
    emit _spanAppend(spans, start, end, code)
}

func _spanShift(spans, at, delta) {
    let out = ""
    let n = _spanCount(spans)
    let i = 0
    while i < n {
        let s = toInt(split(spans, i * 3))
        let e = toInt(split(spans, i * 3 + 1))
        let code = split(spans, i * 3 + 2)
        if s >= toInt(at) { s += toInt(delta) }
        if e >= toInt(at) { e += toInt(delta) }
        out = _spanAppend(out, s, e, code)
        i += 1
    }
    emit out
}

// Remove [ds, de) from every span, clamping overlaps.
func _spanDelete(spans, ds, de) {
    let out = ""
    let n = _spanCount(spans)
    let i = 0
    while i < n {
        let s = toInt(split(spans, i * 3))
        let e = toInt(split(spans, i * 3 + 1))
        let code = split(spans, i * 3 + 2)
        let ns = s
        let ne = e
        if e <= toInt(ds) {
            ns = s
            ne = e
        } else if s >= toInt(de) {
            ns = s - (toInt(de) - toInt(ds))
            ne = e - (toInt(de) - toInt(ds))
        } else {
            ns = s
            if ns > toInt(ds) { ns = toInt(ds) }
            ne = e
            if ne > toInt(de) { ne = e - (toInt(de) - toInt(ds)) }
        }
        out = _spanAppend(out, ns, ne, code)
        i += 1
    }
    emit out
}

func compose() {
    let c = structNew()
    c = setField(c, "to", "")
    c = setField(c, "cc", "")
    c = setField(c, "bcc", "")
    c = setField(c, "subject", "")
    c = setField(c, "body", "")
    c = setField(c, "cursor", 0)
    c = setField(c, "style", "plain")
    c = setField(c, "spans", "")
    c = setField(c, "attachments", "")
    c = setField(c, "undo", "")
    c = setField(c, "redo", "")
    c = setField(c, "dirty", 0)
    emit c
}

func composeTo(c)            { if c == "" { emit "" }  emit getField(c, "to") }
func composeCc(c)            { if c == "" { emit "" }  emit getField(c, "cc") }
func composeBcc(c)           { if c == "" { emit "" }  emit getField(c, "bcc") }
func composeSubject(c)       { if c == "" { emit "" }  emit getField(c, "subject") }
func composeBody(c)          { if c == "" { emit "" }  emit getField(c, "body") }
func composeCursor(c)        { if c == "" { emit 0 }   emit toInt(getField(c, "cursor")) }
func composeStyle(c)         { if c == "" { emit "plain" }  emit getField(c, "style") }
func composeSpans(c)         { if c == "" { emit "" }  emit getField(c, "spans") }
func composeAttachments(c)   { if c == "" { emit "" }  emit getField(c, "attachments") }
func composeDirty(c)         { if c == "" { emit 0 }   emit toInt(getField(c, "dirty")) }

func composeAttachmentCount(c) {
    let a = composeAttachments(c)
    if a == "" { emit 0 }
    emit count(a)
}

func composeUndoDepth(c) {
    let n = 0
    let cur = getField(c, "undo")
    while cur != "" {
        n += 1
        cur = getField(cur, "next")
    }
    emit n
}

func composeRedoDepth(c) {
    let n = 0
    let cur = getField(c, "redo")
    while cur != "" {
        n += 1
        cur = getField(cur, "next")
    }
    emit n
}

func composeSetTo(c, addr)      { emit setField(c, "to", addr) }
func composeSetCc(c, addr)      { emit setField(c, "cc", addr) }
func composeSetBcc(c, addr)     { emit setField(c, "bcc", addr) }
func composeSetSubject(c, subj) { emit setField(c, "subject", subj) }

// Replacing the body resets the caret and the style spans.
func composeSetBody(c, text) {
    c = setField(c, "body", text)
    c = setField(c, "cursor", len(text))
    c = setField(c, "spans", "")
    emit c
}

func composeSetCursor(c, pos) {
    emit setField(c, "cursor", _mailClamp(pos, 0, len(composeBody(c))))
}

func composeMoveCursor(c, delta) {
    emit composeSetCursor(c, composeCursor(c) + toInt(delta))
}

func composeSetStyle(c, style) {
    emit setField(c, "style", style)
}

func composeToggleStyle(c, style) {
    if composeStyle(c) == style { emit composeSetStyle(c, "plain") }
    emit composeSetStyle(c, style)
}

func _composeSnapshot(c) {
    let s = structNew()
    s = setField(s, "body", composeBody(c))
    s = setField(s, "cursor", composeCursor(c))
    s = setField(s, "style", composeStyle(c))
    s = setField(s, "spans", composeSpans(c))
    s = setField(s, "next", "")
    emit s
}

func _composeRestore(c, snap) {
    c = setField(c, "body", getField(snap, "body"))
    c = setField(c, "cursor", getField(snap, "cursor"))
    c = setField(c, "style", getField(snap, "style"))
    c = setField(c, "spans", getField(snap, "spans"))
    emit c
}

func _composePushUndo(c) {
    let snap = _composeSnapshot(c)
    snap = setField(snap, "next", getField(c, "undo"))
    c = setField(c, "undo", snap)
    c = setField(c, "redo", "")
    emit c
}

func composeUndo(c) {
    let head = getField(c, "undo")
    if head == "" { emit c }
    let redo = _composeSnapshot(c)
    redo = setField(redo, "next", getField(c, "redo"))
    c = _composeRestore(c, head)
    c = setField(c, "undo", getField(head, "next"))
    c = setField(c, "redo", redo)
    c = setField(c, "dirty", 1)
    emit c
}

func composeRedo(c) {
    let head = getField(c, "redo")
    if head == "" { emit c }
    let undo = _composeSnapshot(c)
    undo = setField(undo, "next", getField(c, "undo"))
    c = _composeRestore(c, head)
    c = setField(c, "redo", getField(head, "next"))
    c = setField(c, "undo", undo)
    c = setField(c, "dirty", 1)
    emit c
}

func composeInsert(c, text) {
    let ins = "" + text
    if ins == "" { emit c }
    let pos = composeCursor(c)
    let body = composeBody(c)
    c = _composePushUndo(c)
    let spans = _spanShift(composeSpans(c), pos, len(ins))
    spans = _spanAdd(spans, pos, pos + len(ins), _styleCode(composeStyle(c)))
    c = setField(c, "body", substring(body, 0, pos) + ins + substring(body, pos, len(body)))
    c = setField(c, "cursor", pos + len(ins))
    c = setField(c, "spans", spans)
    c = setField(c, "dirty", 1)
    emit c
}

func composeBackspace(c) {
    let pos = composeCursor(c)
    if pos <= 0 { emit c }
    let body = composeBody(c)
    c = _composePushUndo(c)
    let spans = _spanDelete(composeSpans(c), pos - 1, pos)
    c = setField(c, "body", substring(body, 0, pos - 1) + substring(body, pos, len(body)))
    c = setField(c, "cursor", pos - 1)
    c = setField(c, "spans", spans)
    c = setField(c, "dirty", 1)
    emit c
}

func composeDelete(c) {
    let pos = composeCursor(c)
    let body = composeBody(c)
    if pos >= len(body) { emit c }
    c = _composePushUndo(c)
    let spans = _spanDelete(composeSpans(c), pos, pos + 1)
    c = setField(c, "body", substring(body, 0, pos) + substring(body, pos + 1, len(body)))
    c = setField(c, "spans", spans)
    c = setField(c, "dirty", 1)
    emit c
}

// Style covering a body offset (last span wins); "plain" when none.
func composeSpanAt(c, pos) {
    let spans = composeSpans(c)
    let n = _spanCount(spans)
    let i = 0
    let code = 0
    while i < n {
        let s = toInt(split(spans, i * 3))
        let e = toInt(split(spans, i * 3 + 1))
        if toInt(pos) >= s && toInt(pos) < e { code = toInt(split(spans, i * 3 + 2)) }
        i += 1
    }
    emit _styleName(code)
}

func composeAddAttachment(c, name) {
    if name == "" { emit c }
    let a = composeAttachments(c)
    if a == "" {
        c = setField(c, "attachments", name)
    } else {
        if _csvContains(a, name) == 1 { emit c }
        c = setField(c, "attachments", a + "," + name)
    }
    c = setField(c, "dirty", 1)
    emit c
}

func composeRemoveAttachment(c, name) {
    c = setField(c, "attachments", _csvRemove(composeAttachments(c), name))
    c = setField(c, "dirty", 1)
    emit c
}

// "" when sendable, otherwise the first problem.
func composeError(c) {
    if trim(composeTo(c)) == "" { emit "Add at least one recipient" }
    if trim(composeSubject(c)) == "" { emit "Add a subject" }
    if trim(composeBody(c)) == "" { emit "Write a message" }
    emit ""
}

func composeValid(c) {
    if composeError(c) == "" { emit 1 }
    emit 0
}

// Draft record for the outbox / Drafts folder, using the Slice 1 contract.
func composeToMessage(c) {
    let body = composeBody(c)
    let preview = body
    if len(body) > 40 { preview = substring(body, 0, 40) }
    emit message("draft", "Me", composeSubject(c), preview, body, "now", "Drafts", 0)
}

func composeViewHeight(c) {
    emit 236 + composeAttachmentCount(c) * 24
}

// Compose view: header rows (tags 1-4), body (5) with caret (50),
// toolbar (6) with style swatch (60), attachment chips (10+i).
func composeView(c, x, y, w, dark) {
    let box = view(x, y, w, composeViewHeight(c), iceSurface(dark))
    let i = composeAttachmentCount(c) - 1
    while i >= 0 {
        let chip = view(8, 240 + i * 24, 80, 16, iceRaised(dark))
        chip = setViewTag(chip, 10 + i)
        box = addSubview(box, chip)
        i -= 1
    }
    let swatch = view(8, 214, 16, 16, iceBorder(dark))
    if composeStyle(c) != "plain" { swatch = setViewBg(swatch, iceAccent(dark)) }
    swatch = setViewTag(swatch, 60)
    let toolbar = view(0, 208, w, 28, iceRaised(dark))
    toolbar = setViewTag(toolbar, 6)
    toolbar = addSubview(toolbar, swatch)
    box = addSubview(box, toolbar)

    let body = view(0, 112, w, 96, iceWindowBg(dark))
    body = setViewTag(body, 5)
    let caretX = composeCursor(c) * 7
    if caretX > toInt(w) - 2 { caretX = toInt(w) - 2 }
    let caret = view(caretX, 8, 1, 16, iceAccent(dark))
    caret = setViewTag(caret, 50)
    body = addSubview(body, caret)
    box = addSubview(box, body)

    let subject = view(0, 84, w, 28, iceRaised(dark))
    subject = setViewTag(subject, 4)
    if composeSubject(c) != "" { subject = addSubview(subject, view(8, 8, 40, 12, iceSelection(dark))) }
    box = addSubview(box, subject)

    let bcc = view(0, 56, w, 28, iceRaised(dark))
    bcc = setViewTag(bcc, 3)
    if composeBcc(c) != "" { bcc = addSubview(bcc, view(8, 8, 40, 12, iceSelection(dark))) }
    box = addSubview(box, bcc)

    let cc = view(0, 28, w, 28, iceRaised(dark))
    cc = setViewTag(cc, 2)
    if composeCc(c) != "" { cc = addSubview(cc, view(8, 8, 40, 12, iceSelection(dark))) }
    box = addSubview(box, cc)

    let to = view(0, 0, w, 28, iceRaised(dark))
    to = setViewTag(to, 1)
    if composeTo(c) != "" { to = addSubview(to, view(8, 8, 40, 12, iceSelection(dark))) }
    box = addSubview(box, to)

    emit box
}


// ── Address token field with autocomplete ──────────────────────
//  Contacts are a chain of { name, address, next }. The field holds the
//  committed tokens (CSV), the text being typed, and the current
//  suggestion list (CSV of addresses), rebuilt on every input change.

func contact(name, address) {
    let c = structNew()
    c = setField(c, "name", name)
    c = setField(c, "address", address)
    c = setField(c, "next", "")
    emit c
}

func contactName(c)    { if c == "" { emit "" }  emit getField(c, "name") }
func contactAddress(c) { if c == "" { emit "" }  emit getField(c, "address") }

func contactListAppend(head, c) {
    emit _sourceChainAppend(head, c)
}

func contactListCount(head) {
    let n = 0
    let cur = head
    while cur != "" {
        n += 1
        cur = getField(cur, "next")
    }
    emit n
}

func contactAt(head, i) {
    let cur = head
    let k = 0
    while cur != "" {
        if k == toInt(i) { emit cur }
        cur = getField(cur, "next")
        k += 1
    }
    emit ""
}

func contactFindByAddress(head, address) {
    let cur = head
    while cur != "" {
        if getField(cur, "address") == address { emit cur }
        cur = getField(cur, "next")
    }
    emit ""
}

func fakeContacts() {
    let head = ""
    head = contactListAppend(head, contact("Ava Chen", "ava@example.com"))
    head = contactListAppend(head, contact("Marcus Webb", "marcus@example.com"))
    head = contactListAppend(head, contact("Priya Raman", "priya@example.com"))
    head = contactListAppend(head, contact("Nora Okafor", "nora@example.com"))
    head = contactListAppend(head, contact("Sam Lee", "sam@example.com"))
    head = contactListAppend(head, contact("Imani Brooks", "imani@example.com"))
    emit head
}

func tokenField() {
    let tf = structNew()
    tf = setField(tf, "tokens", "")
    tf = setField(tf, "input", "")
    tf = setField(tf, "suggestions", "")
    emit tf
}

func tokenFieldTokens(tf)      { if tf == "" { emit "" }  emit getField(tf, "tokens") }
func tokenFieldInput(tf)       { if tf == "" { emit "" }  emit getField(tf, "input") }
func tokenFieldSuggestions(tf) { if tf == "" { emit "" }  emit getField(tf, "suggestions") }

func tokenFieldCount(tf) {
    let t = tokenFieldTokens(tf)
    if t == "" { emit 0 }
    emit count(t)
}

func tokenFieldSuggestionCount(tf) {
    let s = tokenFieldSuggestions(tf)
    if s == "" { emit 0 }
    emit count(s)
}

func tokenFieldSuggestionAt(tf, i) {
    let s = tokenFieldSuggestions(tf)
    if s == "" { emit "" }
    emit split(s, i)
}

func tokenFieldClearInput(tf) {
    tf = setField(tf, "input", "")
    tf = setField(tf, "suggestions", "")
    emit tf
}

// Type text: rebuild suggestions by case-insensitive prefix on address or
// display name, capped at five.
func tokenFieldSetInput(tf, text, contacts) {
    tf = setField(tf, "input", text)
    let q = toLower(trim(text))
    let out = ""
    let n = 0
    if q != "" {
        let cur = contacts
        while cur != "" {
            if n < 5 {
                let name = toLower(contactName(cur))
                let addr = toLower(contactAddress(cur))
                if startsWith(addr, q) || startsWith(name, q) {
                    if out == "" {
                        out = contactAddress(cur)
                    } else {
                        out = out + "," + contactAddress(cur)
                    }
                    n += 1
                }
            }
            cur = getField(cur, "next")
        }
    }
    tf = setField(tf, "suggestions", out)
    emit tf
}

func tokenFieldAdd(tf, address) {
    let a = trim(address)
    if a == "" { emit tf }
    let tokens = tokenFieldTokens(tf)
    if _csvContains(tokens, a) == 1 { emit tf }
    if tokens == "" {
        tf = setField(tf, "tokens", a)
    } else {
        tf = setField(tf, "tokens", tokens + "," + a)
    }
    emit tf
}

// Commit the first suggestion, else the raw input; clear the editor.
func tokenFieldAccept(tf) {
    if tokenFieldSuggestionCount(tf) > 0 {
        tf = tokenFieldAdd(tf, tokenFieldSuggestionAt(tf, 0))
    } else {
        tf = tokenFieldAdd(tf, tokenFieldInput(tf))
    }
    emit tokenFieldClearInput(tf)
}

func tokenFieldCommit(tf) {
    tf = tokenFieldAdd(tf, tokenFieldInput(tf))
    emit tokenFieldClearInput(tf)
}

func tokenFieldRemoveLast(tf) {
    tf = setField(tf, "tokens", _csvDropLast(tokenFieldTokens(tf)))
    emit tf
}

func tokenFieldRemove(tf, address) {
    tf = setField(tf, "tokens", _csvRemove(tokenFieldTokens(tf), address))
    emit tf
}

func tokenFieldViewHeight(tf) {
    emit 36 + tokenFieldSuggestionCount(tf) * 24
}

// Chips (tags 1..n), caret (90), suggestion popup rows (100+j).
func tokenFieldView(tf, x, y, w, dark) {
    let box = view(x, y, w, tokenFieldViewHeight(tf), iceSurface(dark))
    let n = tokenFieldSuggestionCount(tf)
    let j = n - 1
    while j >= 0 {
        let bg = iceRaised(dark)
        if j == 0 { bg = iceSelection(dark) }
        let row = view(0, 36 + j * 24, w, 24, bg)
        row = setViewTag(row, 100 + j)
        box = addSubview(box, row)
        j -= 1
    }
    let inputX = 8 + tokenFieldCount(tf) * 94 + len(tokenFieldInput(tf)) * 7
    let caret = view(inputX, 12, 1, 12, iceAccent(dark))
    caret = setViewTag(caret, 90)
    box = addSubview(box, caret)
    let i = tokenFieldCount(tf) - 1
    while i >= 0 {
        let chip = view(8 + i * 94, 10, 90, 16, iceRaised(dark))
        chip = setViewTag(chip, i + 1)
        box = addSubview(box, chip)
        i -= 1
    }
    emit box
}


// ── Search control with filter chips ──────────────────────────
//  Query matches case-insensitively across sender, subject, preview and
//  body. Every active chip must also match: a chip is a field name plus
//  the required value ("unread" = "1", "folder" = "Inbox", ...).

func searchChip(key, label, fieldName, value) {
    let ch = structNew()
    ch = setField(ch, "key", key)
    ch = setField(ch, "label", label)
    ch = setField(ch, "field", fieldName)
    ch = setField(ch, "value", value)
    ch = setField(ch, "active", 0)
    ch = setField(ch, "next", "")
    emit ch
}

func searchChipKey(ch)    { if ch == "" { emit "" }  emit getField(ch, "key") }
func searchChipLabel(ch)  { if ch == "" { emit "" }  emit getField(ch, "label") }
func searchChipField(ch)  { if ch == "" { emit "" }  emit getField(ch, "field") }
func searchChipValue(ch)  { if ch == "" { emit "" }  emit getField(ch, "value") }
func searchChipActive(ch){ if ch == "" { emit 0 }   emit toInt(getField(ch, "active")) }

func searchControl() {
    let s = structNew()
    s = setField(s, "query", "")
    s = setField(s, "chips", "")
    emit s
}

func searchQuery(s)  { if s == "" { emit "" }  emit getField(s, "query") }
func searchChips(s)  { if s == "" { emit "" }  emit getField(s, "chips") }

func searchChipCount(s) {
    let n = 0
    let cur = searchChips(s)
    while cur != "" {
        n += 1
        cur = getField(cur, "next")
    }
    emit n
}

func searchChipAt(s, i) {
    let cur = searchChips(s)
    let k = 0
    while cur != "" {
        if k == toInt(i) { emit cur }
        cur = getField(cur, "next")
        k += 1
    }
    emit ""
}

func searchChipFind(s, key) {
    let cur = searchChips(s)
    while cur != "" {
        if getField(cur, "key") == key { emit cur }
        cur = getField(cur, "next")
    }
    emit ""
}

func searchChipIsActive(s, key) {
    emit searchChipActive(searchChipFind(s, key))
}

func searchAddChip(s, key, label, fieldName, value) {
    let chips = _sourceChainAppend(searchChips(s), searchChip(key, label, fieldName, value))
    emit setField(s, "chips", chips)
}

func _searchSetActive(head, key, value) {
    if head == "" { emit head }
    if getField(head, "key") == key {
        emit setField(head, "active", toInt(value))
    }
    emit setField(head, "next", _searchSetActive(getField(head, "next"), key, value))
}

func searchToggleChip(s, key) {
    let ch = searchChipFind(s, key)
    if ch == "" { emit s }
    let next = 1
    if searchChipActive(ch) == 1 { next = 0 }
    emit setField(s, "chips", _searchSetActive(searchChips(s), key, next))
}

func searchSetQuery(s, q) {
    emit setField(s, "query", q)
}

// 1 when the message matches the query and every active chip.
func searchMatch(m, q, chips) {
    let query = toLower(trim(q))
    if query != "" {
        let hay = toLower(messageSender(m) + " " + messageSubject(m) + " " + messagePreview(m) + " " + messageBody(m))
        if contains(hay, query) {
            // matched the query
        } else {
            emit 0
        }
    }
    let cur = chips
    while cur != "" {
        if toInt(getField(cur, "active")) == 1 {
            let have = "" + getField(m, getField(cur, "field"))
            if have != getField(cur, "value") { emit 0 }
        }
        cur = getField(cur, "next")
    }
    emit 1
}

// CSV of matching message indexes, in source order.
func searchResults(s, src) {
    let out = ""
    let i = 0
    let n = sourceCount(src)
    while i < n {
        if searchMatch(sourceAt(src, i), searchQuery(s), searchChips(s)) == 1 {
            if out == "" {
                out = "" + i
            } else {
                out = out + "," + i
            }
        }
        i += 1
    }
    emit out
}

func searchResultCount(s, src) {
    let r = searchResults(s, src)
    if r == "" { emit 0 }
    emit count(r)
}

func searchResultAt(s, src, i) {
    let r = searchResults(s, src)
    if r == "" { emit 0 - 1 }
    emit toInt(split(r, i))
}

// x offset of chip j (chips keep their list order left to right).
func _searchChipOffset(s, j) {
    let x = 8
    let i = 0
    while i < toInt(j) {
        x += len(searchChipLabel(searchChipAt(s, i))) * 7 + 16 + 6
        i += 1
    }
    emit x
}

// Search bar: query row (tag 1, caret 2), chip row (tags 10+i), result
// badge (tag 200, width encodes the count).
func searchViewHeight(s, src) {
    emit 64
}

func searchView(s, src, x, y, w, dark) {
    let box = view(x, y, w, 64, iceSurface(dark))
    let n = searchResultCount(s, src)
    let bw = badgeWidth(n)
    let badge = view(toInt(w) - bw - 8, 6, bw, 16, iceRaised(dark))
    if n > 0 { badge = setViewBg(badge, iceAccent(dark)) }
    badge = setViewTag(badge, 200)

    let j = searchChipCount(s) - 1
    while j >= 0 {
        let ch = searchChipAt(s, j)
        let cw = len(searchChipLabel(ch)) * 7 + 16
        let chip = view(_searchChipOffset(s, j), 32, cw, 16, iceRaised(dark))
        if searchChipActive(ch) == 1 { chip = setViewBg(chip, iceAccent(dark)) }
        chip = setViewTag(chip, 10 + j)
        box = addSubview(box, chip)
        j -= 1
    }

    let caret = view(8 + len(searchQuery(s)) * 7, 8, 1, 14, iceAccent(dark))
    caret = setViewTag(caret, 2)
    let field = view(0, 0, w, 28, iceRaised(dark))
    field = setViewTag(field, 1)
    field = addSubview(field, caret)
    field = addSubview(field, badge)
    box = addSubview(box, field)
    emit box
}


// ── Swipe actions on thread rows ───────────────────────────────
//  A swipe list owns a grouped thread list plus the open row and its
//  horizontal offset. Performing an action is wired through the same
//  message source interface: the row's message indexes are updated in the
//  source (unread / folder), then the thread list is rebuilt from it.
//  Fake data only; no account, network, or IMAP code lives here.

func swipeAction(key, label, tone) {
    let a = structNew()
    a = setField(a, "key", key)
    a = setField(a, "label", label)
    a = setField(a, "tone", tone)
    a = setField(a, "width", 64)
    a = setField(a, "next", "")
    emit a
}

func swipeActionKey(a)   { if a == "" { emit "" }  emit getField(a, "key") }
func swipeActionLabel(a) { if a == "" { emit "" }  emit getField(a, "label") }
func swipeActionTone(a)  { if a == "" { emit "" }  emit getField(a, "tone") }
func swipeActionWidth(a) { if a == "" { emit 0 }   emit toInt(getField(a, "width")) }

func swipeActionCount(head) {
    let n = 0
    let cur = head
    while cur != "" {
        n += 1
        cur = getField(cur, "next")
    }
    emit n
}

func swipeActionAt(head, i) {
    let cur = head
    let k = 0
    while cur != "" {
        if k == toInt(i) { emit cur }
        cur = getField(cur, "next")
        k += 1
    }
    emit ""
}

func swipeActionFind(head, key) {
    let cur = head
    while cur != "" {
        if getField(cur, "key") == key { emit cur }
        cur = getField(cur, "next")
    }
    emit ""
}

func swipeActionTotal(head) {
    let n = 0
    let cur = head
    while cur != "" {
        n += toInt(getField(cur, "width"))
        cur = getField(cur, "next")
    }
    emit n
}

// Read / Archive / Trash - the mail actions this slice proves.
func defaultSwipeActions() {
    let head = ""
    head = _sourceChainAppend(head, swipeAction("read", "Read", "accent"))
    head = _sourceChainAppend(head, swipeAction("archive", "Archive", "neutral"))
    head = _sourceChainAppend(head, swipeAction("trash", "Trash", "danger"))
    emit head
}

// ── source record updates (the interface hook the actions use) ──

// Rebuild the chain from `node`, replacing one field at index `target`.
// Result: { node, hit }.
func _sourceUpdateField(node, target, fieldName, value, pos) {
    let r = structNew()
    if node == "" {
        r = setField(r, "node", "")
        r = setField(r, "hit", 0)
        emit r
    }
    let hit = 0
    if toInt(pos) == toInt(target) {
        node = setField(node, fieldName, value)
        hit = 1
    }
    let tail = _sourceUpdateField(getField(node, "next"), target, fieldName, value, toInt(pos) + 1)
    node = setField(node, "next", getField(tail, "node"))
    if getField(tail, "hit") == 1 { hit = 1 }
    r = setField(r, "node", node)
    r = setField(r, "hit", hit)
    emit r
}

// Update a field on every message at the given CSV of indexes. The source
// is owned by the caller; returns it for reassignment.
func messageSourceUpdateField(src, indexesCsv, fieldName, value) {
    let out = src
    if indexesCsv == "" { emit out }
    let n = count(indexesCsv)
    let i = 0
    while i < n {
        let res = _sourceUpdateField(getField(out, "head"), toInt(split(indexesCsv, i)), fieldName, value, 0)
        out = setField(out, "head", getField(res, "node"))
        i += 1
    }
    emit out
}

// ── swipe list state ──────────────────────────────────────────

func swipeList(src, mode, rowHeight, width) {
    let rh = toInt(rowHeight)
    if rh < 1 { rh = 1 }
    let w = toInt(width)
    if w < 1 { w = 1 }
    let s = structNew()
    s = setField(s, "source", src)
    s = setField(s, "mode", mode)
    s = setField(s, "rowHeight", rh)
    s = setField(s, "width", w)
    s = setField(s, "groups", groupMessages(src, mode))
    s = setField(s, "actions", defaultSwipeActions())
    s = setField(s, "openIndex", 0 - 1)
    s = setField(s, "offset", 0)
    s = setField(s, "log", "")
    s = setField(s, "lastAction", "")
    emit s
}

// Folder-scoped swipe list: groups only one folder but keeps indexes in the
// full source, so actions update the app's real source.
func swipeListInFolder(src, folderName, mode, rowHeight, width) {
    let rh = toInt(rowHeight)
    if rh < 1 { rh = 1 }
    let w = toInt(width)
    if w < 1 { w = 1 }
    let s = structNew()
    s = setField(s, "source", src)
    s = setField(s, "mode", mode)
    s = setField(s, "folder", folderName)
    s = setField(s, "rowHeight", rh)
    s = setField(s, "width", w)
    s = setField(s, "groups", groupMessagesInFolder(src, folderName, mode))
    s = setField(s, "actions", defaultSwipeActions())
    s = setField(s, "openIndex", 0 - 1)
    s = setField(s, "offset", 0)
    s = setField(s, "log", "")
    s = setField(s, "lastAction", "")
    emit s
}

func swipeSource(s)     { if s == "" { emit "" }  emit getField(s, "source") }
func swipeMode(s)       { if s == "" { emit "" }  emit getField(s, "mode") }
func swipeGroups(s)     { if s == "" { emit "" }  emit getField(s, "groups") }
func swipeActions(s)    { if s == "" { emit "" }  emit getField(s, "actions") }
func swipeRowHeight(s)  { if s == "" { emit 0 }   emit toInt(getField(s, "rowHeight")) }
func swipeListWidth(s)  { if s == "" { emit 0 }   emit toInt(getField(s, "width")) }
func swipeOpenIndex(s)  { if s == "" { emit 0 - 1 }  emit toInt(getField(s, "openIndex")) }
func swipeOffset(s)     { if s == "" { emit 0 }   emit toInt(getField(s, "offset")) }
func swipeLog(s)        { if s == "" { emit "" }  emit getField(s, "log") }
func swipeLastAction(s) { if s == "" { emit "" }  emit getField(s, "lastAction") }

func swipeRowCount(s) {
    emit groupListCount(swipeGroups(s))
}

func swipeTotalActionWidth(s) {
    emit swipeActionTotal(swipeActions(s))
}

// ── gestures ─────────────────────────────────────────────────

func swipeBegin(s, index) {
    let n = swipeRowCount(s)
    if n <= 0 { emit s }
    s = setField(s, "openIndex", _mailClamp(index, 0, n - 1))
    s = setField(s, "offset", 0)
    emit s
}

func swipeSetOffset(s, off) {
    if swipeOpenIndex(s) < 0 { emit s }
    emit setField(s, "offset", _mailClamp(off, 0, swipeTotalActionWidth(s)))
}

func swipeMove(s, dx) {
    emit swipeSetOffset(s, swipeOffset(s) + toInt(dx))
}

// Snap: past half the strip stays open, otherwise closes.
func swipeEnd(s) {
    if swipeOpenIndex(s) < 0 { emit s }
    if swipeOffset(s) >= swipeTotalActionWidth(s) / 2 {
        emit setField(s, "offset", swipeTotalActionWidth(s))
    } else {
        emit swipeClose(s)
    }
}

func swipeOpen(s, index) {
    s = swipeBegin(s, index)
    emit setField(s, "offset", swipeTotalActionWidth(s))
}

func swipeClose(s) {
    s = setField(s, "openIndex", 0 - 1)
    emit setField(s, "offset", 0)
}

// ── action geometry + hit testing ─────────────────────────────

func _swipeActionOffset(head, ai) {
    let x = 0
    let cur = head
    let i = 0
    while cur != "" && i < toInt(ai) {
        x += toInt(getField(cur, "width"))
        cur = getField(cur, "next")
        i += 1
    }
    emit x
}

// Action strip is anchored to the right edge; the row content slides over it.
func swipeActionRect(s, ai) {
    let a = swipeActionAt(swipeActions(s), ai)
    let x = swipeListWidth(s) - swipeTotalActionWidth(s) + _swipeActionOffset(swipeActions(s), ai)
    emit rect(x, 0, swipeActionWidth(a), swipeRowHeight(s))
}

// Action index under px on a row, or -1 when the content still covers it.
func swipeHitAction(s, rowIndex, px) {
    if swipeOpenIndex(s) != toInt(rowIndex) { emit 0 - 1 }
    if toInt(px) < swipeListWidth(s) - swipeOffset(s) { emit 0 - 1 }
    let x = toInt(px) - (swipeListWidth(s) - swipeTotalActionWidth(s))
    if x < 0 { emit 0 - 1 }
    let cur = swipeActions(s)
    let i = 0
    let acc = 0
    while cur != "" {
        let w = toInt(getField(cur, "width"))
        if x >= acc && x < acc + w { emit i }
        acc += w
        cur = getField(cur, "next")
        i += 1
    }
    emit 0 - 1
}

// ── perform (source-interface wired) ─────────────────────────

func swipePerform(s, actionKey) {
    let oi = swipeOpenIndex(s)
    if oi < 0 { emit s }
    let g = groupAt(swipeGroups(s), oi)
    if g == "" { emit s }
    let known = 0
    if actionKey == "read" || actionKey == "unread" || actionKey == "archive" || actionKey == "trash" { known = 1 }
    if known == 0 { emit s }
    let idx = groupIndexes(g)
    let src = swipeSource(s)
    let n = count(idx)
    let i = 0
    while i < n {
        let id = messageId(sourceAt(src, toInt(split(idx, i))))
        if actionKey == "read" {
            src = sourceMarkRead(src, id, 0)
        } else if actionKey == "unread" {
            src = sourceMarkRead(src, id, 1)
        } else if actionKey == "archive" {
            src = sourceMove(src, id, "Archive")
        } else {
            src = sourceMove(src, id, "Trash")
        }
        i += 1
    }
    s = setField(s, "source", src)
    s = setField(s, "groups", groupMessages(src, swipeMode(s)))
    let log = swipeLog(s)
    if log == "" {
        s = setField(s, "log", "" + oi + ":" + actionKey)
    } else {
        s = setField(s, "log", log + "," + oi + ":" + actionKey)
    }
    s = setField(s, "lastAction", actionKey)
    s = setField(s, "openIndex", 0 - 1)
    s = setField(s, "offset", 0)
    emit s
}

// ── swipe row views ──────────────────────────────────────────

func _swipeToneColor(tone, dark) {
    if tone == "accent" { emit iceAccent(dark) }
    if tone == "neutral" { emit iceBorder(dark) }
    if tone == "danger" { emit colorRGB(190, 70, 70) }
    emit iceRaised(dark)
}

func swipeContentWidth(s, i) {
    if swipeOpenIndex(s) == toInt(i) { emit swipeListWidth(s) - swipeOffset(s) }
    emit swipeListWidth(s)
}

func swipeRowBg(s, i, dark) {
    if swipeOpenIndex(s) == toInt(i) { emit iceRaised(dark) }
    emit iceSurface(dark)
}

// Row tag = index + 1, content tag = 100 + index, action tags = 200 + ai.
func swipeRowView(s, i, dark) {
    let h = swipeRowHeight(s)
    let row = view(0, toInt(i) * h, swipeListWidth(s), h, iceSurface(dark))
    row = setViewTag(row, toInt(i) + 1)
    if swipeOpenIndex(s) == toInt(i) {
        let ai = swipeActionCount(swipeActions(s)) - 1
        while ai >= 0 {
            let ar = swipeActionRect(s, ai)
            let btn = view(rectOriginX(ar), rectOriginY(ar), rectWidth(ar), rectHeight(ar), _swipeToneColor(swipeActionTone(swipeActionAt(swipeActions(s), ai)), dark))
            btn = setViewTag(btn, 200 + ai)
            row = addSubview(row, btn)
            ai -= 1
        }
    }
    let cw = swipeContentWidth(s, i)
    let content = view(0, 0, cw, h, swipeRowBg(s, i, dark))
    content = setViewTag(content, 100 + toInt(i))
    let g = groupAt(swipeGroups(s), i)
    if groupUnread(g) > 0 {
        let bw = badgeWidth(groupUnread(g))
        content = addSubview(content, badgeView(cw - bw - 8, (h - 16) / 2, groupUnread(g), dark))
    }
    row = addSubview(row, content)
    emit row
}

func swipeListBuild(s, x, y, dark) {
    let box = view(x, y, swipeListWidth(s), swipeRowCount(s) * swipeRowHeight(s), iceWindowBg(dark))
    let i = swipeRowCount(s) - 1
    while i >= 0 {
        box = addSubview(box, swipeRowView(s, i, dark))
        i -= 1
    }
    emit box
}


// ── Mail app shell ─────────────────────────────────────────────
//  One assembled three-pane app over the source interface: folder list
//  with unread badges, virtualized message list, reading pane, and swipe
//  actions on the thread rows. Every mutation goes through the interface
//  (sourceMarkRead / sourceMove), then the derived state is rebuilt from
//  the source, so a different adapter (the Socam IMAP client later) drops
//  in without changing the app.

func mailApp(src, width, height) {
    let w = toInt(width)
    if w < 1 { w = 1 }
    let h = toInt(height)
    if h < 1 { h = 1 }
    let app = structNew()
    app = setField(app, "source", src)
    app = setField(app, "folder", "Inbox")
    app = setField(app, "folders", "")
    app = setField(app, "list", "")
    app = setField(app, "swipe", "")
    app = setField(app, "reading", "")
    app = setField(app, "status", "")
    app = setField(app, "width", w)
    app = setField(app, "height", h)
    app = setField(app, "rowHeight", 28)
    app = setField(app, "pane", threePane(w))
    app = _mailAppSync(app)
    app = _mailAppClearSelection(app)
    emit app
}

func mailAppSource(app)   { if app == "" { emit "" }  emit getField(app, "source") }
func mailAppFolder(app)   { if app == "" { emit "" }  emit getField(app, "folder") }
func mailAppFolders(app)  { if app == "" { emit "" }  emit getField(app, "folders") }
func mailAppList(app)     { if app == "" { emit "" }  emit getField(app, "list") }
func mailAppSwipe(app)    { if app == "" { emit "" }  emit getField(app, "swipe") }
func mailAppReading(app)  { if app == "" { emit "" }  emit getField(app, "reading") }
func mailAppStatus(app)   { if app == "" { emit "" }  emit getField(app, "status") }
func mailAppWidth(app)    { if app == "" { emit 0 }   emit toInt(getField(app, "width")) }
func mailAppHeight(app)   { if app == "" { emit 0 }   emit toInt(getField(app, "height")) }
func mailAppPane(app)     { if app == "" { emit "" }  emit getField(app, "pane") }

func mailAppListCount(app)        { emit messageListCount(mailAppList(app)) }
func mailAppListVisibleRows(app)  { emit messageListVisibleRows(mailAppList(app)) }
func mailAppReadingUnread(app)    { emit messageUnread(mailAppReading(app)) }
func mailAppUnreadTotal(app)      { emit folderListUnread(mailAppFolders(app)) }
func mailAppFolderUnread(app, name) {
    emit folderUnread(folderFind(mailAppFolders(app), name))
}

// Rebuild folders, list and swipe from the source; selection is reset.
func _mailAppSync(app) {
    let pane = getField(app, "pane")
    let fw = threePaneFolderWidth(pane)
    let lw = threePaneListWidth(pane)
    let folderSrc = sourceMessages(getField(app, "source"), getField(app, "folder"))
    let list = messageList(fw, 0, lw, getField(app, "height"), getField(app, "rowHeight"), folderSrc)
    app = setField(app, "list", list)
    app = setField(app, "swipe", swipeListInFolder(getField(app, "source"), getField(app, "folder"), "thread", getField(app, "rowHeight"), lw))
    app = setField(app, "folders", folderListForSource(getField(app, "source"), sourceFolders(getField(app, "source"))))
    emit app
}

func _mailAppClearSelection(app) {
    let list = getField(app, "list")
    list = setField(list, "selected", 0 - 1)
    app = setField(app, "list", list)
    app = setField(app, "reading", "")
    emit app
}

func _mailAppOpenIndex(app, i) {
    let list = getField(app, "list")
    let n = messageListCount(list)
    if n <= 0 { emit _mailAppClearSelection(app) }
    let idx = _mailClamp(i, 0, n - 1)
    list = messageListSelect(list, idx)
    app = setField(app, "list", list)
    app = setField(app, "reading", messageListSelectedMessage(list))
    emit app
}

// Open a folder: rebuild the panes, clear the reading selection.
func mailAppOpenFolder(app, name) {
    app = setField(app, "folder", name)
    app = setField(app, "status", "folder:" + name)
    app = _mailAppSync(app)
    emit _mailAppClearSelection(app)
}

// Open the i-th message of the current folder in the reading pane.
func mailAppOpenMessage(app, i) {
    app = setField(app, "status", "message")
    emit _mailAppOpenIndex(app, i)
}

// Mark the open message read (1) or unread (0) through the interface.
func mailAppMarkRead(app, read) {
    let m = getField(app, "reading")
    if m == "" { emit app }
    let keep = messageListSelected(getField(app, "list"))
    let unread = 1
    if toInt(read) != 0 { unread = 0 }
    let src = sourceMarkRead(getField(app, "source"), messageId(m), unread)
    app = setField(app, "source", src)
    if toInt(read) == 1 {
        app = setField(app, "status", "read")
    } else {
        app = setField(app, "status", "unread")
    }
    app = _mailAppSync(app)
    emit _mailAppOpenIndex(app, keep)
}

// Open a thread row for a swipe.
func mailAppSwipeOpen(app, i) {
    app = setField(app, "swipe", swipeOpen(getField(app, "swipe"), i))
    emit app
}

// Perform a swipe action (read/archive/trash) on the open thread row.
func mailAppSwipePerform(app, actionKey) {
    let keep = messageListSelected(getField(app, "list"))
    let swipe = swipePerform(getField(app, "swipe"), actionKey)
    app = setField(app, "swipe", swipe)
    app = setField(app, "source", swipeSource(swipe))
    app = setField(app, "status", "swipe:" + actionKey)
    app = _mailAppSync(app)
    emit _mailAppOpenIndex(app, keep)
}

// Assembled view: reading pane (tags 300-303), message list, folder list.
func mailAppView(app, dark) {
    let pane = getField(app, "pane")
    let fw = threePaneFolderWidth(pane)
    let lw = threePaneListWidth(pane)
    let rw = threePaneReadingWidth(pane)
    let rx = fw + lw
    let root = view(0, 0, getField(app, "width"), getField(app, "height"), iceWindowBg(dark))

    let reading = view(rx, 0, rw, getField(app, "height"), iceRaised(dark))
    reading = setViewTag(reading, 300)
    let header = view(0, 0, rw, 44, iceBorder(dark))
    header = setViewTag(header, 301)
    reading = addSubview(reading, header)
    let body = view(16, 60, rw - 32, 140, iceSurface(dark))
    body = setViewTag(body, 302)
    reading = addSubview(reading, body)
    if messageUnread(getField(app, "reading")) == 1 {
        let strip = view(16, 60, 4, 140, iceAccent(dark))
        strip = setViewTag(strip, 303)
        reading = addSubview(reading, strip)
    }
    root = addSubview(root, reading)
    root = addSubview(root, messageListBuild(getField(app, "list"), dark))
    root = addSubview(root, folderListBuild(getField(app, "folders"), 0, 0, fw, 32, dark))
    emit root
}

// ── IMAP receive (relocated from Socam socam_mail.k) ─────────────────────
//  Build a message source from a live IMAP mailbox. On any protocol failure
//  the returned source carries kind="imap" and an "error" field.
//
//  Protocol layer (real IMAP, against the local fake-server fixture):
//    connect -> LOGIN -> SELECT Inbox -> FETCH 1:* -> parse untagged MSG lines
//
//  Each FETCH untagged line is:
//    * MSG id|sender|subject|preview|body|timestamp|folder|unread
//
//  The fetch connection is logged out after building the source
//  (single-connection fake server).
func imapMessageSource(host, port, user, password) {
    let fail = ""
    let c = imapNew(host, port)
    let cr = imapConnect(c)
    c = getField(cr, "c")
    let r = getField(cr, "r")
    if !startsWith(r, "OK ") { fail = "connect: " + r }
    if len(fail) == 0 {
        let lcr = imapLogin(c, user, password)
        c = getField(lcr, "c")
        r = getField(lcr, "r")
        if !startsWith(r, "OK ") { fail = "login: " + r }
    }
    if len(fail) == 0 {
        let scr = imapSelect(c, "Inbox")
        c = getField(scr, "c")
        r = getField(scr, "r")
        if !startsWith(r, "OK ") { fail = "select: " + r }
    }
    if len(fail) == 0 {
        let fcr = imapFetch(c, "1:*", "(FLAGS INTERNALDATE RFC822)")
        c = getField(fcr, "c")
        r = getField(fcr, "r")
        if !startsWith(r, "OK ") { fail = "fetch: " + r }
    }
    if len(fail) > 0 {
        let s = messageSource()
        s = setField(s, "kind", "imap")
        s = setField(s, "error", fail)
        emit s
    }
    let raw = imapUntagged(c)
    let src = messageSource()
    src = setField(src, "kind", "imap")
    src = setField(src, "folders", "Inbox,Archive,Sent,Drafts,Trash")
    src = setField(src, "host", host)
    src = setField(src, "port", port)
    src = setField(src, "user", user)
    src = setField(src, "password", password)
    let chain = ""
    let n = 0
    let i = 0
    let nn = lineCount(raw)
    while i < nn {
        let line = getLine(raw, i)
        if len(line) > 2 && startsWith(line, "* ") {
            let m = _msgFromLine(substring(line, 6, len(line)))
            if messageId(m) != "" {
                chain = _sourceChainAppend(chain, m)
                n = n + 1
            }
        }
        i = i + 1
    }
    src = setField(src, "head", chain)
    src = setField(src, "count", "" + n)
    let lout = imapLogout(c)
    c = getField(lout, "c")
    emit src
}

// Scan one "|"-delimited field starting at cursor p. Returns struct {f=field,
// p=cursor just past the field delimiter}.
func _scanField(line, p) {
    let sub = substring(line, p, len(line))
    let sep = indexOf(sub, "|")
    let field = ""
    let np = len(line)
    if sep < 0 {
        field = sub
        np = len(line)
    } else {
        field = substring(sub, 0, sep)
        np = p + sep + 1
    }
    let s = structNew()
    s = setField(s, "f", field)
    s = setField(s, "p", "" + np)
    emit s
}

// Parse "id|sender|subject|preview|body|timestamp|folder|unread" into a
// message record.
func _msgFromLine(fields) {
    let s1 = _scanField(fields, 0)
    let p1 = toInt(getField(s1, "p"))
    let s2 = _scanField(fields, p1)
    let p2 = toInt(getField(s2, "p"))
    let s3 = _scanField(fields, p2)
    let p3 = toInt(getField(s3, "p"))
    let s4 = _scanField(fields, p3)
    let p4 = toInt(getField(s4, "p"))
    let s5 = _scanField(fields, p4)
    let p5 = toInt(getField(s5, "p"))
    let s6 = _scanField(fields, p5)
    let p6 = toInt(getField(s6, "p"))
    let s7 = _scanField(fields, p6)
    let p7 = toInt(getField(s7, "p"))
    let s8 = _scanField(fields, p7)
    let unread = 0
    if toInt(getField(s8, "f")) != 0 { unread = 1 }
    emit message(getField(s1, "f"), getField(s2, "f"), getField(s3, "f"),
                 getField(s4, "f"), getField(s5, "f"), getField(s6, "f"),
                 getField(s7, "f"), unread)
}

// Index of a message id in the source's insertion order.
func _sourceIndexOfId(src, id) {
    let i = 0
    while i < messageSourceCount(src) {
        if messageId(messageSourceAt(src, i)) == id { emit i }
        i = i + 1
    }
    emit 0 - 1
}

// Append a record to a source chain tail. Value semantics: the whole spine
// from the first changed node is rebuilt.
func _sourceChainAppend(node, item) {
    if node == "" { emit item }
    let next = getField(node, "next")
    if next == "" { emit setField(node, "next", item) }
    emit setField(node, "next", _sourceChainAppend(next, item))
}


#!/usr/bin/env kr
// phase3_power.ks — Phase 3 power features with k:script.
// Timer + SQLite + zip/tar round-trips in a temp dir. The HTTP server
// half of Phase 3 is http_server.ks next to this file.
import "k:script"

just run {
    let dir = scJoin(scTmpDir(), "ks-phase3-example")
    scRemove(dir)
    scMkdirp(dir)

    let t0 = scTimerStart()
    scSleepMs(60)
    print("timer elapsed>=50ms: " + (scTimerElapsedMs(t0) >= 50 ? "yes" : "no"))

    let db = scJoin(dir, "app.db")
    scSqlite(db, "create table if not exists kv(k text, v integer); delete from kv; insert into kv values('answer', 42);")
    print("sqlite=" + scSqliteTrim(db, "select k, v from kv;"))

    let f = scJoin(dir, "payload.txt")
    scWriteText(f, "payload-data\n")
    let zpath = scJoin(dir, "payload.zip")
    print("zip ok=" + scZipCreate(zpath, f) + " list=" + scZipList(zpath))
    let zout = scJoin(dir, "zipout")
    scUnzip(zpath, zout)
    print("unzip back=" + _scTrimPath(scReadText(scJoin(zout, f))))

    let tpath = scJoin(dir, "payload.tar")
    print("tar ok=" + scTarCreate(tpath, f) + " list=" + scTarList(tpath))
    let tout = scJoin(dir, "tarout")
    scTarExtract(tpath, tout)
    print("tar back=" + _scTrimPath(scReadText(scJoin(tout, f))))

    scRemove(dir)
    print("phase3-ok")
}

func _scTrimPath(s) {
    let t = s
    while len(t) > 0 && substring(t, len(t) - 1, len(t)) == "\n" { t = substring(t, 0, len(t) - 1) }
    emit t
}

# Socam-tier audit for the IMAP email-app proving workload

Scope: audit what the Socam tier and the Krypton stdlib already implement that an
IMAP email app would need, against this workload:
HTTP client · IMAP · SMTP · sync engine/offline cache · sandboxed HTML view with
remote content blocked by default · notifications seam · background task
scheduling · MIME parse/build · OAuth2+PKCE sign-in · local store for the sync
cache.

Read-only audit. No code changed, no builds run, no rebuilt kcc required.

Statuses:
- exists-and-tested : code exists and is exercised by a test
- exists-untested   : code exists but has no test
- partial           : a related piece exists but the item as stated is not met
- missing           : nothing exists

Repo anchors:
- /Users/t3m3d/Documents/GitHub/kryptonlang/krypton  (stdlib: http, httpc, mime, fs, jobs)
  branch main, HEAD de49222da (pre-existing staged deletions only, not from this audit)
- /Users/t3m3d/Documents/GitHub/kryptonlang/socam    (GUI toolkit: views, scheduler, bridge)
  branch main, HEAD 7a0b259, clean
Free disk: 24.78 GiB available on /dev/disk3s5 (well above the 20 GiB floor).

No IMAP email app, mail client, or inbox prototype exists anywhere in the
workspace. Grep for imap/IMAP, smtp/SMTP, oauth2/OAuth2, pkce/PKCE across the
whole /Users/t3m3d/Documents/GitHub tree returns nothing relevant (only
unrelated MIME-type listings, Orbit torrent mime, and Wayland data-offer mime).

──────────────────────────────────────────────────────────────────────────────
Matrix
──────────────────────────────────────────────────────────────────────────────

1. HTTP client — exists-and-tested
   Files:
     kryptonlang/krypton/stdlib/http.k      httpGet, httpGetWithHeaders, httpPost, httpStatus, httpDownload (curl shell-out; Win32 GetTempPathA/DeleteFileA on Windows)
     kryptonlang/krypton/stdlib/httpc.k     pure-Krypton HTTP/1.0 socket client (POSIX sockMake/sockConnect/sockSend/sockRecvStr + dig/host DNS) and WinINet path (httpGetUrl/httpGetUrlStatus) for Windows
     kryptonlang/krypton/stdlib/url.k       urlBuild/urlScheme/urlHost/urlPath/urlQuery
     kryptonlang/krypton/stdlib/cookie.k    cookie helpers
   Tests:
     kryptonlang/krypton/tests/test_script_http.sh   localhost Python server; GET/POST/JSON/status-404/echo; script-http-ok
     examples/kryptscript/phase2_network.ks and http_server.ks (exercised by the script above)
   Notes: POSIX httpc is plain HTTP only (HTTPS via proxy/stunnel per its own comment); Windows WinINet path needs a host regen before IAT slots populate (documented segfault risk). No TLS/native socket security on POSIX.

2. IMAP protocol module — missing
   Files: none.
   Tests: none.
   Evidence: grep imap/IMAP across /Users/t3m3d/Documents/GitHub returns no IMAP client code. No imap4, imapclient, imap_search, imap_fetch, imap_login, etc.

3. SMTP protocol module — missing
   Files: none.
   Tests: none.
   Evidence: grep smtp/SMTP across the workspace returns nothing relevant (only unrelated matches). No smtp_client, smtp_send, mkdtemp-style mail submission.

4. Sync engine and offline cache — missing
   Files: none.
   Tests: none.
   Evidence: no sync engine, delta sync, offline cache, outbox, or message store exists anywhere in the workspace.

5. Sandboxed HTML view with remote content blocked by default — missing
   Files:
     kryptonlang/socam/src/socam/view.k   pure-Krypton native view tree (frames, springs layout, damage set, responder chain) — an NSView/wl_surface analogue, NOT an HTML renderer
     kryptonlang/krypton/stdlib/htmk.k    template language (text/x-krypton-template), not an HTML view
   Tests: none for an HTML view.
   Evidence: grep WebKit/WKWebView/HTMLElement/DOM/remote content returns nothing. socam views are native UI; there is no HTML view at all, so there is nothing to block remote content in. "Sandboxed HTML view" does not exist.

6. Notifications seam — exists-untested
   Files:
     kryptonlang/socam/src/core/bridge.k     SocamBridge registering on NSDistributedNotificationCenter "socam/command"
     kryptonlang/socam/src/core/scaffold.k / repl.k   bridge scaffolding + REPL IPC
     kryptonlang/socam/src/tests/test_socam_bridge.k   bridge test
     yubikrypt/yubikrypt.ks and kryptonbytes/stem/stem.ks   apps that register the bridge (opt-in via STEM_SOCAM_BRIDGE=1)
   Tests: test_socam_bridge.k / mock_bridge.k exist for the bridge IPC round-trip.
   Evidence: this is an IPC/debug bridge (dump/status/border/reload/quit), not an email notifications seam. No UNUserNotification/UserNotifications, no notification permission model, no email-notification routing. Exists as IPC; untested as a notifications seam for mail.

7. Background task scheduling — partial
   Files:
     kryptonlang/socam/src/socam/scheduler.k   frame redraw scheduler (damage coalescing, single-flight IN_FLIGHT gate, begin/end frame) — tested by kryptonlang/socam/tests/scheduler_test.k
     kryptonlang/krypton/stdlib/objk_jobs_macos.k  okJobStart/okJobPoll/okJobWait/okJobCancel — NSProcess process-job wrapper, not a background-task scheduler
   Tests: tests/scheduler_test.k passes the frame-scheduler contract (headless, no OS calls).
   Evidence: a UI frame scheduler exists and is tested; a background task scheduler for email sync (BGTaskScheduler analogue, cron, job queue, periodic sync) is missing.

8. MIME parsing and building — partial
   Files:
     kryptonlang/krypton/stdlib/mime.k   mimeFromExt/mimeFromPath + category predicates (isImage/isAudio/isVideo/isText/isApp/isFont/isJson/isBinary)
   Tests:
     kryptonlang/krypton/tests/smoke_new_stdlib.k   checks mimeFromExt(".html")=="text/html", mimeFromPath, unknown→octet-stream
   Evidence: this is a file-extension→MIME-type lookup table for serving static files. There is no email MIME parser/builder: no multipart, no header folding, no Content-Transfer-Encoding, no attachment handling, no RFC 5322/2045. MIME type lookup exists-and-tested; email MIME parse/build is missing.

9. OAuth2 sign-in flow with PKCE — missing
   Files: none.
   Tests: none.
   Evidence: grep oauth2/OAuth2/pkce/PKCE across the workspace returns nothing. No authorization-code flow, no code_verifier/code_challenge, no SFAuthenticationSession/ASWebAuthenticationSession binding.

10. Local store for the sync cache — partial (effectively missing)
   Files:
     kryptonlang/krypton/stdlib/fs.k   readFile/writeFile + directory/temp/home ops
     kryptonlang/krypton/stdlib/fsx.k  exists/isDir/isFile/listDir/glob/mkdirp/rm/cp/mv/size/readText/writeText/appendText
   Tests: none for a store/cache.
   Evidence: only raw file operations exist. No SQLite, no KV store, no structured local store, no cache layer with eviction/TTL. A sync cache has nothing to sit on.

──────────────────────────────────────────────────────────────────────────────
Summary tally
──────────────────────────────────────────────────────────────────────────────
exists-and-tested : HTTP client (curl + socket), MIME type lookup (file extension only)
exists-untested   : notifications seam (as an IPC bridge; not as a mail seam)
partial            : background task scheduling (frame scheduler only), MIME (lookup only, no email MIME), local store (raw fs only)
missing            : IMAP, SMTP, sync engine/offline cache, sandboxed HTML view (+remote-content blocking), OAuth2+PKCE, structured sync-cache store

──────────────────────────────────────────────────────────────────────────────
Single most foundational next slice
──────────────────────────────────────────────────────────────────────────────
IMAP client. HTTP is the only network primitive present (plain HTTP on POSIX;
WinINet on Windows). An IMAP email app cannot be proved without IMAP: SELECT,
FETCH, SEARCH, STORE, APPEND, LOGIN/AUTHENTICATE, IDLE, and response parsing.
SMTP is the immediate follow-on (sending), then MIME parse/build, OAuth2+PKCE,
and a structured local store for the sync cache. None of these exist today.

──────────────────────────────────────────────────────────────────────────────
Repo / branch / status / free disk (at audit time)
──────────────────────────────────────────────────────────────────────────────
kryptonlang/krypton  : branch main, HEAD de49222da, status has pre-existing
                       staged deletions (compiler/kryptos_aarch64 elf_host /
                       kcc-aarch64 / optimize_host) not made in this audit
kryptonlang/socam    : branch main, HEAD 7a0b259, clean
Free disk            : 24.78 GiB available (/dev/disk3s5, 95% used) — above the
                       20 GiB build floor; no build was needed for this audit
Sandbox-all-bundles proof : still waits on the rebuilt kcc (separate in-flight
                       item); unaffected by this read-only audit.

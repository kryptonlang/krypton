#!/usr/bin/env kr
// kweb_gui.ks — Objective-K GUI wrapper for the kweb deploy workflow.
//
// Pure Krypton/Objective-K: no C, no Obj-C source, no Swift.

import "k:kapsuleui/geometry"
import "k:okui"

let lastPulledHost = ""

func dq() { emit fromCharCode(34) }
func sq() { emit fromCharCode(39) }
func bs() { emit fromCharCode(92) }

func shellQuote(s) {
    let q = sq()
    emit q + replace(s, q, q + dq() + q + dq() + q) + q
}

func cleanLine(s) {
    let t = trim(s)
    if t == "0" { emit "" }
    emit t
}

func appH() { emit sharedApp() }

func fileExists(path) {
    emit cleanLine(exec("test -f " + shellQuote(path) + " && echo 1 || echo 0"))
}

func defaultKwebPath(cwd) {
    let bundled = bundledExecutable("kweb-cli")
    if bundled != "" && fileExists(bundled) == "1" { emit bundled }
    let local = cwd + "/kweb/kweb"
    if cwd != "/" && fileExists(local) == "1" { emit local }
    let installed = "/usr/local/krypton/web/kweb"
    if fileExists(installed) == "1" { emit installed }
    let repo = "/Users/t3m3d/Documents/GitHub/krypton/kweb/kweb"
    if fileExists(repo) == "1" { emit repo }
    emit "kweb/kweb"
}

func normalizeHost(host) {
    let h = trim(host)
    if startsWith(h, "ftp://") { h = substring(h, 6, len(h)) }
    if startsWith(h, "ftps://") { h = substring(h, 7, len(h)) }
    if startsWith(h, "sftp://") { h = substring(h, 7, len(h)) }
    if startsWith(h, "https://") { h = substring(h, 8, len(h)) }
    if startsWith(h, "http://") { h = substring(h, 7, len(h)) }
    while len(h) > 0 && h[len(h) - 1] == "/" { h = substring(h, 0, len(h) - 1) }
    emit h
}

func normalizeRemoteFolder(folder) {
    let f = replace(trim(folder), bs(), "/")
    let quotedEmpty = dq() + dq()
    if f == "" || f == "." || f == "./" || f == quotedEmpty || f == "''" { emit "" }
    while len(f) > 0 && f[0] == "/" { f = substring(f, 1, len(f)) }
    while len(f) > 0 && f[len(f) - 1] == "/" { f = substring(f, 0, len(f) - 1) }
    if f == "." || f == quotedEmpty || f == "''" { emit "" }
    emit f
}

func remoteFolderIsSafe(folder) {
    if contains(folder, dq()) { emit "0" }
    if folder == ".." || startsWith(folder, "../") || contains(folder, "/../") || endsWith(folder, "/..") { emit "0" }
    emit "1"
}

func isDarkMode() {
    let mode = cleanLine(exec("defaults read -g AppleInterfaceStyle 2>/dev/null"))
    if contains(mode, "Dark") { emit 1 }
    emit 0
}

// Kryptic Glass tokens (k:kapsuleui/geometry) are "r,g,b,a" strings;
// convert through the plain accessors to native okui colors.
func glassNative(c) { emit rgb(colorRed(c), colorGreen(c), colorBlue(c)) }

func kwebTextColor() { emit glassNative(glassText(isDarkMode())) }

func kwebLogTextColor() { emit kwebTextColor() }

func kwebLogBgColor() { emit glassNative(glassSurface(isDarkMode())) }

func kwebWindowBgColor() { emit glassNative(glassWindowBg(isDarkMode())) }

func recolorLog(tv) {
    doBackground(tv, kwebLogBgColor())
    doTextColor(tv, kwebLogTextColor())
    doTextRangeColor(tv, kwebLogTextColor(), 0, textLength(tv))
    emit "1"
}

func kwebLabelColor() { emit glassNative(glassSecondaryText(isDarkMode())) }

func tintField(field) {
    doTextColor(field, kwebTextColor())
    emit field
}

func tintButton(button) {
    doButtonTextColor(button, kwebTextColor())
    emit button
}

func appendLog(tv, text) {
    let msg = text
    if len(msg) == 0 { emit "1" }
    doAppend(tv, msg)
    if msg[len(msg) - 1] != "\n" { doAppend(tv, "\n") }
    recolorLog(tv)
    emit "1"
}

func stateField(state, key) {
    emit cleanLine(text(get(appH(), key)))
}

func capturePath(name) {
    let dir = temporaryDirectory()
    if dir == "" { dir = "/tmp" }
    if !endsWith(dir, "/") { dir = dir + "/" }
    emit dir + "kweb_gui_" + name + ".log"
}

// Keychain internet passwords via the platform security tool: secrets
// live in the login Keychain only, never in files or logs.
func findChar(s, ch, from) {
    let i = from
    while i < len(s) {
        if s[i] == ch { emit i }
        i = i + 1
    }
    emit 0 - 1
}

func quotedAfterEq(line) {
    let eq = findChar(line, "=", 0)
    if eq < 0 { emit "" }
    let a = findChar(line, "\"", eq)
    if a < 0 { emit "" }
    let b = findChar(line, "\"", a + 1)
    if b < 0 { emit "" }
    emit substring(line, a + 1, b - a - 1)
}

func kcFindField(text, marker) {
    let n = lineCount(text)
    let i = 0
    while i < n {
        let line = getLine(text, i)
        if contains(line, marker) { emit quotedAfterEq(line) }
        i = i + 1
    }
    emit ""
}

func kcSave(host, user, pass) {
    if host == "" || user == "" || pass == "" { emit "skip" }
    let cmd = "/usr/bin/security add-internet-password -a " + shellQuote(user) +
        " -s " + shellQuote(host) + " -l " + shellQuote("kweb") +
        " -w " + shellQuote(pass) + " -U 2>/dev/null"
    emit shellRun(cmd)
}

func pullSavedForHost(host, announce) {
    if host == "" { emit "0" }
    let out = exec("/usr/bin/security find-internet-password -s " + shellQuote(host) + " -g 2>&1")
    let acct = kcFindField(out, "\"acct\"")
    let pw = kcFindField(out, "password:")
    if pw == "" { emit "0" }
    if acct != "" { doText(get(appH(), "user"), acct) }
    doText(get(appH(), "password"), pw)
    if announce == "1" { appendLog(get(appH(), "log"), "Saved login loaded from Keychain for " + host) }
    emit "1"
}

func setStatus(state, text) {
    doText(get(appH(), "status"), text)
    emit "1"
}

func runInProject(state, name, args) {
    let project = stateField(state, "project")
    let kweb = stateField(state, "kweb")
    let log = get(appH(), "log")

    if project == "" {
        alert("kweb", "Choose a project folder first.")
        emit "1"
    }
    if kweb == "" {
        alert("kweb", "Choose the kweb binary first.")
        emit "1"
    }

    setStatus(state, name + " running")
    appendLog(log, "$ cd " + project)
    appendLog(log, "$ " + kweb + " " + args)

    let capture = capturePath("build")
    let prefix = ""
    let bundledRoot = bundledResource("krypton")
    if bundledRoot != "" { prefix = "KRYPTON_ROOT=" + shellQuote(bundledRoot) + " " }
    let cmd = "cd " + shellQuote(project) + " && " + prefix + shellQuote(kweb) + " " + args +
        " >" + shellQuote(capture) + " 2>&1"
    let rc = shellRun(cmd)
    let out = readFile(capture)
    shellRun("rm -f " + shellQuote(capture))
    appendLog(log, out)
    if rc != "0" {
        setStatus(state, name + " failed")
        alert("kweb", name + " failed. Check the output for details.")
        emit "1"
    }
    setStatus(state, name + " finished")
    emit "1"
}

func onBuild(self, cmd, sender) {
    runInProject(appH(), "Build", "build")
}

func onHostChanged(field) {
    let host = normalizeHost(stateField(appH(), "host"))
    if host == "" || host == lastPulledHost { emit "1" }
    if !contains(host, ".") { emit "1" }
    lastPulledHost = host
    pullSavedForHost(host, "1")
    emit "1"
}

func onPullSaved(self, cmd, sender) {
    let host = normalizeHost(stateField(appH(), "host"))
    if host == "" {
        alert("kweb", "Enter a host first.")
        emit "1"
    }
    lastPulledHost = host
    if pullSavedForHost(host, "1") != "1" {
        appendLog(get(appH(), "log"), "No saved password in Keychain for " + host)
        setStatus(appH(), "No saved login for host")
    }
    emit "1"
}

func onSaveLogin(self, cmd, sender) {
    let state = appH()
    let host = normalizeHost(stateField(state, "host"))
    let user = stateField(state, "user")
    let pass = stateField(state, "password")
    if host == "" || user == "" || pass == "" {
        alert("kweb", "Enter host, username, and password to save.")
        emit "1"
    }
    let rc = kcSave(host, user, pass)
    if rc == "0" {
        appendLog(get(appH(), "log"), "Saved login to Keychain for " + host)
        setStatus(state, "Login saved to Keychain")
    }
    if rc != "0" {
        appendLog(get(appH(), "log"), "Keychain save failed for " + host)
    }
    emit "1"
}

func onProtocol(self, cmd, sender) {
    setStatus(appH(), "Protocol: " + choice(get(appH(), "protocol")))
    emit "1"
}

func onDeploy(self, cmd, sender) {
    let state = appH()
    let host = normalizeHost(stateField(state, "host"))
    let user = stateField(state, "user")
    let pass = stateField(state, "password")
    let remoteFolder = normalizeRemoteFolder(stateField(state, "remoteFolder"))
    let project = stateField(state, "project")
    let log = get(appH(), "log")
    let proto = choice(get(state, "protocol"))
    if host == "" || user == "" || (pass == "" && proto != "rsync/SSH") {
        alert("kweb deploy", "Enter host and username. Password required except for rsync/SSH (key/agent).")
        emit "1"
    }
    if project == "" {
        alert("kweb deploy", "Choose a project folder first.")
        emit "1"
    }
    if remoteFolderIsSafe(remoteFolder) != "1" {
        alert("kweb deploy", "Invalid remote folder. Leave it blank or use . for the FTP root.")
        emit "1"
    }

    if kcSave(host, user, pass) == "0" {
        appendLog(log, "Saved login to Keychain for " + host)
    }
    if proto == "FTP" {
        appendLog(log, "Warning: FTP is plaintext. Prefer SFTP, FTPS, or WebDAV.")
    }
    if proto == "rsync/SSH" && pass != "" {
        appendLog(log, "rsync uses your SSH agent/key; the password field is not sent to rsync.")
    }

    setStatus(state, "Deploy running")
    appendLog(log, proto + " deploy to " + host + " as " + user)
    if remoteFolder != "" { appendLog(log, "Remote folder: " + remoteFolder) }
    let capture = capturePath("files")
    let findRc = shellRun("cd " + shellQuote(project) + " && find dist -type f >" +
        shellQuote(capture) + " 2>/dev/null")
    let files = readFile(capture)
    shellRun("rm -f " + shellQuote(capture))
    let n = lineCount(files)
    if findRc != "0" || n == 0 {
        appendLog(log, "No files found in dist/. Build first or choose a project with dist/.")
        setStatus(state, "Deploy failed")
        emit "1"
    }
    let i = 0
    let count = 0
    let batchCount = 0

    if proto == "rsync/SSH" {
        let remoteTarget = user + "@" + host + ":"
        if remoteFolder == "" { remoteTarget = remoteTarget + "./" }
        if remoteFolder != "" { remoteTarget = remoteTarget + remoteFolder + "/" }
        let capture2 = capturePath("rsync")
        let rsyncCmd = "rsync -az --timeout=120 -e " + shellQuote("ssh -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new") +
            " " + shellQuote(project + "/dist/") + " " + shellQuote(remoteTarget) +
            " >" + shellQuote(capture2) + " 2>&1"
        appendLog(log, "$ rsync " + project + "/dist/ " + remoteTarget)
        let rsyncRc = shellRun(rsyncCmd)
        let rsyncOut = readFile(capture2)
        shellRun("rm -f " + shellQuote(capture2))
        appendLog(log, rsyncOut)
        if rsyncRc != "0" {
            setStatus(state, "Deploy failed")
            alert("kweb deploy", "rsync failed. Check the output for details.")
            emit "1"
        }
        appendLog(log, "Deploy complete: rsync synced dist/")
        setStatus(state, "Deploy finished")
        emit "1"
    }

    let scheme = "ftp://"
    let tlsFlags = " --insecure"
    let createDirs = " --ftp-create-dirs"
    if proto == "FTPS" { scheme = "ftps://"; tlsFlags = " --ssl" }
    if proto == "SFTP" { scheme = "sftp://" + user + "@"; tlsFlags = "" }
    if proto == "WebDAV" { scheme = "https://"; tlsFlags = ""; createDirs = "" }
    if proto == "WebDAV" && remoteFolder != "" {
        let mk = exec("curl --silent --user " + shellQuote(user + ":" + pass) + " -X MKCOL " + shellQuote("https://" + host + "/" + remoteFolder + "/") + " 2>&1")
        appendLog(log, "WebDAV MKCOL " + remoteFolder + "/ done (already-exists is fine)")
    }

    let curl = "curl --fail-early"
    while i < n {
        let file = getLine(files, i)
        if len(file) > 0 {
            let rel = file
            if startsWith(rel, "dist/") { rel = substring(rel, 5, len(rel)) }
            let local = project + "/dist/" + rel
            let remoteRel = rel
            if remoteFolder != "" { remoteRel = remoteFolder + "/" + rel }
            let remote = scheme + host + "/" + remoteRel
            appendLog(log, "upload " + rel)
            if batchCount > 0 { curl = curl + " --next" }
            curl = curl + createDirs + tlsFlags + " --connect-timeout 15 --max-time 120" +
                " --retry 5 --retry-delay 3 --retry-all-errors -T " + shellQuote(local) + " " +
                shellQuote(remote) + " --user " + shellQuote(user + ":" + pass) +
                " --silent --show-error"
            count = count + 1
            batchCount = batchCount + 1
            if batchCount == 10 {
                let batchRc = shellRun(curl)
                if batchRc != "0" {
                    appendLog(log, "Deploy failed (curl exit " + batchRc + ")")
                    setStatus(state, "Deploy failed")
                    alert("kweb deploy", "Deploy connection failed after retries. Run Deploy again to retry.")
                    emit "1"
                }
                curl = "curl --fail-early"
                batchCount = 0
            }
        }
        i = i + 1
    }
    if batchCount > 0 {
        let rc = shellRun(curl)
        if rc != "0" {
            appendLog(log, "Deploy failed (curl exit " + rc + ")")
            setStatus(state, "Deploy failed")
            alert("kweb deploy", "Deploy connection failed after retries. Run Deploy again to retry.")
            emit "1"
        }
    }
    appendLog(log, "Deploy complete: " + count + " files")
    setStatus(state, "Deploy finished")
}

func onClear(self, cmd, sender) {
    let state = appH()
    let log = get(appH(), "log")
    doTextBox(log, "")
    recolorLog(log)
    setStatus(state, "Ready")
}

func onOpenDist(self, cmd, sender) {
    let state = appH()
    let project = stateField(state, "project")
    let log = get(appH(), "log")
    if project == "" {
        alert("kweb", "Choose a project folder first.")
        emit "1"
    }
    let cmd2 = "open " + shellQuote(project + "/dist") + " 2>&1"
    appendLog(log, "$ " + cmd2)
    appendLog(log, exec(cmd2))
}

func onChooseProject(self, cmd, sender) {
    let picked = chooseFolder("Choose kweb project folder")
    if picked == "" { emit "1" }
    doText(get(appH(), "project"), picked)
    appendLog(get(appH(), "log"), "Project set: " + picked)
    setStatus(appH(), "Project selected")
}

func putLabel(win, text, x, y, w) {
    let lbl = label(win, text, area(x, y, w, 22))
    doTextColor(lbl, kwebLabelColor())
    emit lbl
}

func wire(btn, key, handler) {
    doClick(btn, key, handler)
    emit "1"
}

func setupMenus(app) {
    let bar = menuBar()
    let applicationMenu = menu(bar, "kweb")
    menuSelector(applicationMenu, "Quit", "q", "terminate:")
    let edit = menu(bar, "Edit")
    menuSelector(edit, "Cut", "x", "cut:")
    menuSelector(edit, "Copy", "c", "copy:")
    menuSelector(edit, "Paste", "v", "paste:")
    menuSeparator(edit)
    menuSelector(edit, "Select All", "a", "selectAll:")
    emit "1"
}

just run {
    let cwd = cleanLine(exec("pwd"))
    let application = app("kweb")
    setupMenus(application)
    let win = window("kweb deploy", 820, 560)
    doWindowBackground(win, kwebWindowBgColor())
    doTransparentTitlebar(win)

    putLabel(win, "Project", 24, 508, 76)
    let project = field(win, area(104, 506, 438, 26))
    tintField(project)
    doText(project, cwd)
    let chooseBtn = button(win, "Choose", area(554, 506, 108, 28))
    tintButton(chooseBtn)

    putLabel(win, "kweb", 24, 472, 76)
    let kweb = field(win, area(104, 470, 558, 26))
    tintField(kweb)
    doText(kweb, defaultKwebPath(cwd))

    putLabel(win, "Host", 24, 436, 76)
    let host = field(win, area(104, 434, 214, 26))
    tintField(host)
    doContentType(host, "url")
    doPlaceholder(host, "example.com or 203.0.113.10")

    putLabel(win, "Protocol", 324, 436, 60)
    let protoRect = rect(388, 434, 96, 26)
    let proto = choices(win, area(rectOriginX(protoRect), rectOriginY(protoRect), rectWidth(protoRect), rectHeight(protoRect)))
    doAddChoice(proto, "SFTP")
    doAddChoice(proto, "FTPS")
    doAddChoice(proto, "WebDAV")
    doAddChoice(proto, "rsync/SSH")
    doAddChoice(proto, "FTP")
    doChoose(proto, 0)

    putLabel(win, "User", 488, 436, 40)
    let user = field(win, area(530, 434, 132, 26))
    tintField(user)
    doContentType(user, "username")
    doPlaceholder(user, "username")

    putLabel(win, "Pass", 24, 400, 76)
    let passField = password(win, area(104, 398, 330, 26))
    tintField(passField)
    doContentType(passField, "password")
    doPlaceholder(passField, "password")
    let pullBtn = button(win, "Pull saved", area(442, 398, 110, 28))
    tintButton(pullBtn)
    let saveBtn = button(win, "Save login", area(560, 398, 102, 28))
    tintButton(saveBtn)

    putLabel(win, "Remote dir", 24, 364, 76)
    putLabel(win, "(root default)", 104, 364, 116)
    let remoteFolder = field(win, area(224, 362, 438, 26))
    tintField(remoteFolder)

    let buildBtn = button(win, "Build", area(686, 506, 108, 28))
    tintButton(buildBtn)
    let deployBtn = button(win, "Deploy", area(686, 470, 108, 28))
    tintButton(deployBtn)
    let distBtn = button(win, "Open dist", area(686, 434, 108, 28))
    tintButton(distBtn)
    let clearBtn = button(win, "Clear", area(686, 398, 108, 28))
    tintButton(clearBtn)

    let status = putLabel(win, "Ready", 24, 326, 770)
    let log = textBox(win, area(24, 24, 770, 290))
    doFont(log, mono(12))
    doNoWrap(log)
    doTextBox(log, "kweb GUI ready.\n")
    recolorLog(log)

    doSet(application, "project", project)
    doSet(application, "kweb", kweb)
    doSet(application, "host", host)
    doSet(application, "protocol", proto)
    doSet(application, "user", user)
    doSet(application, "password", passField)
    doSet(application, "remoteFolder", remoteFolder)
    doSet(application, "status", status)
    doSet(application, "log", log)

    wire(chooseBtn, "chooseProject", funcptr(onChooseProject))
    wire(buildBtn, "build", funcptr(onBuild))
    wire(deployBtn, "deploy", funcptr(onDeploy))
    wire(distBtn, "dist", funcptr(onOpenDist))
    wire(clearBtn, "clear", funcptr(onClear))
    doFieldOnChange(host, funcptr(onHostChanged))
    wire(pullBtn, "pullSaved", funcptr(onPullSaved))
    wire(saveBtn, "saveLogin", funcptr(onSaveLogin))
    wire(proto, "protocol", funcptr(onProtocol))

    doShow(win)
    doRun()
}

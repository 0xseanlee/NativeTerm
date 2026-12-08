// SPDX-License-Identifier: GPL-3.0-only
import XCTest

final class TerminalUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testClipboardAndPTYDevices() {
        let (app, terminal) = launchTerminal()
        showKeyboard(app)
        type(#"test -c /dev/ptmx && printf '\nNT_DEVICE_%s\n' PTMX_OK; printf 'NT_CLIP_%s\n' WRITE_OK >/dev/clipboard && printf '\nNT_DEVICE_%s\n' CLIP_OK"#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_DEVICE_CLIP_OK$"#)
        waitForTerminal(terminal, pattern: #"(?m)^NT_DEVICE_PTMX_OK$"#)
    }

    func testDirectClipboardRead() {
        let app = XCUIApplication()
        let terminal = launchTerminal(app, directClipboardFixture: "NT_DIRECT_CLIPBOARD_MARKER")
        showKeyboard(app)
        type(#"cat /dev/clipboard; printf '\nNT_DIRECT_READ_%s\n' "$?""#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_DIRECT_CLIPBOARD_MARKER$"#, timeout: 35)
        waitForTerminal(terminal, pattern: #"(?m)^NT_DIRECT_READ_0$"#)
    }

    func testInitialLocalWorkflow() throws {
        XCUIDevice.shared.orientation = .portrait
        let (app, terminal) = launchTerminal()
        let checksum = try XCTUnwrap(ProcessInfo.processInfo.environment["NATIVETERM_FIXTURE_SHA"])
        moreAction(app, "Scripts & output").tap()
        let status = app.staticTexts["script.status"]
        let output = app.textViews["script.output"]
        XCTAssertTrue(app.textViews["script.editor"].waitForExistence(timeout: 8))
        app.descendants(matching: .any)["script.paste"].firstMatch.tap()
        let alert = app.alerts.buttons["Allow Paste"]
        if alert.waitForExistence(timeout: 2) { alert.tap() }
        waitForLabel(status, containing: "1048576 bytes pasted")
        app.buttons["Run"].tap()
        waitForLabel(status, containing: "Exit 0")
        let stdout = output.value as? String ?? ""
        XCTAssertTrue(stdout.contains("NT_INITIAL_BYTES 1048576"), stdout)
        XCTAssertTrue(stdout.contains("NT_INITIAL_SHA \(checksum)"), stdout)
        XCTAssertTrue(stdout.contains("NT_INITIAL_STDOUT 繁體中文"), stdout)
        XCTAssertFalse(stdout.contains("NT_INITIAL_STDERR"), stdout)
        capture("01-initial-1MiB-stdout")
        app.buttons["stderr"].tap()
        let stderr = output.value as? String ?? ""
        XCTAssertTrue(stderr.contains("NT_INITIAL_STDERR 繁體中文"), stderr)
        XCTAssertFalse(stderr.contains("NT_INITIAL_STDOUT"), stderr)
        capture("02-initial-separated-stderr")
        app.buttons["Copy"].tap()
        waitForLabel(status, containing: "bytes copied")

        app.buttons["Done"].tap()
        showKeyboard(app)
        type(#"printf '\n'; cat /dev/clipboard"#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_INITIAL_STDERR 繁體中文$"#)

        type(#"printf '# \347\271\201\351\253\224\344\270\255\346\226\207\n%s\n' 'printf "\nNT_INITIAL_BEFORE_CANCEL\n"; printf "\nNT_INITIAL_ERR_BEFORE_CANCEL\n" >&2; sleep 90' >/dev/clipboard && printf '\nNT_INITIAL_%s\n' CLIP_WRITTEN"#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_INITIAL_CLIP_WRITTEN$"#)
        moreAction(app, "Scripts & output").tap()
        app.descendants(matching: .any)["script.paste"].firstMatch.tap()
        waitForLabel(status, containing: "bytes pasted")
        XCTAssertTrue((app.textViews["script.editor"].value as? String ?? "").hasPrefix("# 繁體中文\n"))
        app.buttons["Run"].tap()
        let produced = expectation(for: NSPredicate { _, _ in
            (output.value as? String ?? "").contains("NT_INITIAL_ERR_BEFORE_CANCEL")
        }, evaluatedWith: output)
        XCTAssertEqual(XCTWaiter.wait(for: [produced], timeout: 8), .completed)
        app.buttons["Cancel"].tap()
        waitForLabel(status, containing: "Exit 137")
        XCTAssertTrue((output.value as? String ?? "").contains("NT_INITIAL_ERR_BEFORE_CANCEL"))
        app.buttons["stdout"].tap()
        XCTAssertTrue((output.value as? String ?? "").contains("NT_INITIAL_BEFORE_CANCEL"))
        capture("03-initial-cancel-retained")

        app.buttons["Export"].tap()
        let save = app.buttons["DOCPicker.actionButton"]
        let localName = NSPredicate(format: "label IN %@", ["On My iPhone", "我的iPhone", "我的 iPhone"])
        let local = app.cells.matching(localName).firstMatch
        if local.exists && local.isHittable { local.tap() }
        capture("04-initial-files-export")
        XCTAssertTrue(save.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.staticTexts.matching(localName).firstMatch.exists)
        save.tap()
        waitForLabel(status, containing: "Exported ", timeout: 12)
        let name = String(status.label.dropFirst("Exported ".count))
        let editor = app.textViews["script.editor"]
        let script = try XCTUnwrap(editor.value as? String)

        app.buttons["Import"].tap()
        let exported = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", String(name.dropLast(3)))).firstMatch
        if !exported.waitForExistence(timeout: 3) {
            let browse = app.buttons.matching(NSPredicate(format: "label IN %@", ["Browse", "瀏覽"])).firstMatch
            if browse.exists && browse.isHittable { browse.tap() }
            if local.waitForExistence(timeout: 3), local.isHittable { local.tap() }
        }
        capture("05-initial-files-import")
        XCTAssertTrue(exported.waitForExistence(timeout: 8), app.debugDescription)
        exported.tap()
        waitForLabel(status, containing: "\(script.utf8.count) bytes imported", timeout: 12)
        XCTAssertEqual(editor.value as? String, script)
    }

    private func waitForLabel(_ label: XCUIElement, containing text: String, timeout: TimeInterval = 30) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            label.label.contains(text)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: timeout), .completed, label.label)
    }

    func testLocalShellControls() {
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }
        let (app, terminal) = launchTerminal()
        let keyboard = app.buttons["terminal.keyboard"]
        let interrupt = app.buttons["terminal.interrupt"]
        let sessions = app.buttons["terminal.sessions"]
        capture("01-shell-ready")
        showKeyboard(app)
        type("printf '\\nNT_UI_%s\\n' READY; /bin/busybox uname -m", in: terminal)
        waitForTerminal(terminal, pattern: "NT_UI_READY\\naarch64")
        type("printf '\\nNT_UI_BEFORE %s\\n' \"$(stty size)\"", in: terminal)
        let before = waitForTerminal(terminal, pattern: #"(?m)^NT_UI_BEFORE \d+ \d+$"#)
        capture("02-guest-command")

        let portraitWidth = terminal.frame.width
        device.orientation = .landscapeLeft
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            terminal.frame.width > portraitWidth + 100
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 8), .completed)
        let systemKeyboard = app.keyboards.firstMatch
        XCTAssertTrue(systemKeyboard.waitForExistence(timeout: 6))
        let compactFrame = terminal.frame
        XCTAssertGreaterThan(compactFrame.minX, app.frame.minX)
        XCTAssertLessThan(compactFrame.maxX, app.frame.maxX)
        XCTAssertLessThanOrEqual(compactFrame.maxY, systemKeyboard.frame.minY + 2)
        XCTAssertLessThan(keyboard.frame.maxY, compactFrame.minY)
        type("printf '\\nNT_UI_AFTER %s\\n' \"$(stty size)\"", in: terminal)
        let after = waitForTerminal(terminal, pattern: #"(?m)^NT_UI_AFTER \d+ \d+$"#)
        XCTAssertGreaterThanOrEqual(rows(in: after), 4, "Leave at least four full terminal rows with the keyboard")
        XCTAssertNotEqual(rows(in: before), rows(in: after))
        capture("03-guest-resized")
        type(#"""
        p=$(stty -g); set -- $(stty size); stty -icanon -echo; printf '\033[6n'; IFS= read -r -d R -t 3 reply; stty "$p"; reply=$(/bin/busybox printf '%s' "$reply" | cut -c 3-); printf '\nNT_PHONE_CURSOR %s %s %s %s\n' "${reply%;*}" "${reply#*;}" "$1" "$2"
        """#, in: terminal)
        let cursor = waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_CURSOR \d+ \d+ \d+ \d+$"#)
        let coords = cursor.split(separator: " ").dropFirst().compactMap { Int($0) }
        XCTAssertEqual(coords.count, 4)
        if coords.count == 4 {
            XCTAssertTrue((1...coords[2]).contains(coords[0]))
            XCTAssertTrue((1...coords[3]).contains(coords[1]))
        }
        print("Visible guest cursor: \(cursor)")

        type("sleep 5; printf '\\nNT_UI_HIDDEN %s\\n' \"$(stty size)\"", in: terminal)
        keyboard.tap()
        XCTAssertTrue(systemKeyboard.waitForNonExistence(timeout: 6))
        XCTAssertGreaterThan(terminal.frame.height, compactFrame.height + 100)
        let hidden = waitForTerminal(terminal, pattern: #"(?m)^NT_UI_HIDDEN \d+ \d+$"#)
        XCTAssertGreaterThan(rows(in: hidden), rows(in: after))
        print("Guest PTY geometry: \(before) → \(after) → \(hidden)")
        print("Landscape layout: app \(app.frame.size), terminal \(compactFrame)")
        capture("04-landscape-keyboard-hidden")
        device.orientation = .portrait

        showKeyboard(app)
        type("/bin/sh -c 'printf \"\\nNT_UI_%s\\n\" WAITING; exec /bin/busybox sleep 45'", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_UI_WAITING$"#)
        interrupt.tap()
        waitForTerminal(terminal, pattern: #"(?s)NT_UI_WAITING\n.*linux:/#"#)
        type("printf '\\nNT_UI_%s %s\\n' INTERRUPT \"$?\"", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_UI_INTERRUPT 130$"#)
        capture("05-ctrl-c")

        app.buttons["terminal.new"].tap()
        waitForTerminal(terminal, pattern: "linux:/#")
        XCTAssertEqual(sessions.label, "Terminal 2")
        XCTAssertFalse(transcript(terminal).contains("NT_UI_READY"))
        showKeyboard(app)
        type("printf '\\nNT_UI_%s\\n' SECOND", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_UI_SECOND$"#)
        sessions.tap()
        capture("06-session-menu")
        app.buttons["Terminal 1"].tap()
        waitForTerminal(terminal, pattern: #"(?m)^NT_UI_INTERRUPT 130$"#)
        moreAction(app, "Close session").tap()
        waitForTerminal(terminal, pattern: #"(?m)^NT_UI_SECOND$"#)
        XCTAssertEqual(sessions.label, "Terminal 2")
        capture("07-second-session-survived")
    }

    func testPhoneShortcutsAndZoom() {
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }
        let (app, terminal) = launchTerminal()
        let ctrl = app.buttons["terminal.key.control"]
        showKeyboard(app)
        XCTAssertTrue(ctrl.waitForExistence(timeout: 5))
        let tab = app.buttons["terminal.key.tab"]
        let escape = app.buttons["terminal.key.escape"]
        let arrows = app.buttons["terminal.key.arrows"]
        XCTAssertTrue(arrows.isHittable)
        XCTAssertLessThan(tab.frame.minX, ctrl.frame.minX)
        XCTAssertLessThan(ctrl.frame.minX, escape.frame.minX)
        XCTAssertLessThan(escape.frame.minX, arrows.frame.minX)
        capture("16-native-shortcuts-portrait")

        type(#"printf '\nNT_PHONE_%s\n' EOF_READY; cat; printf '\nNT_PHONE_EOF %s\n' "$?""#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_EOF_READY$"#)
        ctrl.tap()
        terminal.typeText("d")
        waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_EOF 0$"#)

        type(#"sh -c 'printf "\nNT_PHONE_%s\n" STOP_READY; exec sleep 45'"#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_STOP_READY$"#)
        ctrl.tap()
        terminal.typeText("z")
        waitForTerminal(terminal, pattern: #"(?m)(?:^|\^Z)\[\d+\].*Stopped"#)
        type(#"if jobs | grep -q Stopped; then printf '\nNT_PHONE_%s\n' STOPPED; fi; kill -CONT %1; kill %1"#,
             in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_STOPPED$"#)

        type(#"""
        old=$(stty -g); stty -icanon -echo -isig min 1 time 0; printf '\nNT_PHONE_%s\n' RAW_READY; timeout 12 dd bs=1 count=11 2>/dev/null | od -An -tx1; stty "$old"
        """#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_RAW_READY$"#)
        ctrl.tap()
        terminal.typeText("l")
        app.buttons["terminal.key.alt"].tap()
        terminal.typeText("x")
        app.buttons["terminal.key.escape"].tap()
        app.buttons["terminal.key.tab"].tap()
        arrows.tap()
        app.buttons["Move up"].tap()
        let swipeOrigin = arrows.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        swipeOrigin.press(forDuration: 0.03, thenDragTo: swipeOrigin.withOffset(CGVector(dx: 80, dy: 0)),
                          withVelocity: .fast, thenHoldForDuration: 0)
        waitForTerminal(terminal, pattern: #"(?m)^\s*0c 1b 78 1b 09 1b 5b 41 1b 5b 43\s*$"#)
        capture("17-pty-shortcut-bytes")

        let fullHeight = terminal.frame.height
        moreAction(app, "Hide bottom toolbar").tap()
        XCTAssertTrue(app.staticTexts["terminal.status"].waitForNonExistence(timeout: 5))
        XCTAssertGreaterThan(terminal.frame.height, fullHeight + 20)
        moreAction(app, "Show bottom toolbar").tap()
        XCTAssertTrue(app.staticTexts["terminal.status"].waitForExistence(timeout: 5))

        moreAction(app, "Text size").tap()
        app.buttons["Reset text size"].tap()
        type(#"printf '\nNT_PHONE_BEFORE_FONT %s\n' "$(stty size)""#, in: terminal)
        let before = waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_BEFORE_FONT \d+ \d+$"#)
        moreAction(app, "Text size").tap()
        app.buttons["Larger text"].tap()
        type(#"printf '\nNT_PHONE_AFTER_FONT %s\n' "$(stty size)""#, in: terminal)
        let after = waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_AFTER_FONT \d+ \d+$"#)
        XCTAssertLessThan(columns(after), columns(before))
        print("Font PTY geometry: \(before) → \(after)")
        capture("18-font-scaled")

        moreAction(app, "Text size").tap()
        app.buttons["Reset text size"].tap()
        let keyboard = app.buttons["terminal.keyboard"]
        keyboard.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        terminal.pinch(withScale: 1.25, velocity: 1)
        showKeyboard(app)
        type(#"printf '\nNT_PHONE_PINCH %s\n' "$(stty size)""#, in: terminal)
        let pinch = waitForTerminal(terminal, pattern: #"(?m)^NT_PHONE_PINCH \d+ \d+$"#)
        XCTAssertLessThan(columns(pinch), columns(before))
        print("Pinch PTY geometry: \(before) → \(pinch)")
        moreAction(app, "Text size").tap()
        app.buttons["Reset text size"].tap()

        moreAction(app, "Shortcut symbols").tap()
        app.collectionViews.buttons["&"].tap()
        let keys = app.scrollViews["terminal.keys"]
        keys.swipeLeft()
        XCTAssertTrue(app.buttons["terminal.key.symbol.&"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["terminal.key.symbol.&"].isHittable)
        capture("19-configured-symbols")
        moreAction(app, "Shortcut symbols").tap()
        app.collectionViews.buttons["&"].tap()
    }

    private func columns(_ size: String) -> Int {
        Int(size.split(separator: " ").last ?? "") ?? 0
    }

    func testSelectionSearchAndColor() {
        XCUIDevice.shared.orientation = .portrait
        let (app, terminal) = launchTerminal()
        showKeyboard(app)
        type("clear; printf 'COPYTOKEN\\n'", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^COPYTOKEN$"#)
        terminal.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 28, dy: 9)).doubleTap()
        let copy = app.buttons["terminal.copySelection"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        capture("08-terminal-selection")
        copy.tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))

        type(#"clear; printf '\033[31mRED\033[0m \033[38;5;46mC256\033[0m \033[38;2;84;137;231mRGB\033[0m\n\347\271\201\351\253\224\344\270\255\346\226\207\357\274\241Z\n'"#,
             in: terminal)
        waitForTerminal(terminal, pattern: "RED C256 RGB\n繁體中文ＡZ")
        capture("09-ansi-and-traditional-chinese")

        type("printf 'first %s\\n' HISTORYNEEDLE; seq 1 200; printf 'second %s\\n' HISTORYNEEDLE; seq 201 350",
             in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^350\nlinux:/#"#)
        app.buttons["terminal.search"].tap()
        let query = app.textFields["terminal.search.query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.typeText("unmatched-text\n")
        let noMatches = app.staticTexts["No matches"]
        XCTAssertTrue(noMatches.waitForExistence(timeout: 5))
        let closeSearch = app.buttons["terminal.search.close"]
        closeSearch.tap()
        app.buttons["terminal.search"].tap()
        query.typeText("HISTORYNEEDLE")
        XCTAssertEqual(query.value as? String, "HISTORYNEEDLE")
        query.typeText("\n")
        XCTAssertTrue(noMatches.waitForNonExistence(timeout: 5), "History was present but search found no match")
        let firstResult = waitForTerminal(terminal, pattern: #"(?m)^(first|second) HISTORYNEEDLE$"#)
        capture("10-history-search-next")
        app.buttons["terminal.search.previous"].tap()
        let otherResult = firstResult == "first HISTORYNEEDLE" ? "second" : "first"
        waitForTerminal(terminal, pattern: "(?m)^\(otherResult) HISTORYNEEDLE$")
        capture("11-history-search-previous")
        closeSearch.tap()
        XCTAssertTrue(query.waitForNonExistence(timeout: 5))
    }

    func testBundledTopMemory() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let terminal = launchTerminal(app, trace: true)
        showKeyboard(app)
        type(#"top -b -n 1; printf '\nNT_TOP_%s %s\n' BOOT "$?""#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_TOP_BOOT 0$"#)
        type(#"""
        topdir=$(mktemp -d)
        mkfifo "$topdir/go" "$topdir/stop"
        /bin/busybox sha256sum /bin/busybox /lib/apk/db/installed > "$topdir/alpine-busybox.sha256"
        before_tty=$(stty -g)
        /bin/busybox awk -v dir="$topdir" '
        BEGIN {
            print "ready" > (dir "/ready")
            close(dir "/ready")
            if ((getline signal < (dir "/go")) != 1) exit 1
            close(dir "/go")
            block="x"
            for (i=0;i<10;i++) block=block block
            for (i=0;i<6144;i++) pages[i]=block i
            print "held" > (dir "/held")
            close(dir "/held")
            getline signal < (dir "/stop")
        }' &
        top_pid=$!
        wait_fixture() {
            for step in $(seq 1 25); do
                test ! -f "$1" || return 0
                kill -0 "$top_pid" || return 1
                sleep 0.2
            done
            return 1
        }
        guest_rss() {
            /bin/busybox awk '
                /^[[:xdigit:]]+-[[:xdigit:]]+ / {regions++}
                /^Rss:/ {rss+=$2; measured++}
                END {
                    if (!regions || regions!=measured) exit 1
                    print rss
                }' "/proc/$top_pid/smaps"
        }
        if test "$(command -v top)" = /.nativeterm-tools/top &&
            wait_fixture "$topdir/ready" &&
            before=$(guest_rss) &&
            timeout 5 /bin/sh -c 'printf "touch\\n" > "$1"' sh "$topdir/go" &&
            wait_fixture "$topdir/held"; then
            sleep 0.2
            rss=$(guest_rss)
            test "$((rss-before))" -ge 6144 &&
                printf 'NT_TOP_%s %s %s %s\n' FIXTURE "$top_pid" "$before" "$rss"
        fi
        """#, in: terminal)
        let fixture = waitForTerminal(terminal, pattern: #"(?m)^NT_TOP_FIXTURE \d+ \d+ \d+$"#)
        let numbers = fixture.split(separator: " ").dropFirst().compactMap { Int($0) }
        XCTAssertEqual(numbers.count, 3)
        let pid = try XCTUnwrap(numbers.first)
        let rss = try XCTUnwrap(numbers.last)
        if numbers.count == 3 { XCTAssertGreaterThanOrEqual(rss - numbers[1], 6144) }
        let row = #"(?m)^\s*\#(pid)\s+\d+\s+\d+\s+\#(rss)\s+N/A\s+N/A\s+N/A(?:\s|$)"#

        type("top -d 1", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^\s*PID\s+PPID\s+USER"#)
        terminal.typeText("s")
        waitForTerminal(terminal, pattern: #"Memory \(KiB, smaps; N/A = unavailable\)"#)
        waitForTerminal(terminal, pattern: #"(?m)^\s*PID\s+VSZ[\s^_]+VSZRW"#)
        waitForTerminal(terminal, pattern: row)
        capture("15-bundled-top-guest-rss")
        terminal.typeText("n")
        waitForTerminal(terminal, pattern: #"(?m)^\s*PID\s+PPID\s+USER"#)
        terminal.typeText("s")
        waitForTerminal(terminal, pattern: row)
        terminal.typeText("q")
        waitForTerminal(terminal, pattern: #"(?m)^linux:/#"#)
        type(#"printf 'NT_TOP_%s %s\n' EXIT "$?"; test "$(guest_rss)" = "$rss" && printf 'NT_TOP_%s\n' RSS_STABLE"#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_TOP_EXIT 0$"#)
        waitForTerminal(terminal, pattern: #"(?m)^NT_TOP_RSS_STABLE$"#)
        type(#"""
        if ! mkdir /.nativeterm-tools/isolated-test && test ! -e /.nativeterm-tools/isolated-test &&
            test "$(stty -g)" = "$before_tty" &&
            /bin/busybox sha256sum -c "$topdir/alpine-busybox.sha256" &&
            /bin/busybox top -b -n 1 >/dev/null; then
            printf '\nNT_TOP_%s\n' ALPINE_UNCHANGED
        fi
        """#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_TOP_ALPINE_UNCHANGED$"#)
        type(#"""
        timeout 5 /bin/sh -c 'printf "stop\n" > "$1"' sh "$topdir/stop" || kill "$top_pid"
        wait "$top_pid"
        rm -f "$topdir/ready" "$topdir/held" "$topdir/go" "$topdir/stop" "$topdir/alpine-busybox.sha256"
        rmdir "$topdir" && printf '\nNT_TOP_%s\n' CLEAN
        """#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_TOP_CLEAN$"#)
    }

    func testLocalFullScreenTUI() {
        XCUIDevice.shared.orientation = .portrait
        let (app, terminal) = launchTerminal()
        showKeyboard(app)
        type("/bin/busybox top -d 1", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^Mem: .*used"#)
        waitForTerminal(terminal, pattern: #"(?m)^\s*PID\s+PPID\s+USER"#)
        capture("12-local-top")
        terminal.typeText("s")
        waitForTerminal(terminal, pattern: #"(?m)^\s*PID\s+VSZ[\s^_]+VSZRW"#)
        waitForTerminal(terminal, pattern: #"(?m)^\s*\d+\s+[1-9]\d*(?:[a-z])?\s+\d"#)
        capture("12a-local-top-memory")
        terminal.typeText("n")
        waitForTerminal(terminal, pattern: #"(?m)^\s*PID\s+PPID\s+USER"#)
        terminal.typeText("s")
        waitForTerminal(terminal, pattern: #"(?m)^\s*PID\s+VSZ[\s^_]+VSZRW"#)
        terminal.typeText("q")
        waitForTerminal(terminal, pattern: #"(?m)^linux:/#"#)
        type("printf '\\nNT_UI_TOP_EXIT %s\\n' \"$?\"", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_UI_TOP_EXIT 0$"#)

        let note = "/tmp/nativeterm-ui-vi.txt"
        type("/bin/busybox vi \(note)", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^- /tmp/nativeterm-ui-vi\.txt \d+/\d+ \d+%$"#)
        terminal.typeText("iNativeTermViEdit")
        waitForTerminal(terminal, pattern: #"(?m)^NativeTermViEdit$"#)
        capture("13-local-vi-insert")
        app.buttons["terminal.key.escape"].tap()
        waitForTerminal(terminal, pattern: #"(?m)^- /tmp/nativeterm-ui-vi\.txt"#)
        terminal.typeText(":wq\n")
        waitForTerminal(terminal, pattern: #"(?m)^linux:/#"#)
        type("printf '\\nNT_UI_VI_EXIT %s\\n' \"$?\"; cat \(note)", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_UI_VI_EXIT 0\nNativeTermViEdit$"#)
        capture("14-local-vi-file")
    }

    func testPersistentAlpine() throws {
        XCUIDevice.shared.orientation = .portrait
        let rootID = UUID()
        print("UI guest root \(rootID.uuidString)")
        let sentinel = FileManager.default.temporaryDirectory.appendingPathComponent("nativeterm-\(rootID.uuidString)")
        try Data("isolated host fixture\n".utf8).write(to: sentinel, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: sentinel) }
        let hostPath = sentinel.path.replacingOccurrences(of: "'", with: "'\"'\"'")

        let app = XCUIApplication()
        let terminal = launchTerminal(app, rootID: rootID)
        showKeyboard(app)
        type(#"test "$HOME" = /root && test -d "$HOME" && test ! -e "$HOME/Documents/phase3.txt" && ! command -v python3 && uname -m && cat /etc/alpine-release && printf 'NT_P3_%s\n' FRESH"#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^aarch64\n3\.24\.2\nNT_P3_FRESH$"#)
        type("test ! -e '\(hostPath)' && printf 'NT_P3_%s\\n' VFS_BOUNDARY", in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_VFS_BOUNDARY$"#)
        capture("01-alpine-first-launch")

        type(#"timeout 170 apk add --no-cache python3 py3-pip lua5.4 curl git openssh-client nano; printf '\nNT_P3_APK_EXIT %s\n' "$?""#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_APK_EXIT 0$"#, timeout: 180)
        type(#"PIP_CONFIG_FILE=/dev/null timeout 60 python3 -m pip install --disable-pip-version-check --no-cache-dir --index-url https://pypi.org/simple --target "$HOME/.local/phase3-python" idna==3.10; printf '\nNT_P3_PIP_EXIT %s\n' "$?""#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_PIP_EXIT 0$"#, timeout: 70)
        type(#"apk add --no-network nativeterm-phase3-absent; printf '\nNT_P3_APK_ERROR %s\n' "$?""#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_APK_ERROR [1-9]\d*$"#)
        type(#"PIP_CONFIG_FILE=/dev/null python3 -m pip install --disable-pip-version-check --no-index --target "$HOME/.local/phase3-python" idna==0.0.0; printf '\nNT_P3_PIP_ERROR %s\n' "$?""#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_PIP_ERROR [1-9]\d*$"#)

        type(#"""
        (set -eu
        umask 027
        mkdir -p "$HOME/Documents"
        cd "$HOME/Documents"
        printf 'phase3 document\n' > original
        test "$(stat -c '%a:%u:%g' original)" = 640:0:0
        ln original hardlink
        ln -s original symlink
        test "$(cat symlink)" = 'phase3 document'
        mv original phase3.txt
        test ! -e original
        test ! -e symlink
        ln -sf phase3.txt symlink
        cmp phase3.txt symlink
        cmp phase3.txt hardlink
        test "$(stat -c '%i' phase3.txt)" = "$(stat -c '%i' hardlink)"
        printf 'retained fd\n' > open-file
        exec 7<open-file
        rm open-file
        test "$(cat <&7)" = 'retained fd'
        python3 - <<'PY'
        import os
        from pathlib import Path

        with open('CaseProbe', 'xb') as upper:
            upper.write(b'UPPER\n')
        with open('caseprobe', 'xb') as lower:
            lower.write(b'lower\n')
        assert Path('CaseProbe').read_bytes() == b'UPPER\n'
        assert Path('caseprobe').read_bytes() == b'lower\n'
        assert not Path('CASEPROBE').exists()
        upper, lower = (os.stat(name).st_ino for name in ('CaseProbe', 'caseprobe'))
        assert upper != lower
        os.rename('CaseProbe', 'Caseprobe')
        assert sorted(set(os.listdir()) & {'Caseprobe', 'CaseProbe', 'caseprobe'}) == ['Caseprobe', 'caseprobe']
        assert not Path('CaseProbe').exists() and os.stat('Caseprobe').st_ino == upper
        os.link('Caseprobe', 'ProbeLink')
        os.rename('Caseprobe', 'ProbeLink')
        assert os.stat('Caseprobe').st_ino == os.stat('ProbeLink').st_ino == upper
        assert Path('caseprobe').read_bytes() == b'lower\n' and os.stat('caseprobe').st_ino == lower
        for name in ('\u00c9', 'E\u0301', '~fake', 'X' * 255):
            with open(name, 'xb') as fixture:
                fixture.write(name.encode())
            assert Path(name).read_bytes() == name.encode() and name in os.listdir()
        os.mkdir('CaseDir')
        os.chdir('CaseDir')
        os.rename('../CaseDir', '../casedir')
        assert os.getcwd().endswith('/casedir')
        Path('Child').write_bytes(b'child')
        os.chdir('..')
        assert Path('casedir/Child').read_bytes() == b'child' and not Path('CaseDir').exists()
        Path('case-inodes').write_text(f'{upper} {lower}\n')
        print('NT_P3_CASE separate')
        PY
        python3 - <<'PY'
        import ctypes, mmap, os, re
        from pathlib import Path

        def region(addr):
            content = Path('/proc/self/smaps').read_text()
            headers = list(re.finditer(r'(?m)^([0-9a-f]+)-([0-9a-f]+) (\S+) ([0-9a-f]+) \S+ (\d+)(.*)$', content))
            for index, h in enumerate(headers):
                start, end = (int(v, 16) for v in h.group(1, 2))
                if start <= addr < end:
                    body = content[h.end():headers[index+1].start() if index+1 < len(headers) else len(content)]
                    metrics = {key: int(value) for key, value in re.findall(r'(?m)^(\w+):\s+(\d+) kB$', body)}
                    return start, end, h[3], int(h[4], 16), int(h[5]), h[6].strip(), metrics
            raise AssertionError(f'guest mapping missing at {addr:x}')

        page = os.sysconf('SC_PAGESIZE')
        with open('Smaps\nFixture', 'w+b') as fixture:
            fixture.truncate(page * 9)
            with mmap.mmap(fixture.fileno(), page * 8, mmap.MAP_SHARED,
                           mmap.PROT_READ | mmap.PROT_WRITE, offset=page) as mapped:
                addr = ctypes.addressof(ctypes.c_char.from_buffer(mapped))
                for n in range(0, len(mapped), page):
                    mapped[n] = 42
                a, b, mode, off, inode, name, stats = region(addr)
                assert (a, b, mode, off, inode) == (addr, addr + len(mapped), 'rw-s', page, os.fstat(fixture.fileno()).st_ino), (a,b,mode,off,inode)
                assert name == r'/root/Documents/Smaps\012Fixture', name
                assert stats['KernelPageSize'] == page//1024 and stats['Size'] == stats['Rss'] == len(mapped)//1024, stats
                assert not {'Pss', 'Swap', 'Shared_Clean', 'Private_Dirty'}.intersection(stats), stats
                print(f"NT_P3_SMAPS_FILE {addr:x} {stats['Size']} {stats['Rss']} {off}")

        libc = ctypes.CDLL(None, use_errno=True)
        libc.mmap.restype = ctypes.c_void_p
        libc.mmap.argtypes = (ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_long)
        libc.munmap.argtypes = (ctypes.c_void_p, ctypes.c_size_t)
        length = 256 * 1024 * 1024
        addr = libc.mmap(None, length, mmap.PROT_READ | mmap.PROT_WRITE,
                         mmap.MAP_PRIVATE | mmap.MAP_ANONYMOUS | 0x4000, -1, 0)
        assert addr not in (None, ctypes.c_void_p(-1).value), ctypes.get_errno()
        try:
            a, b, mode, _, _, _, initial = region(addr)
            assert (a,b,mode) == (addr, addr + length, 'rw-p')
            assert initial['Size'] == length//1024 and initial['Rss'] == 0, initial
            for offset in (0, 16*page):
                ctypes.c_char.from_address(addr + offset).value = b'x'
            a, b, _, _, _, _, faulted = region(addr)
            assert (a,b) == (addr, addr + length) and faulted['Size'] == initial['Size'], faulted
            assert faulted['Rss'] == 2*page//1024, faulted
            print(f"NT_P3_SMAPS_LAZY {addr:x} {initial['Size']} {initial['Rss']} {faulted['Rss']}")
        finally:
            assert libc.munmap(addr, length) == 0
        PY
        printf '\n# nativeterm phase3 retained resolver\n' >> /etc/resolv.conf
        sha256sum phase3.txt /etc/resolv.conf > retained.sha256
        printf 'NT_P3_%s\n' VFS
        )
        """#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_VFS$"#)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_CASE separate$"#)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_SMAPS_FILE [0-9a-f]+ 32 32 4096$"#)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_SMAPS_LAZY [0-9a-f]+ 262144 0 8$"#)
        app.buttons["terminal.new"].tap()
        waitForTerminal(terminal, pattern: "linux:/#")
        showKeyboard(app)
        type(#"cd "$HOME/Documents" && sha256sum -c retained.sha256 && apk info -e python3 && PYTHONPATH="$HOME/.local/phase3-python" python3 -c 'import idna; assert idna.__version__ == "3.10"' && printf 'NT_P3_%s\n' SHARED"#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_SHARED$"#)
        capture("02-shared-alpine")

        app.terminate()
        XCTAssertEqual(app.state, .notRunning)
        let resumed = launchTerminal(app, rootID: rootID, trace: true)
        showKeyboard(app)
        type(#"cd "$HOME/Documents" && sha256sum -c retained.sha256 && test "$(stat -c '%a:%u:%g' phase3.txt)" = 640:0:0 && cmp phase3.txt hardlink && cmp phase3.txt symlink && grep -Fx '# nativeterm phase3 retained resolver' /etc/resolv.conf && printf 'NT_P3_%s\n' RESTORED"#, in: resumed)
        waitForTerminal(resumed, pattern: #"(?m)^NT_P3_RESTORED$"#)
        type(#"""
        (set -eu
        cd "$HOME/Documents"
        set -- $(cat case-inodes)
        test "$1" != "$2"
        test "$(stat -c '%i' Caseprobe)" = "$1"
        test "$(stat -c '%i' ProbeLink)" = "$1"
        test "$(stat -c '%i' caseprobe)" = "$2"
        test "$(cat Caseprobe)" = UPPER && test "$(cat caseprobe)" = lower
        test ! -e CaseProbe && test ! -e CASEPROBE
        test "$(cat casedir/Child)" = child
        printf 'NT_P3_%s\n' CASE_RESTORED
        )
        """#, in: resumed)
        waitForTerminal(resumed, pattern: #"(?m)^NT_P3_CASE_RESTORED$"#)
        type(#"""
        (set -eu
        cd "$HOME/Documents"
        apk --no-network info -e python3 py3-pip lua5.4 curl git openssh-client-default nano
        apk --no-network info -v | grep -E '^(python3|py3-pip|lua5.4|curl|git|openssh-client-default|nano)-[0-9]'
        PYTHONPATH="$HOME/.local/phase3-python" python3 - <<'PY'
        from pathlib import Path
        import idna
        assert Path('phase3.txt').read_bytes() == b'phase3 document\n'
        assert idna.__version__ == '3.10' and idna.encode('b\u00fccher.example') == b'xn--bcher-kva.example'
        print('NT_P3_PYTHON', idna.__version__)
        PY
        lua5.4 -e 'local f=assert(io.open("phase3.txt")); assert(f:read("*l")=="phase3 document"); print("NT_P3_LUA",_VERSION)'
        curl --fail --silent --show-error "file://$PWD/phase3.txt" -o curl-copy
        cmp phase3.txt curl-copy
        printf 'NT_P3_%s\n' CURL
        export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0
        git init -q local-repo
        cp phase3.txt local-repo/note.txt
        git -C local-repo add note.txt
        git -C local-repo -c user.name=NativeTerm -c user.email=fixture@example.invalid -c commit.gpgsign=false commit -qm fixture
        git -C local-repo show HEAD:note.txt > git-copy
        cmp phase3.txt git-copy
        printf 'NT_P3_%s\n' GIT
        ssh -F /dev/null -o CanonicalizeHostname=no -G fixture.example.invalid | grep -Fx 'hostname fixture.example.invalid'
        ssh-keygen -q -t ed25519 -N '' -f phase3-key
        ssh-keygen -Y sign -f phase3-key -n nativeterm phase3.txt
        ssh-keygen -Y check-novalidate -n nativeterm -s phase3.txt.sig <phase3.txt
        rm phase3-key phase3-key.pub phase3.txt.sig
        printf 'NT_P3_%s\n' SSH
        printf 'NT_P3_%s\n' OFFLINE_TOOLS
        )
        """#, in: resumed)
        waitForTerminal(resumed, pattern: #"(?m)^NT_P3_OFFLINE_TOOLS$"#, timeout: 70)
        capture("03-restored-alpine-tools")
        type(#"nano -I -v "$HOME/Documents/phase3.txt""#, in: resumed)
        waitForTerminal(resumed, pattern: #"/root/Documents/phase3\.txt\s+View"#)
        waitForTerminal(resumed, pattern: #"(?m)^\s*phase3 document\s*$"#)
        capture("04-nano-restored-document")
        app.buttons["terminal.key.control"].tap()
        resumed.typeText("x")
        waitForTerminal(resumed, pattern: #"(?m)^linux:~/Documents#"#)
        type(#"printf 'NT_P3_NANO_EXIT %s\n' "$?""#, in: resumed)
        waitForTerminal(resumed, pattern: #"(?m)^NT_P3_NANO_EXIT 0$"#)

        app.terminate()
        let control = launchTerminal(app, rootID: rootID, trace: true)
        showKeyboard(app)
        type(#"""
        python3 - <<'PY'
        import socket
        with socket.socket() as server:
            server.bind(('127.0.0.1', 0))
            server.listen()
            with socket.create_connection(server.getsockname(), timeout=3) as client:
                peer, _ = server.accept()
                with peer:
                    client.sendall(b'phase3')
                    assert peer.recv(6) == b'phase3'
        print('NT_P3_TRACE_CONTROL')
        PY
        """#, in: control)
        waitForTerminal(control, pattern: #"(?m)^NT_P3_TRACE_CONTROL$"#)
        app.terminate()
    }

    func testLegacyAlpineMigration() throws {
        XCUIDevice.shared.orientation = .portrait
        let environment = ProcessInfo.processInfo.environment
        let valid = try XCTUnwrap(environment["NATIVETERM_MIGRATION_VALID"].flatMap(UUID.init(uuidString:)))
        let invalid = try XCTUnwrap(environment["NATIVETERM_MIGRATION_INVALID"].flatMap(UUID.init(uuidString:)))
        let app = XCUIApplication()
        let terminal = launchTerminal(app, rootID: valid)
        showKeyboard(app)
        type(#"""
        (set -eu
        cd "$HOME/Documents"
        sha256sum -c retained.sha256
        test "$(stat -c '%a:%u:%g' phase3.txt)" = 640:0:0
        test "$(stat -c '%i' phase3.txt)" = "$(stat -c '%i' hardlink)"
        cmp phase3.txt hardlink
        cmp phase3.txt symlink
        test "$(cat CaseProbe)" = UPPER
        test ! -e caseprobe
        PYTHONPATH="$HOME/.local/phase3-python" python3 -c 'import idna; assert idna.__version__ == "3.10"'
        apk --no-network info -e python3
        printf 'lower after upgrade\n' > caseprobe
        test "$(cat CaseProbe)" = UPPER
        test "$(cat caseprobe)" = 'lower after upgrade'
        printf 'NT_P3_%s\n' MIGRATED
        )
        """#, in: terminal)
        waitForTerminal(terminal, pattern: #"(?m)^NT_P3_MIGRATED$"#)
        capture("01-migrated-alpine")
        app.terminate()
        let restored = launchTerminal(app, rootID: valid)
        showKeyboard(app)
        type(#"cd "$HOME/Documents" && test "$(cat CaseProbe)" = UPPER && test "$(cat caseprobe)" = 'lower after upgrade' && printf 'NT_P3_%s\n' MIGRATION_RESTORED"#, in: restored)
        waitForTerminal(restored, pattern: #"(?m)^NT_P3_MIGRATION_RESTORED$"#)
        app.terminate()

        _ = launchTerminal(app, rootID: invalid, waitForShell: false)
        let status = app.staticTexts["terminal.status"]
        let reported = NSPredicate(format: "label CONTAINS %@", "Could not open Alpine")
        expectation(for: reported, evaluatedWith: status)
        waitForExpectations(timeout: 15)
        capture("02-rejected-alpine-migration")
        app.terminate()
    }

    private func moreAction(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons["terminal.more"].tap()
        let action = app.buttons[title]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        return action
    }

    private func launchTerminal() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        return (app, launchTerminal(app))
    }

    private func launchTerminal(_ app: XCUIApplication, rootID: UUID? = nil, trace: Bool = false,
                                waitForShell: Bool = true, directClipboardFixture: String? = nil) -> XCUIElement {
        let evidenceID = UUID().uuidString
        app.launchEnvironment = ["NATIVETERM_UI_EVIDENCE_ID": evidenceID]
        if let fixture = ProcessInfo.processInfo.environment["NATIVETERM_PASTE_FIXTURE_ID"] {
            app.launchEnvironment["NATIVETERM_PASTE_FIXTURE_ID"] = fixture
        }
        if let directClipboardFixture {
            app.launchEnvironment.removeValue(forKey: "NATIVETERM_PASTE_FIXTURE_ID")
            app.launchEnvironment["NATIVETERM_DIRECT_CLIPBOARD_FIXTURE"] = directClipboardFixture
            app.launchArguments += ["-NTDirectClipboardReads", "YES"]
        }
        if let rootID { app.launchEnvironment["NATIVETERM_UI_ROOT_ID"] = rootID.uuidString }
        if trace { app.launchEnvironment["ISH_SYSTRACE"] = "1" }
        print("UI guest evidence \(evidenceID)")
        app.launch()
        let terminal = app.descendants(matching: .any).matching(identifier: "terminal.viewport").firstMatch
        XCTAssertTrue(terminal.waitForExistence(timeout: 10))
        if waitForShell { waitForTerminal(terminal, pattern: "linux:/#") }
        return terminal
    }

    private func showKeyboard(_ app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        if !keyboard.exists { app.buttons["terminal.keyboard"].tap() }
        XCTAssertTrue(keyboard.waitForExistence(timeout: 6))
    }

    private func rows(in size: String) -> Int {
        Int(size.split(separator: " ").dropFirst().first ?? "") ?? 0
    }

    private func transcript(_ terminal: XCUIElement) -> String {
        terminal.value as? String ?? ""
    }

    @discardableResult
    private func waitForTerminal(_ element: XCUIElement, pattern: String, timeout: TimeInterval = 12,
                                 file: StaticString = #filePath, line: UInt = #line) -> String {
        let predicate = NSPredicate { _, _ in
            self.transcript(element).range(of: pattern, options: .regularExpression) != nil
        }
        let succeeded = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [succeeded], timeout: timeout), .completed,
                       "Missing \(pattern) in terminal:\n\(transcript(element))", file: file, line: line)
        let text = transcript(element)
        return text.range(of: pattern, options: .regularExpression).map { String(text[$0]) } ?? ""
    }

    private func type(_ text: String, in terminal: XCUIElement) {
        terminal.typeText(text + "\n")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

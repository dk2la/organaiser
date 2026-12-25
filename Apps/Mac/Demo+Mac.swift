#if DEBUG
import AppKit
import OrganaiserCore

extension Demo {
    /// Also while the app stays in the background, where no window can become the main one.
    @MainActor
    private var mainWindow: NSWindow? { NSApp.windows.first { !($0 is NSPanel) && $0.frame.height > 300 } }

    /// Opens the window at the place and size the launch arguments ask for.
    @MainActor
    func show(_ navigator: AppNavigator, _ tracker: TrackerModel) async {
        if let appearance = value("appearance") {
            NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
        resizeWindow()
        if let area { navigator.show(area) }
        if let view = value("view") {
            navigator.show(.tracker)
            await tracker.refresh()
            switch view {
            case "today": tracker.open(.today)
            case "all": tracker.open(.allTasks)
            case "none": tracker.open(.withoutProject)
            default:
                tracker.savedViews.first { $0.name == view }.map { tracker.open(.saved($0.id)) }
                tracker.projects.first { $0.key == view }.map { tracker.open(.project($0.id)) }
            }
        }
        await openPage(navigator, tracker)
        if value("layout") == "board" { tracker.options.setLayout(.board) }
        if let key = value("task") { await tracker.openTask(withKey: key) }
        await takePicture()
    }

    /// `--demo-page=<settings page>`, `=settings.<Project key>`, `=epics.<Project key>` or `=epic.<Project key>` for
    /// the first one.
    @MainActor
    private func openPage(_ navigator: AppNavigator, _ tracker: TrackerModel) async {
        let parts = (value("page") ?? "").split(separator: ".").map(String.init)
        guard let name = parts.first else { return }
        if let page = SettingsPage(rawValue: name) { return navigator.open(settings: page) }
        await tracker.refresh()
        guard let project = tracker.projects.first(where: { $0.key == parts.last }) else { return }
        navigator.show(.tracker)
        switch name {
        case "epics": navigator.open(.epics(project.id))
        case "epic": tracker.epics.first { $0.projectID == project.id }.map { navigator.open(.epic($0.id)) }
        default: navigator.open(.projectSettings(project.id))
        }
    }

    @MainActor
    private func resizeWindow() {
        let size = (value("window") ?? "1200x800").split(separator: "x").compactMap { Double($0) }
        guard size.count == 2, let window = mainWindow else { return }
        window.setContentSize(NSSize(width: size[0], height: size[1]))
        window.center()
    }

    /// `--demo-shot=<file.png>`: draws the window into a picture and quits. The app draws itself, so this needs no
    /// permission to record the screen. `--demo-keys=<keys>` presses keys first, such as `q` or `cmd+k,down,return`;
    /// `text:hello` types, `do:newProject` runs an action that has no key, `file:/some/text.md` types what is in
    /// the file, `click:200-300` clicks into the text there, from the top left, and `wait` lets a moment pass.
    @MainActor
    private func takePicture() async {
        guard let file = value("shot") else { return }
        try? await _Concurrency.Task.sleep(for: .seconds(1.5))
        guard let window = mainWindow else { exit(1) }
        resizeWindow()  // The window may have got the size it had last time meanwhile.
        try? await _Concurrency.Task.sleep(for: .milliseconds(300))
        for key in (value("keys") ?? "").split(separator: ",").map(String.init) {
            press(key, in: window)
            let isLong = key.hasPrefix("text:") || key == "wait"
            try? await _Concurrency.Task.sleep(for: .milliseconds(isLong ? 600 : 300))
        }
        try? await _Concurrency.Task.sleep(for: .seconds(1))
        if let view = window.contentView?.superview, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: file))
        }
        exit(0)
    }

    @MainActor
    private func press(_ name: String, in window: NSWindow) {
        if name.hasPrefix("text:") {
            for character in name.dropFirst(5) { send(String(character), code: 0, [], to: window) }
            return
        }
        if name.hasPrefix("do:") { return WindowKeysView.demoPerforms(String(name.dropFirst(3))) }
        if name.hasPrefix("file:") { return type(file: String(name.dropFirst(5)), in: window) }
        if name.hasPrefix("click:") { return click(name.dropFirst(6), in: window) }
        if name == "wait" { return }
        var parts = name.split(separator: "+").map(String.init)
        guard let key = parts.popLast() else { return }
        var flags: NSEvent.ModifierFlags = []
        if parts.contains("cmd") { flags.insert(.command) }
        if parts.contains("shift") || key == "?" { flags.insert(.shift) }
        if parts.contains("alt") { flags.insert(.option) }
        let special: [String: (String, UInt16)] = [
            "return": ("\r", 36), "escape": ("\u{1b}", 53), "delete": ("\u{7f}", 51), "tab": ("\t", 48),
            "space": (" ", 49),
            "down": ("\u{F701}", 125), "up": ("\u{F700}", 126), "left": ("\u{F702}", 123), "right": ("\u{F703}", 124)
        ]
        let codes: [Character: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
            "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40,
            "/": 44, "?": 44, "n": 45, "m": 46
        ]
        let typed = flags.contains(.shift) ? key.uppercased() : key
        let (text, code) = special[key] ?? (typed, codes[key.first ?? "a"] ?? 0)
        send(text, code: code, flags, to: window)
    }

    /// Into the text with the cursor, all at once.
    @MainActor
    private func type(file: String, in window: NSWindow) {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return }
        (window.firstResponder as? NSTextView)?
            .insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    @MainActor
    private func click(_ place: Substring, in window: NSWindow) {
        let place = place.split(separator: "-").compactMap { Double($0) }
        guard place.count == 2, let height = window.contentView?.superview?.bounds.height else { return }
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: NSPoint(x: place[0], y: height - place[1]), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)
        }
        // A window in the background would take the click for the one that brings it to the front.
        guard let down = event(.leftMouseDown), let content = window.contentView,
              let view = content.hitTest(content.superview?.convert(down.locationInWindow, from: nil) ?? .zero)
        else { return }
        if view.acceptsFirstResponder { window.makeFirstResponder(view) }
        // First the end, which a view waits for as soon as it gets the click.
        event(.leftMouseUp).map { window.postEvent($0, atStart: false) }
        view.mouseDown(with: down)
    }

    /// Through the app, so that `WindowKeys` sees it as a key the user pressed.
    @MainActor
    private func send(_ text: String, code: UInt16, _ flags: NSEvent.ModifierFlags, to window: NSWindow) {
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
            isARepeat: false, keyCode: code) else { return }
        if WindowKeysView.demoTakes(event) { return }
        guard flags.contains(.command) else { return window.sendEvent(event) }
        if window.contentView?.performKeyEquivalent(with: event) != true { WindowKeysView.demoMenuTakes(event) }
    }
}
#endif

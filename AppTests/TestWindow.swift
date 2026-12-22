import AppKit
import SwiftUI
import Testing
@testable import Roster

extension NSWindow {
    /// For every window a test opens. The fade as a window closes never ends in an app that isn't in front, and each one
    /// keeps a thread. After 64 of them, macOS can't open a file panel.
    func closeCleanly() {
        isReleasedWhenClosed = false
        animationBehavior = .none
    }
}

/// A real window with a SwiftUI view in it. The test app is never in front, so keys are sent straight to the window, and
/// buttons are pressed the way VoiceOver presses them.
@MainActor
final class TestWindow {
    private final class KeyWindow: NSWindow {
        var isInFront = false
        override var canBecomeKey: Bool { true }
        override var isKeyWindow: Bool { isInFront || super.isKeyWindow }
    }

    let window: NSWindow
    /// The sheet that's open, or else the window. A sheet can have a sheet of its own.
    var front: NSWindow {
        var front = window
        while let sheet = front.attachedSheet { front = sheet }
        return front
    }

    init(_ view: some View) {
        window = KeyWindow(contentViewController: NSHostingController(rootView: view))
        window.closeCleanly()
        // Otherwise SwiftUI doesn't say what's in the window.
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true), with: "AXEnhancedUserInterface")
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    // MARK: Keys

    enum Key {
        case up, down, left, right, shiftDown, enter, optionReturn, escape, tab, delete, space, commandN, commandZ, commandBracket, commandReturn, commandD, commandR, moveUp, moveDown

        var code: UInt16 {
            switch self {
            case .up, .moveUp: 126
            case .down, .moveDown, .shiftDown: 125
            case .left: 123
            case .right: 124
            case .enter, .optionReturn, .commandReturn: 36
            case .commandD: 2
            case .commandR: 15
            case .escape: 53
            case .tab: 48
            case .delete: 51
            case .space: 49
            case .commandN: 45
            case .commandZ: 6
            case .commandBracket: 33
            }
        }

        var characters: String {
            switch self {
            case .up, .moveUp: "\u{F700}"
            case .down, .moveDown, .shiftDown: "\u{F701}"
            case .left: "\u{F702}"
            case .right: "\u{F703}"
            case .enter, .optionReturn, .commandReturn: "\r"
            case .commandD: "d"
            case .commandR: "r"
            case .escape: "\u{1B}"
            case .tab: "\t"
            case .delete: "\u{7F}"
            case .space: " "
            case .commandN: "n"
            case .commandZ: "z"
            case .commandBracket: "["
            }
        }

        var modifiers: NSEvent.ModifierFlags {
            switch self {
            case .up, .down, .left, .right: [.function, .numericPad]
            case .shiftDown: [.shift, .function, .numericPad]
            case .moveUp, .moveDown: [.command, .option, .function, .numericPad]
            case .optionReturn: .option
            case .commandN, .commandZ, .commandBracket, .commandReturn, .commandD, .commandR: .command
            default: []
            }
        }
    }

    /// Presses a letter where there's nothing to type in.
    func press(letter: String) throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: front.windowNumber,
            context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: 0))
        front.sendEvent(event)
    }

    /// - Parameter isForText: Skips the window's buttons, so the key goes straight to what has the cursor.
    func press(_ key: Key, isForText: Bool = false) throws {
        let window = front
        // Outside a text field, only a window that's in front moves the cursor along itself.
        if key == .tab, !(window.firstResponder is NSTextView) { return window.selectNextKeyView(nil) }
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: key.modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: key.characters, charactersIgnoringModifiers: key.characters,
            isARepeat: false, keyCode: key.code))
        if isForText { window.firstResponder?.keyDown(with: event) } else if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
    }

    /// Presses a key where the cursor is, and ends the undo step. In an app that's really running, the event loop does
    /// that after every event. In the tests nothing does, so everything since the window opened would be one step.
    func pressKey(_ key: Key) throws {
        try press(key, isForText: true)
        UndoManager.perform(NSSelectorFromString("_endTopLevelGroupings"))
    }

    /// Types one key at a time, each its own event.
    func typeKeys(_ text: String) throws {
        for character in text {
            try type(String(character))
            UndoManager.perform(NSSelectorFromString("_endTopLevelGroupings"))
        }
    }

    /// Types where the cursor is.
    func type(_ text: String) throws {
        let editor = try #require(front.firstResponder as? NSTextView)
        for character in text { editor.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }

    /// The name of the field the cursor is in, the way VoiceOver would hear it.
    var focus: String? {
        guard let field = fieldWithCursor else { return nil }
        // SwiftUI only names its fields once something asks.
        _ = elements(front.contentView)
        return [field.accessibilityLabel(), field.cell?.accessibilityLabel(), prompt].compactMap(\.self).first { !$0.isEmpty }
    }

    /// The gray hint in the field the cursor is in.
    var prompt: String? {
        [fieldWithCursor?.placeholderString, fieldWithCursor?.placeholderAttributedString?.string].compactMap(\.self).first { !$0.isEmpty }
    }

    private var fieldWithCursor: NSTextField? { (front.firstResponder as? NSTextView)?.delegate as? NSTextField }

    /// Does what a menu item like Select All does: the first thing that can, starting at the cursor.
    func choose(_ action: Selector) throws {
        var responder = front.firstResponder
        while let next = responder, !next.responds(to: action) { responder = next.nextResponder }
        _ = try #require(responder).perform(action, with: nil)
    }

    // MARK: The mouse

    /// The middle of something that can be pressed, where the mouse would go.
    func point(_ name: String) throws -> CGPoint {
        let element = try #require(button(name), "There's no “\(name)” button in \(texts)")
        let frame = try #require((element.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue)
        return front.convertPoint(fromScreen: CGPoint(x: frame.midX, y: frame.midY))
    }

    func mouse(_ type: NSEvent.EventType, at point: CGPoint, _ modifiers: NSEvent.ModifierFlags = []) throws {
        if type == .leftMouseDown { takeClicks(at: point) }
        let event = try #require(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: front.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
        front.sendEvent(event)
    }

    /// Views ignore a click that would bring their window to the front, and the test app is never in front.
    private func takeClicks(at point: CGPoint) {
        let yes: @convention(block) (AnyObject, NSEvent?) -> Bool = { _, _ in true }
        var view = front.contentView?.superview?.hitTest(point)
        while let next = view {
            class_replaceMethod(Swift.type(of: next), #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(yes), "B@:@")
            view = next.superview
        }
    }

    /// Presses the mouse on something and lets go.
    func clickMouse(on name: String, _ modifiers: NSEvent.ModifierFlags = []) async throws {
        let point = try point(name)
        try mouse(.leftMouseDown, at: point, modifiers)
        try mouse(.leftMouseUp, at: point, modifiers)
        // SwiftUI may wait to see if it's a double click.
        try await Task.sleep(for: .milliseconds(50))
    }

    /// Clicks a line of a list. A list chooses nothing unless its window is in front, so from here on this one says it is.
    /// It also waits for the mouse to come up before it goes on, so that has to be on its way first.
    func clickRow(at point: CGPoint) throws {
        (window as? KeyWindow)?.isInFront = true
        takeClicks(at: point)
        let events = try [NSEvent.EventType.leftMouseDown, .leftMouseUp].map {
            try #require(NSEvent.mouseEvent(
                with: $0, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: front.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: $0 == .leftMouseUp ? 0 : 1))
        }
        front.postEvent(events[1], atStart: false)
        front.sendEvent(events[0])
    }

    /// What a right-click offers at a point. Nil if it does nothing there.
    func menu(at point: CGPoint) throws -> [String]? {
        let event = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: front.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        var view = front.contentView?.superview?.hitTest(point)
        while let next = view {
            if let menu = next.menu(for: event) { return menu.items.map(\.title) }
            view = next.superview
        }
        return nil
    }

    /// Presses the mouse on something and moves it, without letting go.
    func startDragging(_ name: String, to end: CGPoint) async throws {
        let start = try point(name)
        try mouse(.leftMouseDown, at: start)
        for step in 1...8 {
            let part = CGFloat(step) / 8
            try mouse(.leftMouseDragged, at: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part))
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    func drag(_ name: String, to end: CGPoint) async throws {
        try await startDragging(name, to: end)
        try mouse(.leftMouseUp, at: end)
    }

    // MARK: What's showing

    /// SwiftUI's accessibility elements only answer when they're asked by name. The rows and cells of a table only know an
    /// older way of asking.
    private func ask(_ element: NSObject, _ question: String) -> Any? {
        let selector = NSSelectorFromString(question), older = NSSelectorFromString("accessibilityAttributeValue:")
        if element.responds(to: selector) { return element.perform(selector)?.takeUnretainedValue() }
        let names = ["accessibilityChildren": "AXChildren", "accessibilityRole": "AXRole", "accessibilityLabel": "AXDescription", "accessibilityTitle": "AXTitle",
            "accessibilityValue": "AXValue"]
        guard let name = names[question], element.responds(to: older) else { return nil }
        return element.perform(older, with: name)?.takeUnretainedValue()
    }

    private func elements(_ root: NSObject?, depth: Int = 0) -> [NSObject] {
        guard let root, depth < 60 else { return [] }
        let children = ask(root, "accessibilityChildren") as? [NSObject] ?? []
        return [root] + children.flatMap { elements($0, depth: depth + 1) }
    }

    /// A menu's title has a font and a color.
    private func words(_ element: NSObject, _ question: String) -> String {
        let answer = ask(element, question)
        return answer as? String ?? (answer as? NSAttributedString)?.string ?? ""
    }

    private func name(_ element: NSObject) -> String {
        let names = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].map { words(element, $0) }
        return names.first { !$0.isEmpty } ?? ""
    }

    /// Every piece of text a screen reader would find, in order. A text field has a name, and then what's typed in it.
    var texts: [String] {
        elements(front.contentView).flatMap { element in
            let name = name(element), isField = ["AXTextField", "AXTextArea"].contains(ask(element, "accessibilityRole") as? String)
            let typed = isField ? words(element, "accessibilityValue") : ""
            return typed == name ? [name] : [name, typed]
        }.filter { !$0.isEmpty }
    }

    /// What something is set to, like a pop-up menu.
    func value(_ name: String) -> String? {
        // A table's header, or a title in front of it, can have the same name as a field.
        elements(front.contentView).lazy.filter { self.name($0) == name && self.ask($0, "accessibilityRole") as? String != "AXStaticText" }
            .compactMap { self.ask($0, "accessibilityValue") as? String }.first
    }

    /// Where something is in the window.
    func frame(of name: String) -> CGRect? {
        elements(front.contentView).first { self.name($0).hasPrefix(name) }
            .flatMap { ($0.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue }.map(front.convertFromScreen)
    }

    func shows(_ text: String) -> Bool { texts.contains { $0.contains(text) } }

    /// What tooltips say. SwiftUI gives a screen reader the same words.
    var tooltips: [String] { elements(front.contentView).compactMap { ask($0, "accessibilityHelp") as? String }.filter { !$0.isEmpty } }

    /// Anything that can be pressed.
    private func button(_ name: String) -> NSObject? {
        let roles: Set<NSAccessibility.Role> = [.button, .link, .checkBox, .radioButton, .popUpButton]
        return elements(front.contentView).first {
            roles.contains(.init(rawValue: ask($0, "accessibilityRole") as? String ?? "")) && self.name($0).contains(name)
        }
    }

    private func parents(of element: NSObject) -> String {
        sequence(first: element) { self.ask($0, "accessibilityParent") as? NSObject }.dropFirst().prefix(3)
            .map { "\(ask($0, "accessibilityRole") as? String ?? "?") “\(name($0))”" }.joined(separator: " in ")
    }

    /// Controls a screen reader could only call "button" or "text field". What's typed or chosen isn't a name.
    var namelessControls: [String] {
        let roles: Set<NSAccessibility.Role> = [
            .button, .link, .checkBox, .radioButton, .popUpButton, .menuButton, .textField, .textArea, .comboBox, .slider, .incrementor, .disclosureTriangle, .colorWell, .init(rawValue: "AXDateTimeArea"),
        ]
        return elements(front.contentView).compactMap { element in
            // macOS's own parts: scroll bars, and the arrows in a date picker, which has a name itself. A tag in a tag field
            // says what it is.
            let part = "\(Swift.type(of: element))"
            guard let role = ask(element, "accessibilityRole") as? String, roles.contains(.init(rawValue: role)),
                !part.contains("ScrollerPart"), !part.contains("Stepper"), part != "NSAccessibilityReparentingCellProxy"
            else { return nil }
            let titled = (ask(element, "accessibilityTitleUIElement") as? NSObject).map(name) ?? ""
            // A pop-up's title is what's chosen.
            let names = [words(element, "accessibilityLabel"), role == "AXPopUpButton" ? "" : words(element, "accessibilityTitle"), titled]
            guard names.allSatisfy(\.isEmpty) else { return nil }
            return "\(role) \(part) “\(words(element, "accessibilityValue"))\(words(element, "accessibilityTitle"))” at \((element.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero) in \(parents(of: element))"
        }
    }

    func isEnabled(_ name: String) -> Bool { button(name)?.value(forKey: "accessibilityEnabled") as? Bool ?? false }

    func click(_ name: String) throws {
        let button = try #require(button(name), "There's no “\(name)” button in \(texts)")
        _ = button.perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    func views<V: NSView>(_ type: V.Type, in view: NSView? = nil) -> [V] {
        guard let view = view ?? front.contentView else { return [] }
        return ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }
}

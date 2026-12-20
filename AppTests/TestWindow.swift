import AppKit
import SwiftUI
import Testing
@testable import Roster

/// A real window with a SwiftUI view in it. The test app is never in front, so keys are sent straight to the window, and
/// buttons are pressed the way VoiceOver presses them.
@MainActor
final class TestWindow {
    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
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
        window.isReleasedWhenClosed = false
        // Otherwise SwiftUI doesn't say what's in the window.
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true), with: "AXEnhancedUserInterface")
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    // MARK: Keys

    enum Key {
        case up, down, enter, optionReturn, escape, tab, delete, space, commandN, commandZ, commandBracket, commandReturn, commandD, commandR, moveUp, moveDown

        var code: UInt16 {
            switch self {
            case .up, .moveUp: 126
            case .down, .moveDown: 125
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
            case .down, .moveDown: "\u{F701}"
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
            case .up, .down: [.function, .numericPad]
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

    /// The name of the field the cursor is in, or its prompt for SwiftUI's fields, which keep their names to themselves.
    var focus: String? {
        guard let field = (front.firstResponder as? NSTextView)?.delegate as? NSTextField else { return nil }
        return [field.accessibilityLabel(), field.placeholderString, field.placeholderAttributedString?.string].compactMap(\.self).first { !$0.isEmpty }
    }

    // MARK: What's showing

    /// SwiftUI's accessibility elements only answer when they're asked by name.
    private func ask(_ element: NSObject, _ question: String) -> Any? {
        let selector = NSSelectorFromString(question)
        return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
    }

    private func elements(_ root: NSObject?, depth: Int = 0) -> [NSObject] {
        guard let root, depth < 60 else { return [] }
        let children = ask(root, "accessibilityChildren") as? [NSObject] ?? []
        return [root] + children.flatMap { elements($0, depth: depth + 1) }
    }

    private func name(_ element: NSObject) -> String {
        let names = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].map { ask(element, $0) as? String ?? "" }
        return names.first { !$0.isEmpty } ?? ""
    }

    /// Every piece of text a screen reader would find, in order.
    var texts: [String] { elements(front.contentView).map(name).filter { !$0.isEmpty } }

    /// What something is set to, like a pop-up menu.
    func value(_ name: String) -> String? {
        elements(front.contentView).first { self.name($0) == name }.flatMap { ask($0, "accessibilityValue") as? String }
    }

    func shows(_ text: String) -> Bool { texts.contains { $0.contains(text) } }

    /// Anything that can be pressed.
    private func button(_ name: String) -> NSObject? {
        let roles: Set<NSAccessibility.Role> = [.button, .link, .checkBox, .radioButton, .popUpButton]
        return elements(front.contentView).first {
            roles.contains(.init(rawValue: ask($0, "accessibilityRole") as? String ?? "")) && self.name($0).contains(name)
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

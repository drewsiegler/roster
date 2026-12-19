import AppKit
import ObjectiveC

/// Keeps selected text from leaving Roster through macOS's menus, so that copying is the only way out of them.
@MainActor
final class TextMenus: NSObject {
    /// What stays in a text field's right-click menu. Anything else goes, including what a later macOS adds.
    private static let kept: Set<Selector> = [
        #selector(NSText.cut(_:)), #selector(NSText.copy(_:)), #selector(NSText.paste(_:)), #selector(NSTextView.pasteAsPlainText(_:)),
    ]

    override init() {
        super.init()
        Self.refuseServices
        NotificationCenter.default.addObserver(
            self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
    }

    /// This is sent after macOS has added its own items and before the menu is drawn.
    @objc private func menuOpened(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu, !Self.isInMenuBar(menu), menu.items.contains(where: Self.isKept) else { return }
        menu.allowsContextMenuPlugIns = false
        menu.automaticallyInsertsWritingToolsItems = false
        for item in menu.items where !Self.isKept(item) { menu.removeItem(item) }
    }

    private static func isKept(_ item: NSMenuItem) -> Bool { item.action.map(kept.contains) ?? false }

    private static func isInMenuBar(_ menu: NSMenu) -> Bool {
        sequence(first: menu, next: \.supermenu).contains { $0 === NSApp.mainMenu }
    }

    /// A text view gives its selected text to any Service that asks, and a Service can have a keyboard shortcut, so
    /// taking the Services menu away isn't enough. SwiftUI's text views can't be subclassed, so this changes the one
    /// method for all of them.
    private static let refuseServices: Void = {
        let asked = #selector(NSTextView.validRequestor(forSendType:returnType:))
        let refuse: @convention(block) (NSTextView, NSString?, NSString?) -> AnyObject? = { _, _, _ in nil }
        guard let method = class_getInstanceMethod(NSTextView.self, asked) else { return }
        class_replaceMethod(NSTextView.self, asked, imp_implementationWithBlock(refuse), method_getTypeEncoding(method))
    }()
}

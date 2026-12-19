import AppKit
import SwiftUI

/// Makes every Roster window blank in screen sharing, recordings and screenshots.
@MainActor
final class ScreenShareProtection: NSObject {
    var isOn: Bool {
        didSet { applyToEveryWindow() }
    }

    private var menuObserver: CFRunLoopObserver?
    var isWatchingMenus: Bool { menuObserver != nil }

    init(isOn: Bool) {
        self.isOn = isOn
        super.init()
        // This is sent after every event, so it reaches sheets, popovers and panels as soon as they exist.
        NotificationCenter.default.addObserver(
            self, selector: #selector(applyToEveryWindow), name: NSApplication.didUpdateNotification, object: nil)
        // An open menu has its own window, and no events are sent until it closes.
        NotificationCenter.default.addObserver(
            self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(menuClosed), name: NSMenu.didEndTrackingNotification, object: nil)
        applyToEveryWindow()
    }

    func apply(to window: NSWindow) {
        let sharingType: NSWindow.SharingType = isOn ? .none : .readOnly
        if window.sharingType != sharingType { window.sharingType = sharingType }
    }

    @objc private func applyToEveryWindow() {
        NSApp.windows.forEach(apply)
    }

    /// Checks on every pass of the run loop, which catches submenus as they open too.
    @objc private func menuOpened() {
        guard menuObserver == nil else { return }
        let passes: CFRunLoopActivity = [.entry, .beforeTimers, .beforeWaiting]
        menuObserver = CFRunLoopObserverCreateWithHandler(nil, passes.rawValue, true, 0) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.applyToEveryWindow() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), menuObserver, .commonModes)
    }

    @objc private func menuClosed() {
        guard let menuObserver else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), menuObserver, .commonModes)
        self.menuObserver = nil
    }
}

/// Protects a window before it's first drawn. Put it behind the content of each scene and sheet.
struct ScreenShareProtected: NSViewRepresentable {
    let protection: ScreenShareProtection

    func makeNSView(context: Context) -> NSView { ProtectingView(protection: protection) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class ProtectingView: NSView {
        let protection: ScreenShareProtection

        init(protection: ScreenShareProtection) {
            self.protection = protection
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used from a nib") }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if let window { protection.apply(to: window) }
        }
    }
}

import AppKit
import Testing
@testable import Roster

@MainActor
struct ScreenShareProtectionTests {
    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func coversWindowsThatExistAndWindowsMadeLater() {
        let before = makeWindow()
        let protection = ScreenShareProtection(isOn: true)
        #expect(before.sharingType == .none)

        let later = makeWindow()
        let sheet = makeWindow()
        NotificationCenter.default.post(name: NSApplication.didUpdateNotification, object: NSApp)
        #expect(later.sharingType == .none)
        #expect(sheet.sharingType == .none)
        withExtendedLifetime(protection) {}
    }

    /// Xcode's test runner won't let a window go back from `.none`, so this records what Roster asks for instead.
    private final class RecordingWindow: NSWindow {
        private var requested = NSWindow.SharingType.readOnly
        override var sharingType: NSWindow.SharingType {
            get { requested }
            set { requested = newValue }
        }
    }

    @Test func turningItOffAndOnChangesEveryWindow() {
        let window = RecordingWindow(contentRect: .init(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let protection = ScreenShareProtection(isOn: true)
        protection.isOn = false
        #expect(window.sharingType == .readOnly)
        protection.isOn = true
        #expect(window.sharingType == .none)
    }

    /// No event reaches the app while a menu is open, so the usual sweep would miss the menu's own window.
    @Test func menusAreHiddenWhileOpen() {
        let protection = ScreenShareProtection(isOn: true)
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
        let menuWindow = makeWindow()
        RunLoop.main.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.2))
        #expect(menuWindow.sharingType == .none)

        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: NSMenu())
        #expect(!protection.isWatchingMenus)
    }
}

import AppKit
import Testing
@testable import Roster

@MainActor
struct SecretPasteboardTests {
    /// Private to the test, so Drew's clipboard isn't touched.
    private let pasteboard = NSPasteboard.withUniqueName()

    @Test func marksTheCopyAsConcealed() {
        let secret = SecretPasteboard(pasteboard: pasteboard)
        secret.copy("FAKE-KEY")
        #expect(pasteboard.string(forType: .string) == "FAKE-KEY")
        #expect(pasteboard.types?.contains(SecretPasteboard.concealedType) == true)
        withExtendedLifetime(secret) {}
    }

    @Test func clearsItselfAfterTheTimeIsUp() async throws {
        let secret = SecretPasteboard(pasteboard: pasteboard, clearAfter: .milliseconds(100))
        secret.copy("FAKE-KEY")
        #expect(pasteboard.string(forType: .string) == "FAKE-KEY")
        for _ in 0..<40 where pasteboard.string(forType: .string) != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(pasteboard.string(forType: .string) == nil)
        withExtendedLifetime(secret) {}
    }

    @Test func leavesSomethingCopiedLaterAlone() async throws {
        let secret = SecretPasteboard(pasteboard: pasteboard, clearAfter: .milliseconds(100))
        secret.copy("FAKE-KEY")
        pasteboard.clearContents()
        pasteboard.setString("a shopping list", forType: .string)
        try await Task.sleep(for: .milliseconds(300))
        secret.clear()
        #expect(pasteboard.string(forType: .string) == "a shopping list")
    }

    @Test func clearsRightAwayWhenAsked() {
        let secret = SecretPasteboard(pasteboard: pasteboard)
        secret.copy("FAKE-KEY")
        #expect(pasteboard.string(forType: .string) == "FAKE-KEY")
        secret.clear()
        #expect(pasteboard.string(forType: .string) == nil)
    }
}

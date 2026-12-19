import AppKit

/// Copies a secret for a short time, then clears it unless something else has been copied since.
@MainActor
final class SecretPasteboard {
    /// Clipboard managers that follow nspasteboard.org don't save entries marked with this.
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    private let pasteboard: NSPasteboard
    private let clearAfter: Duration
    private var changeCount: Int?
    private var clearing: Task<Void, Never>?

    init(pasteboard: NSPasteboard = .general, clearAfter: Duration = .seconds(90)) {
        self.pasteboard = pasteboard
        self.clearAfter = clearAfter
    }

    func copy(_ text: String) {
        // Keeps Universal Clipboard from sending it to Drew's other devices.
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: Self.concealedType)
        pasteboard.writeObjects([item])
        changeCount = pasteboard.changeCount

        clearing?.cancel()
        clearing = Task { [weak self, clearAfter] in
            try? await Task.sleep(for: clearAfter, clock: .continuous)
            if !Task.isCancelled { self?.clear() }
        }
    }

    /// Clears the secret now, if it's still what's on the pasteboard.
    func clear() {
        clearing?.cancel()
        clearing = nil
        if let changeCount, pasteboard.changeCount == changeCount { pasteboard.clearContents() }
        changeCount = nil
    }
}

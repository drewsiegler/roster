import AppKit
import RosterKit
import SwiftUI
import Testing
@testable import Roster

/// Measures what's drawn: the chip's background against the strongest color in its text.
@MainActor
struct ContrastTests {
    private func contrast(_ view: some View, _ look: NSAppearance.Name, _ setting: ColorSchemeContrast) throws -> Double {
        let host = NSHostingView(rootView: view.padding(4).background(Color(nsColor: .windowBackgroundColor)).environment(\._colorSchemeContrast, setting))
        host.appearance = NSAppearance(named: look)
        host.frame = .init(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)

        func light(_ color: NSColor) -> Double {
            func part(_ value: CGFloat) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * part(color.redComponent) + 0.7152 * part(color.greenComponent) + 0.0722 * part(color.blueComponent)
        }
        // Only the middle, inside the chip's edge.
        var lights: [Double] = []
        for x in picture.pixelsWide * 12 / 100 ..< picture.pixelsWide * 88 / 100 {
            for y in picture.pixelsHigh * 3 / 10 ..< picture.pixelsHigh * 7 / 10 {
                if let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) { lights.append(light(color)) }
            }
        }
        // Most of it is background.
        let background = try #require(Dictionary(grouping: lights) { ($0 * 200).rounded() }.values.max { $0.count < $1.count }?.first)
        return lights.map { (max($0, background) + 0.05) / (min($0, background) + 0.05) }.max() ?? 1
    }

    /// 4.5 to 1 is what the web's guidelines ask for with text this size.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func theChipsAreEasyToReadWithIncreaseContrast(_ look: NSAppearance.Name) throws {
        let chips: [(String, AnyView)] = [
            ("opposing", AnyView(EngagementChip(level: .init(kind: .org, rank: -1, name: "Unfriendly")))),
            ("engaged", AnyView(EngagementChip(level: .init(kind: .org, rank: 1, name: "Friendly")))),
            ("overdue", AnyView(FollowUpChip(day: "2026-12-01", today: "2026-12-22"))),
            ("later", AnyView(FollowUpChip(day: "2026-12-30", today: "2026-12-22"))),
        ]
        for (name, chip) in chips {
            let normal = try contrast(chip, look, .standard), increased = try contrast(chip, look, .increased)
            #expect(increased >= 4.5, "\(name): \(normal) normally, \(increased) with Increase Contrast")
        }
    }
}

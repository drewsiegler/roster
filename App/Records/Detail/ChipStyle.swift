import SwiftUI

/// A few words on a tinted capsule. With Increase Contrast on, the words are black or white and the color is in the edge.
private struct ChipStyle: ViewModifier {
    /// Nil for gray.
    let color: Color?
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .foregroundStyle(contrast == .increased ? AnyShapeStyle(.primary) : color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
            .background(color.map { AnyShapeStyle($0.opacity(0.15)) } ?? AnyShapeStyle(.quaternary.opacity(0.7)), in: .capsule)
            .overlay { if contrast == .increased { Capsule().strokeBorder(color ?? .secondary) } }
    }
}

extension View {
    func chip(_ color: Color?) -> some View { modifier(ChipStyle(color: color)) }
}

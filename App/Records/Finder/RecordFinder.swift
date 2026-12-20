import RosterKit
import SwiftUI

/// A field for a name and the records it finds. Arrow keys choose, and Return or a click takes one.
struct RecordFinder: View {
    @Bindable var search: RecordSearch
    let onChoose: (RecordSearch.Choice) -> Void
    var onOptionReturn: (RecordSearch.Choice) -> Void = { _ in }
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            FinderField(text: $search.text, name: "Name or email", prompt: "Name or email", fontSize: 15, keys: .init(
                onMove: search.move,
                onReturn: { if let choice = search.choice { onChoose(choice) } },
                onOptionReturn: { if let choice = search.choice { onOptionReturn(choice) } },
                onCancel: onCancel))
            FinderResults(search: search, onChoose: onChoose).frame(height: 290)
        }
    }
}

/// What a search has found, with the highlighted one in view.
struct FinderResults: View {
    let search: RecordSearch
    let onChoose: (RecordSearch.Choice) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(search.matches) { row(.record($0)) }
                    if let name = search.newName {
                        Text("Create “\(name)” as a new")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, search.matches.isEmpty ? 4 : 12)
                            .padding(.bottom, 4)
                        ForEach(RecordKind.allCases, id: \.self) { row(.new($0)) }
                    }
                }
                .padding(6)
            }
            .onChange(of: search.choice) { if let choice = search.choice { proxy.scrollTo(choice) } }
        }
        .overlay {
            if search.choices.isEmpty {
                Text(search.text.isEmpty ? "Type part of a name." : "No matches").foregroundStyle(.secondary)
            }
        }
        .listBox()
    }

    private func row(_ choice: RecordSearch.Choice) -> some View {
        Button { onChoose(choice) } label: { FinderRow(choice: choice, isChosen: choice == search.choice) }
            .buttonStyle(.plain)
            .id(choice)
            .accessibilityAddTraits(choice == search.choice ? .isSelected : [])
    }
}

extension View {
    /// A row of a list that the arrow keys move through from a text field.
    func highlighted(_ isChosen: Bool) -> some View {
        padding(.horizontal, 8)
            .padding(.vertical, 5)
            .foregroundStyle(isChosen ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : AnyShapeStyle(.primary))
            .background(isChosen ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
    }

    /// The box around such a list.
    func listBox() -> some View {
        background(.background, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
    }
}

extension Array where Element: Equatable {
    /// The one that's this many steps from `current`, stopping at the ends. Without a current one it starts at an end.
    func moved(from current: Element?, by step: Int) -> Element? {
        guard let current, let index = firstIndex(of: current) else { return step > 0 ? first : last }
        return self[Swift.min(Swift.max(index + step, 0), count - 1)]
    }
}

private struct FinderRow: View {
    let choice: RecordSearch.Choice
    let isChosen: Bool

    var body: some View {
        HStack(spacing: 8) {
            switch choice {
            case .record(let match):
                icon(match.kind)
                VStack(alignment: .leading, spacing: 1) {
                    Text(match.name)
                    if let detail = match.detail { Text(detail).font(.caption).foregroundStyle(secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text(match.isArchived ? "Archived" : match.kind.singular).font(.caption).foregroundStyle(secondary)
            case .new(let kind):
                icon(kind)
                Text(kind.singular)
                Spacer(minLength: 0)
            }
        }
        .highlighted(isChosen)
    }

    private func icon(_ kind: RecordKind) -> some View {
        Image(systemName: kind.symbol).foregroundStyle(secondary).frame(width: 20).accessibilityHidden(true)
    }

    private var secondary: AnyShapeStyle {
        isChosen ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor).opacity(0.8)) : AnyShapeStyle(.secondary)
    }
}

import RosterKit
import SwiftUI

/// Quick Log: what happened, when, and who was there. It works with only the keyboard.
struct LogView: View {
    let records: RecordsModel
    @Bindable var logging: Logging
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isSummaryFocused: Bool
    @State private var mover = CursorMover()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(logging.title).font(.headline)
                if logging.wasInterrupted {
                    Text(logging.isAboutFollowUp ? "The follow-up is done, but Roster locked before you logged it." : "Roster locked before this was saved.").font(.callout).foregroundStyle(.secondary)
                } else if logging.isAboutFollowUp {
                    Text("The follow-up is done. You can log how it went.").font(.callout).foregroundStyle(.secondary)
                }
                if logging.email != nil {
                    Text(aboutEmail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            fields
            if logging.editing == nil { extras }
            if let complaint = logging.complaint {
                Text(complaint).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if logging.isAskingToDiscard { discardQuestion } else { buttons }
        }
        .padding(20)
        .frame(width: 520)
        .autocorrectionDisabled()
        .writingToolsBehavior(.disabled)
        .background(mover.reader)
        .onAppear { isSummaryFocused = true }
        .dropDestination(for: URL.self) { urls, _ in
            guard records.isLogging(anotherEmailIn: urls) else { return false }
            Task { await records.open(urls) }
            return true
        }
        // Writing on means keeping it.
        .onChange(of: logging.draft) { logging.isAskingToDiscard = false }
    }

    private var aboutEmail: String {
        "Filled in from who the email is from and to, its date and its subject. Roster never reads the message."
            + (logging.isMissingDate ? " The email doesn’t say when it was sent, so this starts with the time now." : "")
    }

    // MARK: What happened

    private var fields: some View {
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 10) {
            GridRow {
                Text("Summary")
                NamedTextField("Summary", text: $logging.summary, prompt: Text("Like “Coffee about the rent campaign”"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .focused($isSummaryFocused)
                    .onSubmit(mover.next)
            }
            GridRow {
                Text("Type")
                HStack {
                    KeyboardPicker(title: "Type", selection: $logging.type, choices: InteractionType.allCases.map { ($0, $0.title) })
                        .fixedSize()
                        .onKeyPress(.return) {
                            mover.next()
                            return .handled
                        }
                    Spacer()
                    Text("When").accessibilityHidden(true)
                    NamedTextField("When", text: $logging.when, prompt: Text(TypedDate.text(.now, isDay: false)))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 170)
                        .onSubmit(mover.next)
                }
            }
            // At the first name, which isn't a line of text.
            GridRow(alignment: .top) {
                Text("With").padding(.top, 5)
                VStack(alignment: .leading, spacing: 8) {
                    ParticipantsField(records: records, logging: logging, mover: mover, onCancel: cancel)
                    if !logging.sharing.isEmpty || !logging.strangers.isEmpty { EmailPeopleView(logging: logging) }
                }
            }
            GridRow(alignment: .top) {
                Text("Notes").padding(.top, 5)
                TextEditor(text: $logging.body)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .listBox()
                    .frame(height: 110)
                    .accessibilityLabel("Notes")
                    // Tab moves on here, as it does everywhere else in the sheet.
                    .onKeyPress(.tab) {
                        mover.next()
                        return .handled
                    }
            }
        }
    }

    // MARK: Follow-up and attendees

    @ViewBuilder private var extras: some View {
        VStack(alignment: .leading, spacing: 8) {
            if logging.canAddAttendees { KeyboardToggle("Add people as attendees", isOn: $logging.addsAttendees) }
            KeyboardToggle("Set a follow-up", isOn: $logging.hasFollowUp)
            if logging.hasFollowUp {
                VStack(alignment: .leading, spacing: 8) {
                    FollowUpFields(day: $logging.followUpDay, note: $logging.followUpNote, onReturn: mover.next)
                    if logging.asksWhoGetsFollowUp { followUpChoices }
                }
                .padding(.leading, 20)
            }
        }
    }

    private var followUpChoices: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(logging.chips) { chip in
                    HStack(alignment: .firstTextBaseline) {
                        KeyboardToggle(chip.name, isOn: Binding { logging.getsFollowUp(chip) } set: { logging.setFollowUp($0, for: chip) })
                        if let detail = logging.detail(of: chip) { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        if let day = chip.followUpOn {
                            Text(logging.getsFollowUp(chip) ? "replaces \(LinkDetails.typed(day))" : "stays \(LinkDetails.typed(day))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(8)
        }
        .frame(height: min(CGFloat(logging.chips.count) * 24 + 16, 100))
        .listBox()
    }

    // MARK: Closing

    private var buttons: some View {
        HStack {
            Text("⌘Return saves.").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(logging.isAboutFollowUp ? "Don’t Log" : "Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
            Button(logging.editing == nil ? "Log" : "Save") { if records.save(logging) { dismiss() } }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
        }
    }

    private var discardQuestion: some View {
        HStack {
            Text("Throw away what you wrote?").fontWeight(.medium)
            Spacer()
            Button("Discard") { dismiss() }.keyboardShortcut("d").help("Discard (⌘D)")
            Button("Keep Writing", role: .cancel) { logging.isAskingToDiscard = false }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.borderedProminent)
        }
    }

    private func cancel() {
        // The With field sends Esc here even while the question shows, and there it means no.
        if logging.isAskingToDiscard {
            logging.isAskingToDiscard = false
        } else if logging.hasWriting {
            logging.isAskingToDiscard = true
        } else {
            dismiss()
        }
    }
}

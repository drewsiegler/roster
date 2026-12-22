import Foundation
import Testing
@testable import RosterKit

/// Reading who an email is from and to, its subject and its date. Everyone here is made up.
struct EmailHeadersTests {
    private let directory: TemporaryDirectory

    init() throws { directory = try TemporaryDirectory() }

    private func read(_ text: String) throws -> EmailHeaders { try read(Data(text.utf8)) }

    private func read(_ data: Data) throws -> EmailHeaders {
        let url = directory.url.appending(path: "email.eml")
        try data.write(to: url)
        return try EmailHeaders.read(url)
    }

    private func people(_ header: String) throws -> [EmailHeaders.Mailbox] { try read("Date: x\n\(header)\n\nHi").people }

    private func subject(_ text: String) throws -> String { try read("From: a@example.org\nSubject: \(text)\n\nHi").subject }

    private func date(_ text: String) throws -> String? {
        try read("From: a@example.org\nDate: \(text)\n\nHi").date.map(Timestamp.string)
    }

    // MARK: What's read

    @Test func anEmailSaysWhoWhenAndWhatAbout() throws {
        let email = try read("""
            Return-Path: <bounce@example.org>\r
            From: Jordan Example <jordan@example.org>\r
            To: Sam Sample <sam@example.org>, casey@example.org\r
            Cc: "Riley Test" <riley@example.org>\r
            Subject: Zoning meeting\r
            Date: Wed, 16 Dec 2026 09:14:03 -0800\r
            Message-ID: <1@example.org>\r
            \r
            Hi Sam
            """)
        #expect(email.subject == "Zoning meeting")
        #expect(email.date.map(Timestamp.string) == "2026-12-16T17:14:03.000Z")
        #expect(email.people == [
            .init(name: "Jordan Example", address: "jordan@example.org"), .init(name: "Sam Sample", address: "sam@example.org"),
            .init(name: nil, address: "casey@example.org"), .init(name: "Riley Test", address: "riley@example.org"),
        ])
    }

    /// The message could hold anything, and Roster has no use for it.
    @Test(arguments: ["\n", "\r\n"])
    func itStopsBeforeTheMessage(lineBreak: String) throws {
        let head = ["From: jordan@example.org", "Subject: Hello"].joined(separator: lineBreak) + lineBreak
        let message = lineBreak + "To: secret@example.org" + lineBreak + "Subject: Not this" + lineBreak + String(repeating: "x", count: 5_000_000)
        let email = try read(head + message)
        #expect(email.people.map(\.address) == ["jordan@example.org"] && email.subject == "Hello")

        let file = try FileHandle(forReadingFrom: directory.url.appending(path: "email.eml"))
        defer { try? file.close() }
        #expect(try EmailHeaders.head(of: file) == Data(head.utf8))
        #expect(try file.offset() < 10_000)
    }

    /// Old Mac apps end a line with only a carriage return.
    @Test func itStopsBeforeTheMessageWithOldMacLineBreaks() throws {
        let email = try read("From: jordan@example.org\rSubject: Hello\r there\r\rTo: secret@example.org\rHi, other@example.org, bye")
        #expect(email.people.map(\.address) == ["jordan@example.org"] && email.subject == "Hello there")
        // The blank line can come after the part that's read first.
        let long = "From: jordan@example.org\rX-Long: " + String(repeating: "x", count: 4096 - 36)
        for extra in 0...4 { #expect(try read(long + String(repeating: "x", count: extra) + "\r\rTo: secret@example.org\r").people.count == 1) }
        // A file that was converted twice has two of them before each line feed.
        #expect(try read("From: jordan@example.org\r\r\nTo: sam@example.org\r\r\n\r\r\nCc: secret@example.org\r\r\n").people.count == 2)
    }

    @Test func aFileThatNeverGetsToAMessageIsReadUpToALimit() throws {
        let email = try read("From: jordan@example.org\nX-Long: " + String(repeating: "x", count: 3_000_000) + "\nSubject: Too far down")
        #expect(email.people.count == 1 && email.subject.isEmpty)
        #expect(try read("From: jordan@example.org\nSubject: No message").subject == "No message")
    }

    @Test func foldedLinesAreJoined() throws {
        #expect(try read("From: a@example.org\r\nSubject: A long\r\n subject that\r\n\tgoes on\r\n\r\n").subject == "A long subject that goes on")
        #expect(try people("To: Sam Sample\n <sam@example.org>,\n Jordan <jordan@example.org>").map(\.name) == ["Sam Sample", "Jordan"])
    }

    /// The ones Drew tries by hand, laid out the way two different apps write them.
    @Test func theSampleEmailsAreRead() throws {
        let samples = URL(filePath: #filePath).appending(path: "../../../../../docs/samples").standardizedFileURL
        let one = try EmailHeaders.read(samples.appending(path: "email-to-one-person.eml"))
        #expect(one.subject == "Café meeting about the zoning vote" && one.date.map(Timestamp.string) == "2026-12-16T17:14:03.000Z")
        #expect(one.people.map(\.name) == ["Test Riley Chen", "Test Sam Sample"])
        let group = try EmailHeaders.read(samples.appending(path: "email-to-a-group.eml"))
        #expect(group.subject == "Notes from the tenants' meeting, and who's bringing what")
        #expect(group.people.map(\.name) == ["Diaz, Test Morgan", "Test Casey Park", "Test Renée Stone", "Test Riley Chen", nil])
        #expect(group.people.last?.address == "someone.new@example.org")
        let questions = try EmailHeaders.read(samples.appending(path: "email-with-questions.eml"))
        #expect(questions.date == nil && questions.people.map(\.fullName) == ["Test Quinn Rivera", "Sam Placeholder", "Test Casey Park"])
    }

    // MARK: Names and subjects

    @Test func namesAndSubjectsInOtherAlphabetsAreRead() throws {
        #expect(try subject("=?UTF-8?Q?Caf=C3=A9_plans=3F?=") == "Café plans?")
        #expect(try subject("=?utf-8?B?5Lya6K2w?=") == "会議")
        #expect(try subject("=?iso-8859-1?q?Jos=E9?=") == "José")
        #expect(try subject("=?UTF-8*en?Q?Hello?= there") == "Hello there")
        // The space between two encoded pieces isn't part of the text, and a letter can be split between them.
        #expect(try subject("=?UTF-8?Q?Caf=C3?=\n =?UTF-8?Q?=A9_plans?=") == "Café plans")
        #expect(try subject("José and Renée") == "José and Renée")
        // A name that was cut off in the middle of a letter still says who it is.
        #expect(try people("From: =?UTF-8?Q?Test_Ren=C3?= <renee@example.org>").first?.name == "Test Ren\u{FFFD}")
        #expect(try people("From: =?UTF-8?Q?Jos=C3=A9_Example=2C_Jr=2E?= <jose@example.org>") == [.init(name: "José Example, Jr.", address: "jose@example.org")])
        #expect(try people("From: \"=?UTF-8?B?UmVuw6ll?=\" <renee@example.org>").first?.name == "Renée")
    }

    /// Emails often say iso-8859-1 when they mean Windows-1252, which has curly quotes and dashes where the other has nothing.
    @Test func curlyQuotesInTheWrongEncodingAreKept() throws {
        #expect(try subject("=?iso-8859-1?Q?Don=92t_miss_=96_=93Rent=94?=") == "Don’t miss – “Rent”")
        #expect(try people("From: =?ISO-8859-1?Q?Riley_O=92Example?= <riley@example.org>").first?.name == "Riley O’Example")
        #expect(try subject("=?us-ascii?Q?Don=E2=80=99t?=") == "Don’t")
        #expect(try subject("=?utf8?Q?Caf=C3=A9?=") == "Café")
    }

    /// Without saying so, which older apps do.
    @Test func olderEncodingsAreRead() throws {
        var data = Data("From: a@example.org\nSubject: Jos".utf8)
        data.append(0xE9)
        data.append(Data("\n\nHi".utf8))
        #expect(try read(data).subject == "José")
    }

    @Test(arguments: ["=?UTF-8?Q?broken", "=?nonsense?Q?Hi?=", "=?UTF-8?X?Hi?=", "50% = half?", "=?UTF-8?B?%%%?="])
    func whatCantBeDecodedStaysAsItIs(text: String) throws {
        #expect(try subject(text) == text)
    }

    /// Line breaks and other invisible characters could make one name look like another.
    @Test func hiddenCharactersAreLeftOut() throws {
        #expect(try subject("=?UTF-8?Q?One=0D=0ATwo=00=E2=80=AEThree?=") == "One TwoThree")
        #expect(try people("From: =?UTF-8?Q?Jordan=0AExample?= <a@example.org>").first?.name == "Jordan Example")
    }

    // MARK: Addresses

    @Test func aNameWithACommaIsOnePerson() throws {
        #expect(try people(#"To: "Example, Jordan" <jordan@example.org>, Sam <sam@example.org>"#) == [
            .init(name: "Example, Jordan", address: "jordan@example.org"), .init(name: "Sam", address: "sam@example.org"),
        ])
        #expect(try people(#"To: "Jordan \"JJ\" Example" <jordan@example.org>"#).first?.name == #"Jordan "JJ" Example"#)
    }

    /// Some apps leave a comma in an encoded name as it is.
    @Test func anEncodedNameIsntSplitAtItsComma() throws {
        #expect(try people("To: =?utf-8?Q?Diaz,_Test_Morgan?= <morgan@example.org>, =?utf-8?Q?Board:_Sam;?= <sam@example.org>") == [
            .init(name: "Diaz, Test Morgan", address: "morgan@example.org"), .init(name: "Board: Sam;", address: "sam@example.org"),
        ])
    }

    @Test func aQuoteThatNeverClosesLosesNobody() throws {
        #expect(try people(#"To: "Test Riley <riley@example.org>, sam@example.org"#) == [
            .init(name: "Test Riley", address: "riley@example.org"), .init(name: nil, address: "sam@example.org"),
        ])
    }

    /// Otherwise the address would look right and never match.
    @Test func anAddressHasNoHiddenCharacters() throws {
        #expect(try people("To: Sam <\u{200B}sam@exam\u{200D}ple.org\u{FEFF}>").map(\.address) == ["sam@example.org"])
    }

    @Test(arguments: [
        ("Diaz, Test Morgan", "Test Morgan Diaz"), ("O’Example-Diaz, Riley", "Riley O’Example-Diaz"),
        // These aren't a last name and a first name.
        ("Riley Chen, PhD", "Riley Chen, PhD"), ("Chen, Jr.", "Chen, Jr."), ("Riley Chen", "Riley Chen"), ("Rent, Food, Jobs", "Rent, Food, Jobs"),
        ("Riley Chen, Sample Org", "Riley Chen, Sample Org"), ("Chen, Riley (Planning)", "Chen, Riley (Planning)"), ("Chen,", "Chen,"),
    ])
    func aLastNameThatsFirstIsPutLast(name: String, full: String) {
        #expect(EmailHeaders.Mailbox(name: name, address: "a@example.org").fullName == full)
    }

    @Test func withNoNameTheAddressIsTheName() {
        #expect(EmailHeaders.Mailbox(name: nil, address: "a@example.org").fullName == "a@example.org")
    }

    @Test func groupsAndRepeatsAreSortedOut() throws {
        #expect(try people("To: Board: Jordan <jordan@example.org>, sam@example.org;, casey@example.org").map(\.address)
            == ["jordan@example.org", "sam@example.org", "casey@example.org"])
        #expect(try people("To: undisclosed-recipients:;").isEmpty)
        #expect(try people("From: JORDAN@example.org\nTo: Jordan Example <jordan@example.org>\nTo: sam@example.org; b@example.org") == [
            .init(name: "Jordan Example", address: "JORDAN@example.org"), .init(name: nil, address: "sam@example.org"), .init(name: nil, address: "b@example.org"),
        ])
    }

    @Test func otherWaysOfWritingAnAddressAreRead() throws {
        #expect(try people("From: jordan@example.org (Jordan Example)") == [.init(name: "Jordan Example", address: "jordan@example.org")])
        #expect(try people("From: 'jordan@example.org' <jordan@example.org>") == [.init(name: nil, address: "jordan@example.org")])
        #expect(try people("From: <jordan@example.org>") == [.init(name: nil, address: "jordan@example.org")])
        #expect(try people("to:sam@example.org").map(\.address) == ["sam@example.org"])
        #expect(try people("From: Nobody <not an address>, , Sam <sam@example.org").map(\.address) == ["sam@example.org"])
    }

    // MARK: Dates

    @Test func aDateInAnotherTimeZoneIsRight() throws {
        #expect(try date("Wed, 16 Dec 2026 23:30:00 -0800") == "2026-12-17T07:30:00.000Z")
        #expect(try date("16 Dec 2026 23:30 +0530") == "2026-12-16T18:00:00.000Z")
        #expect(try date("Wed, 16 Dec 2026 09:14:03 GMT") == "2026-12-16T09:14:03.000Z")
        #expect(try date("Wed, 16 Dec 2026 09:14:03 PST") == "2026-12-16T17:14:03.000Z")
        #expect(try date("Wed,  6 Dec 26 09:14:03 +0000 (UTC)") == "2026-12-06T09:14:03.000Z")
    }

    @Test func aTimeZoneCanBeWrittenInOtherWays() throws {
        #expect(try date("Wed, 16 Dec 2026 09:14:03 +01:00") == "2026-12-16T08:14:03.000Z")
        #expect(try date("Wed, 16 Dec 2026 09:14:03 GMT+0100") == "2026-12-16T08:14:03.000Z")
        #expect(try date("Wed, 16 Dec 2026 09:14:03 UTC-08:00") == "2026-12-16T17:14:03.000Z")
        #expect(try date("Wed, 16 Dec 2026 09:14:03 Z") == "2026-12-16T09:14:03.000Z")
        // A guess would be wrong by hours without saying so.
        #expect(try date("Wed, 16 Dec 2026 09:14:03 JST") == nil)
    }

    @Test(arguments: ["", "yesterday", "Wed, 31 Feb 2026 09:14:03 +0000", "Wed, 16 Dec 2026", "16 Foo 2026 09:14 +0000", "16 Dec 2026 25:14 +0000"])
    func aMissingOrBadDateIsNil(text: String) throws {
        #expect(try date(text) == nil)
        #expect(try read("From: a@example.org\n\nHi").date == nil)
    }

    // MARK: Other files

    @Test(arguments: ["", "\n\nHello", "Name,Email\nJordan,jordan@example.org\n", "Dear Jordan: hello\n\nBye", "BEGIN:VCARD\nFN:Jordan\nEND:VCARD\n", "Subject: only\n\nHi"])
    func aFileThatIsntAnEmailSaysSo(text: String) {
        #expect(throws: EmailHeaders.ReadError.notAnEmail) { try read(text) }
    }

    @Test func aPictureIsntAnEmail() {
        #expect(throws: EmailHeaders.ReadError.notAnEmail) { try read(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D])) }
    }

    @Test func aFileThatIsGoneThrows() {
        #expect(throws: CocoaError.self) { try EmailHeaders.read(directory.url.appending(path: "gone.eml")) }
    }
}

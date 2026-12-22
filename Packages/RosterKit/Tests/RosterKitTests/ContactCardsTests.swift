import Foundation
import Testing
@testable import RosterKit

/// Roster's own reader for contact cards (`.vcf`). Everyone here is made up.
struct ContactCardsTests {
    private static let works = LinkLabel(typeID: BuiltInLinkType.worksAt.id, isForward: true, text: "works at")
    private static let member = LinkLabel(typeID: BuiltInLinkType.memberOf.id, isForward: true, text: "member of")

    private func cards(_ text: String, orgLabel: LinkLabel? = Self.works) throws -> ContactCards.Cards {
        try ContactCards.records(in: [Data(text.utf8)], orgLabel: orgLabel)
    }

    private func card(_ text: String, orgLabel: LinkLabel? = Self.works) throws -> ImportedRecord {
        let cards = try cards(text, orgLabel: orgLabel)
        #expect(cards.damaged == 0)
        return try #require(cards.records.first)
    }

    private func readError(_ files: [Data]) -> ContactCards.ReadError? {
        do {
            _ = try ContactCards.records(in: files, orgLabel: Self.works)
            return nil
        } catch {
            return error
        }
    }

    /// As Contacts.app writes one, in version 3.0.
    private static let fromContacts = #"""
        BEGIN:VCARD
        VERSION:3.0
        PRODID:-//Apple Inc.//macOS 27.4//EN
        N:Example;Jordan;M.;;
        FN:Jordan M. Example
        ORG:Example Tenants Union;
        TITLE:Co-chair
        item1.EMAIL;type=INTERNET:jme@example.org
        item1.X-ABLabel:_$!<Other>!$_
        item2.EMAIL;type=INTERNET;type=pref:jordan@example.org
        TEL;type=CELL;type=VOICE;type=pref:(555) 010-0101
        TEL;type=HOME;type=VOICE:555-010-0102
        item3.ADR;type=HOME;type=pref:;;12 Sample St\nApt 4;Springfield;CA;95000;USA
        item3.X-ABADR:us
        item4.ADR;type=WORK:;;1 Example Way;Springfield;CA;95001;
        item5.URL;type=pref:https://example.org/jordan
        item6.URL:https://example.org/union
        NOTE:Met at the rent meeting\, spring.\nCares about repairs.
        BDAY:1990-01-02
        NICKNAME:Jo
        PHOTO;ENCODING=b;TYPE=JPEG:/9j/4AAQSkZJRgABAQAAAQABAAD
        CATEGORIES:housing,volunteers
        END:VCARD

        """#

    // MARK: The fields

    /// The first step of the import tells Drew what comes in and that nothing else does. If this changes, so does that.
    @Test func onlyWhatTheSheetNamesComesIn() throws {
        let plain = """
            BEGIN:VCARD
            VERSION:3.0
            N:Example;Jordan;;;
            FN:Jordan Example
            ORG:Example Tenants Union
            TITLE:Co-chair
            EMAIL:jordan@example.org
            TEL:555-010-0101
            URL:https://example.org/jordan
            ADR:;;12 Sample St;Springfield;CA;95000;
            NOTE:Met in spring
            CATEGORIES:housing
            END:VCARD

            """
        let more = plain
            .replacing("ORG:Example Tenants Union", with: "ORG:Example Tenants Union;Outreach")
            .replacing("TEL:", with: "TEL;type=CELL:")
            .replacing("END:VCARD", with: """
                BDAY:1990-01-02
                ANNIVERSARY:2015-06-07
                item1.X-ABDATE:2015-06-07
                NICKNAME:Jo
                ROLE:Organizer
                GENDER:X
                X-SOCIALPROFILE;type=mastodon:https://social.example/@jordan
                IMPP;X-SERVICE-TYPE=Jabber:xmpp:jordan@chat.example
                item2.X-ABRELATEDNAMES:Sam Sample
                item2.X-ABLabel:_$!<Friend>!$_
                X-PHONETIC-FIRST-NAME:Jor-dan
                X-ANYTHING:Else
                PHOTO;ENCODING=b;TYPE=JPEG:/9j/4AAQSkZJRgABAQAAAQABAAD
                END:VCARD
                """)
        #expect(try card(more) == card(plain))
    }

    @Test func eachFieldGoesWhereTheSpecSays() throws {
        let record = try card(Self.fromContacts)
        #expect(record.kind == .person)
        #expect(record.name == "Jordan M. Example")
        #expect(record.values[.field(.sortName)] == "Example, Jordan")
        // The one marked as preferred comes first, wherever it is.
        #expect(record.values[.field(.email)] == "jordan@example.org")
        #expect(record.values[.field(.phone)] == "(555) 010-0101")
        #expect(record.values[.field(.address)] == "12 Sample St, Apt 4, Springfield, CA 95000, USA")
        #expect(record.values[.field(.website)] == "https://example.org/jordan")
        #expect(record.extraContacts == [
            .init(field: .email, value: "jme@example.org"), .init(field: .phone, value: "555-010-0102"),
            .init(field: .website, value: "https://example.org/union"), .init(field: .address, value: "1 Example Way, Springfield, CA 95001"),
        ])
        #expect(record.links == [.init(name: "Example Tenants Union", kind: .org, label: Self.works, role: "Co-chair")])
        #expect(record.tags == ["housing", "volunteers"])
        #expect(record.notes == ["Met at the rent meeting, spring.\nCares about repairs."])
        // The birthday, nickname and photo are left out.
        #expect(Set(record.values.keys) == [.field(.sortName), .field(.email), .field(.phone), .field(.address), .field(.website)])
        #expect(record.newValues.isEmpty)
    }

    @Test func aCardWithNoFullNameIsNamedFromItsParts() throws {
        let record = try card("BEGIN:VCARD\nVERSION:3.0\nN:Lee;Sam;Q.;Dr.;Jr.\nEND:VCARD\n")
        #expect(record.name == "Dr. Sam Q. Lee Jr.")
        #expect(record.values[.field(.sortName)] == "Lee, Sam")
    }

    @Test func aNameFromItsPartsHasNoGapsForTheMissingOnes() throws {
        #expect(try card("BEGIN:VCARD\nVERSION:3.0\nN:Lee;Sam;;;\nEND:VCARD\n").name == "Sam Lee")
    }

    @Test func aCardWithOnlyAnEmailIsNamedAfterIt() throws {
        #expect(try card("BEGIN:VCARD\nVERSION:3.0\nN:;;;;\nFN:\nEMAIL:sam@example.org\nEND:VCARD\n").name == "sam@example.org")
    }

    @Test func aCardWithNothingToNameItHasNoName() throws {
        let record = try card("BEGIN:VCARD\nVERSION:3.0\nTEL:555-010-0100\nEND:VCARD\n")
        #expect(record.name == "")
    }

    @Test func eachCompanyOnACardIsLinkedAndTheTitleGoesWithTheFirst() throws {
        let record = try card(
            "BEGIN:VCARD\nVERSION:3.0\nFN:Avery Sample\nORG:Sample Food Co-op;Kitchen\nORG:Example Neighbors Network\nTITLE:Cook\nEND:VCARD\n",
            orgLabel: Self.member)
        #expect(record.links == [
            .init(name: "Sample Food Co-op", kind: .org, label: Self.member, role: "Cook"),
            .init(name: "Example Neighbors Network", kind: .org, label: Self.member),
        ])
    }

    /// When Drew has hidden every way of linking a person to an org.
    @Test func withNoWayToLinkTheCompanyAndTitleGoInTheNotes() throws {
        let record = try card("BEGIN:VCARD\nVERSION:3.0\nFN:Avery Sample\nORG:Sample Food Co-op\nTITLE:Cook\nNOTE:Hi\nEND:VCARD\n", orgLabel: nil)
        #expect(record.links.isEmpty)
        #expect(record.notes == ["Hi", "Company: Sample Food Co-op\nTitle: Cook"])
    }

    @Test func googlesOwnGroupsAreNotTags() throws {
        #expect(try card("BEGIN:VCARD\nVERSION:3.0\nFN:Sam Roe\nCATEGORIES:myContacts,Starred,Tenant list\nEND:VCARD\n").tags == ["Tenant list"])
    }

    @Test func theSameEmailTwiceIsKeptOnce() throws {
        let record = try card("BEGIN:VCARD\nVERSION:3.0\nFN:Sam Roe\nEMAIL:sam@example.org\nEMAIL:SAM@example.org\nEND:VCARD\n")
        #expect(record.values[.field(.email)] == "sam@example.org")
        #expect(record.extraContacts.isEmpty)
    }

    // MARK: Companies

    @Test(arguments: [
        // Contacts.app
        "BEGIN:VCARD\nVERSION:3.0\nN:;;;;\nFN:Example Tenants Union\nORG:Example Tenants Union;\nX-ABShowAs:COMPANY\nEMAIL:info@example.org\nEND:VCARD\n",
        // Version 4.0
        "BEGIN:VCARD\nVERSION:4.0\nKIND:org\nFN:Example Tenants Union\nEMAIL:info@example.org\nEND:VCARD\n",
        // Google, and others that leave out the person's name
        "BEGIN:VCARD\nVERSION:3.0\nN:;;;;\nFN:Example Tenants Union\nORG:Example Tenants Union\nEMAIL:info@example.org\nEND:VCARD\n",
        "BEGIN:VCARD\nVERSION:3.0\nORG:Example Tenants Union\nEMAIL:info@example.org\nEND:VCARD\n",
    ])
    func aCompanysCardBecomesAnOrg(text: String) throws {
        let record = try card(text)
        #expect(record.kind == .org)
        #expect(record.name == "Example Tenants Union")
        #expect(record.links.isEmpty)
        #expect(record.values == [.field(.email): "info@example.org"])
    }

    @Test func theSameCompanyTwiceIsLinkedAndNotedOnce() throws {
        let text = "BEGIN:VCARD\nVERSION:3.0\nFN:Jordan Example\nORG:Example Tenants Union;\nORG:example tenants union\nTITLE:Co-chair\nEND:VCARD\n"
        let linked = try card(text)
        #expect(linked.links.map(\.name) == ["Example Tenants Union"])
        #expect(linked.links.map(\.role) == ["Co-chair"])
        #expect(try card(text, orgLabel: nil).notes == ["Company: Example Tenants Union\nTitle: Co-chair"])
    }

    /// Contacts can show a card as a company and still have a person's name on it.
    @Test func aCompanysCardWithAPersonOnItIsNamedAfterTheCompany() throws {
        let text = "BEGIN:VCARD\nVERSION:3.0\nN:Example;Jordan;;;\nFN:Jordan Example\nORG:Example Tenants Union;\nX-ABShowAs:COMPANY\nEND:VCARD\n"
        let record = try card(text)
        #expect(record.kind == .org)
        #expect(record.name == "Example Tenants Union")
        #expect(record.values[.field(.sortName)] == nil)
        #expect(record.notes == ["Contact: Jordan Example"])
    }

    // MARK: How cards are written

    @Test func version21WithQuotedPrintableAndCharacterSets() throws {
        let text = """
            BEGIN:VCARD\r
            VERSION:2.1\r
            N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:Sample;Ren=C3=A9e;;;\r
            FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:Ren=C3=A9e Sample\r
            NOTE;ENCODING=QUOTED-PRINTABLE:First line=0D=0ASecond line, which is long and =\r
            goes on here\r
            ORG;CHARSET=ISO-8859-1;QUOTED-PRINTABLE:Caf=E9 Sample Collective\r
            EMAIL;INTERNET;PREF:renee@example.org\r
            TEL;HOME;VOICE:555-010-0103\r
            END:VCARD\r

            """
        let record = try card(text)
        #expect(record.name == "Renée Sample")
        #expect(record.values[.field(.sortName)] == "Sample, Renée")
        #expect(record.notes == ["First line\nSecond line, which is long and goes on here"])
        #expect(record.links.map(\.name) == ["Café Sample Collective"])
        #expect(record.values[.field(.email)] == "renee@example.org")
        #expect(record.values[.field(.phone)] == "555-010-0103")
    }

    @Test func aCharacterSetOtherThanWindowsIsUsed() throws {
        // é in Mac OS Roman, which is Ž in the Windows encoding.
        #expect(try card("BEGIN:VCARD\nVERSION:2.1\nFN;CHARSET=macintosh;ENCODING=QUOTED-PRINTABLE:Jos=8E Sample\nEND:VCARD\n").name == "José Sample")
    }

    /// Cards often say ISO-8859-1 when they mean Windows-1252, which has a curly apostrophe where the other has nothing.
    @Test func aCurlyApostropheInTheWrongEncodingIsKept() throws {
        #expect(try card("BEGIN:VCARD\nVERSION:2.1\nFN;CHARSET=ISO-8859-1;ENCODING=QUOTED-PRINTABLE:Riley O=92Example\nEND:VCARD\n").name == "Riley O’Example")
    }

    @Test func whatSaysItsUTF8AndIsntKeepsItsAccents() throws {
        #expect(try card("BEGIN:VCARD\nVERSION:2.1\nFN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:Jos=E9 Sample\nEND:VCARD\n").name == "José Sample")
    }

    @Test func aQuotedTypeCanSayPreferred() throws {
        let record = try card("BEGIN:VCARD\nVERSION:4.0\nFN:Sam Roe\nEMAIL;TYPE=work:sam.work@example.org\nEMAIL;TYPE=\"home,pref\":sam@example.org\nEND:VCARD\n")
        #expect(record.values[.field(.email)] == "sam@example.org")
    }

    @Test func textInTheOlderWindowsEncodingIsRead() throws {
        var data = Data("BEGIN:VCARD\r\nVERSION:2.1\r\nFN:Jos".utf8)
        data.append(0xE9)
        data.append(contentsOf: Data(" Sample\r\nEND:VCARD\r\n".utf8))
        #expect(try ContactCards.records(in: [data], orgLabel: Self.works).records.map(\.name) == ["José Sample"])
    }

    @Test func version40WithTelAddressesAndQuotedTypes() throws {
        let text = """
            BEGIN:VCARD
            VERSION:4.0
            KIND:individual
            FN:Avery Sample
            N:Sample;Avery;;;
            EMAIL;TYPE=work:avery.work@example.org
            EMAIL;TYPE=home;PREF=1:avery@example.org
            TEL;VALUE=uri;TYPE="voice,cell":tel:+1-555-010-0104
            TEL;VALUE=uri:TEL:+1-555-010-0105;ext=12
            ORG:Sample Food Co-op
            END:VCARD

            """
        let record = try card(text)
        #expect(record.kind == .person)
        #expect(record.values[.field(.email)] == "avery@example.org")
        #expect(record.values[.field(.phone)] == "+1-555-010-0104")
        #expect(record.extraContacts == [.init(field: .email, value: "avery.work@example.org"), .init(field: .phone, value: "+1-555-010-0105 ext. 12")])
    }

    @Test func foldedLinesAreJoined() throws {
        let text = "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Sam Roe\r\nNOTE:This note is folded across\r\n  three lines in the file\\, with\r\n\t\\nan escaped break.\r\nEND:VCARD\r\n"
        #expect(try card(text).notes == ["This note is folded across three lines in the file, with\nan escaped break."])
    }

    @Test func escapedCommasSemicolonsBackslashesAndBreaks() throws {
        let text = #"""
            BEGIN:VCARD
            VERSION:3.0
            N:Roe\, Jr.;Sam;;;
            FN:Sam Roe\, Jr.
            ORG:Smith\; Jones LLP;Legal
            NOTE:a\,b\;c\\d\ne\NF C:\Users
            END:VCARD

            """#
        let record = try card(text)
        #expect(record.name == "Sam Roe, Jr.")
        #expect(record.values[.field(.sortName)] == "Roe, Jr., Sam")
        #expect(record.links.map(\.name) == ["Smith; Jones LLP"])
        #expect(record.notes == [#"a,b;c\d"# + "\ne\nF " + #"C:\Users"#])
    }

    @Test func lowercaseNamesAndOldMacLineEndingsAreRead() throws {
        let record = try card("begin:vcard\rversion:3.0\rfn:Sam Roe\remail:sam@example.org\rend:vcard\r")
        #expect(record.name == "Sam Roe")
        #expect(record.values[.field(.email)] == "sam@example.org")
    }

    /// Some apps write the lines of a note as they are, with no escapes and no folding.
    @Test func aLineThatIsNotAFieldBelongsToTheOneBefore() throws {
        let text = "BEGIN:VCARD\nVERSION:3.0\nFN:Sam Roe\nNOTE:Line one\nline two: still the note\nEMAIL:sam@example.org\nEND:VCARD\n"
        let record = try card(text)
        #expect(record.notes == ["Line one\nline two: still the note"])
        #expect(record.values[.field(.email)] == "sam@example.org")
    }

    @Test func utf16FilesAreRead() throws {
        let text = "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Renée Sample\r\nEND:VCARD\r\n"
        let little = Data([0xFF, 0xFE]) + text.data(using: .utf16LittleEndian)!
        let big = text.data(using: .utf16BigEndian)!
        #expect(try ContactCards.records(in: [little, big], orgLabel: Self.works).records.map(\.name) == ["Renée Sample", "Renée Sample"])
    }

    @Test func aMarkAtTheStartOfTheFileIsLeftOut() throws {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("BEGIN:VCARD\nVERSION:3.0\nFN:Sam Roe\nEND:VCARD\n".utf8)
        #expect(try ContactCards.records(in: [data], orgLabel: Self.works).records.map(\.name) == ["Sam Roe"])
    }

    // MARK: Damage and files that aren't cards

    @Test func aDamagedCardIsSkippedAndCountedAndTheOthersAreRead() throws {
        let text = """
            BEGIN:VCARD
            VERSION:3.0
            FN:Ann Ames
            END:VCARD
            BEGIN:VCARD
            VERSION:3.0
            FN:Broken Card
            EMAIL:broken@example.org
            BEGIN:VCARD
            VERSION:3.0
            FN:Bo Lee
            END:VCARD
            BEGIN:VCARD
            VERSION:3.0
            FN:Cut Off

            """
        let cards = try cards(text)
        #expect(cards.records.map(\.name) == ["Ann Ames", "Bo Lee"])
        #expect(cards.damaged == 2)
    }

    @Test func aPhotoOfSeveralMegabytesIsLeftOut() throws {
        // About 6 MB, folded as Contacts folds it.
        let folded = Array(repeating: String(repeating: "QUJD", count: 18), count: 83_334).joined(separator: "\r\n ")
        let text = "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Sam Roe\r\nPHOTO;ENCODING=b;TYPE=JPEG:\(folded)\r\nEMAIL:sam@example.org\r\nEND:VCARD\r\n"
        let start = ContinuousClock.now
        let record = try card(text)
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(record.name == "Sam Roe")
        #expect(record.values == [.field(.email): "sam@example.org"])
        #expect(record.notes.isEmpty)
    }

    /// In version 2.1, a photo's lines may not start with a space, and a blank line ends it.
    @Test func anOldStylePhotoIsLeftOut() throws {
        let text = "BEGIN:VCARD\r\nVERSION:2.1\r\nFN:Sam Roe\r\nPHOTO;ENCODING=BASE64;TYPE=JPEG:/9j/4AAQSkZJRgABAQ\r\nAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8U\r\nHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4z\r\n\r\nEMAIL;INTERNET:sam@example.org\r\nEND:VCARD\r\n"
        let record = try card(text)
        #expect(record.values == [.field(.email): "sam@example.org"])
        #expect(record.notes.isEmpty)
    }

    /// A photo can be megabytes, so the reader drops it as it goes instead of keeping it until the card ends.
    @Test func aPhotoIsntKeptWhileReading() {
        let bytes = Array("BEGIN:VCARD\nFN:Sam Roe\nPHOTO;ENCODING=b;TYPE=JPEG:/9j/4AAQ\n SkZJRgAB\nLOGO;VALUE=uri:https://example.org/logo.png\nEMAIL:sam@example.org\nEND:VCARD\n".utf8)
        let read = bytes.withUnsafeBufferPointer { CardReader.read($0) }
        #expect(read.cards.map { $0.map(\.name) } == [["FN", "EMAIL"]])
    }

    @Test func anEndWithNoCardMakesNothing() throws {
        let read = try cards("BEGIN:VCARD\nFN:Sam Roe\nEND:VCARD\nEND:VCARD\n")
        #expect(read.records.map(\.name) == ["Sam Roe"])
        #expect(read.damaged == 0)
    }

    /// A zip or another app's file can hold a card's text among its bytes.
    @Test func aFileWithZeroBytesIsntCards() {
        let zip = Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00, 0x0D, 0x0A]) + Data("BEGIN:VCARD\r\nFN:Sam Roe\r\nEND:VCARD\r\n".utf8) + Data([0x50, 0x4B, 0x05, 0x06, 0x00, 0x00])
        #expect(readError([zip]) == .notCards)
    }

    @Test func aFileThatIsNotCardsSaysSo() {
        #expect(readError([Data("Name,Email\nJordan Example,jordan@example.org\n".utf8)]) == .notCards)
        #expect(readError([Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D])]) == .notCards)
        // One good file doesn't make up for one that isn't cards.
        #expect(readError([Data("BEGIN:VCARD\nFN:Sam Roe\nEND:VCARD\n".utf8), Data("hello".utf8)]) == .notCards)
    }

    @Test func anEmptyFileSaysSo() {
        #expect(readError([Data()]) == .empty)
        #expect(readError([Data(" \r\n\n".utf8)]) == .empty)
    }

    @Test func moreThanFiftyThousandCardsIsTooMany() {
        let card = "BEGIN:VCARD\nFN:Sam Roe\nEND:VCARD\n"
        let half = Data(String(repeating: card, count: 25_000).utf8)
        #expect(readError([half, half]) == nil)
        #expect(readError([half, half, Data(card.utf8)]) == .tooBig)
        // Its size is all that's looked at.
        #expect(readError([Data(count: ContactCards.largestFiles + 1)]) == .tooBig)
    }

    // MARK: Importing

    @Test func theSamePersonFromASpreadsheetAndACardIsTwoRecordsUntilDrewMergesThem() throws {
        let test = try TestDatabase()
        let rows = [["Jordan Example", "jordan@example.org"]]
        let columns = ImportColumns(kind: .person, headings: ["Name", "Email"], targets: [.field(.name), .field(.email)])
        _ = try test.imports.run(test.imports.preview(columns.records(from: rows)))

        let preview = try test.imports.preview(try cards(Self.fromContacts).records)
        #expect(preview.rows.map(\.looksLike) == [.init(name: "Jordan Example", reason: .email, isInFile: false)])
        _ = try test.imports.run(preview)
        #expect(try test.strings("SELECT name FROM record WHERE kind = 'person' ORDER BY name") == ["Jordan Example", "Jordan M. Example"])
        #expect(try test.merges.duplicates(of: .person).map(\.reason) == [.email])
    }

    /// Contacts exports a company's own card along with its people's.
    @Test func aCompanysCardAndItsPeoplesCardsMakeOneOrg() throws {
        let test = try TestDatabase()
        let text = """
            BEGIN:VCARD
            VERSION:3.0
            FN:Avery Sample
            ORG:Example Tenants Union
            END:VCARD
            BEGIN:VCARD
            VERSION:3.0
            N:;;;;
            FN:Example Tenants Union
            ORG:Example Tenants Union
            X-ABShowAs:COMPANY
            EMAIL:info@example.org
            END:VCARD
            BEGIN:VCARD
            VERSION:3.0
            FN:Sam Roe
            ORG:example tenants union
            END:VCARD

            """
        _ = try test.imports.run(test.imports.preview(try cards(text).records))
        #expect(try test.strings("SELECT email FROM record WHERE kind = 'org'") == ["info@example.org"])
        #expect(try test.count("link") == 2)
    }

    /// The next line's space is a space, not the start of a folded line.
    @Test func aBrokenLineOfAnOldNoteCanGoOnWithASpace() throws {
        let card = try card("BEGIN:VCARD\r\nVERSION:2.1\r\nFN:Sam Roe\r\nNOTE;ENCODING=QUOTED-PRINTABLE:Met at the=\r\n library, then=\r\n bad news\r\nEND:VCARD\r\n")
        #expect(card.notes == ["Met at the library, then bad news"])
    }

    @Test func aCompanysContactKeepsTheirTitle() throws {
        let card = try card("BEGIN:VCARD\nVERSION:3.0\nN:Roe;Sam;;;\nFN:Example Union\nORG:Example Union\nTITLE:Organizer\nX-ABShowAs:COMPANY\nEND:VCARD")
        #expect(card.kind == .org && card.notes == ["Contact: Sam Roe\nTitle: Organizer"])
    }
}

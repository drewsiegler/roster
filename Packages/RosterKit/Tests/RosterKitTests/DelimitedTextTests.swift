import Foundation
import Testing
@testable import RosterKit

struct DelimitedTextTests {
    private func rows(_ text: String) throws(DelimitedText.ReadError) -> [[String]] { try DelimitedText.rows(in: Data(text.utf8)) }

    private func error(_ data: Data) -> DelimitedText.ReadError? {
        do { _ = try DelimitedText.rows(in: data); return nil } catch { return error }
    }

    @Test func aByteOrderMarkIsLeftOut() throws {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("Name,Email\nJo,jo@example.org".utf8)
        #expect(try DelimitedText.rows(in: data) == [["Name", "Email"], ["Jo", "jo@example.org"]])
    }

    @Test(arguments: ["\n", "\r", "\r\n"])
    func everyKindOfLineEnding(_ ending: String) throws {
        #expect(try rows("a,b\(ending)c,d\(ending)") == [["a", "b"], ["c", "d"]])
    }

    @Test func quotesKeepSeparatorsQuotesAndLineBreaks() throws {
        let text = "\"Lee, Jordan\",\"say \"\"hi\"\"\",\"line one\r\nline two\",\"one\rtwo\"\nx,y,z,w"
        #expect(try rows(text) == [["Lee, Jordan", "say \"hi\"", "line one\nline two", "one\ntwo"], ["x", "y", "z", "w"]])
    }

    @Test(arguments: [";", "\t"])
    func semicolonsAndTabs(_ separator: String) throws {
        let text = "Name\(separator)Org\nJo\(separator)Union, Local 5\n"
        #expect(try rows(text) == [["Name", "Org"], ["Jo", "Union, Local 5"]])
    }

    @Test func excelsSeparatorLine() throws {
        #expect(try rows("sep=;\nName;Org\nJo;A,B") == [["Name", "Org"], ["Jo", "A,B"]])
    }

    @Test(arguments: [String.Encoding.utf16LittleEndian, .utf16BigEndian, .utf16])
    func utf16(_ encoding: String.Encoding) throws {
        let data = try #require("Name\tCity\nJosé\tSão Paulo\n".data(using: encoding))
        #expect(try DelimitedText.rows(in: data) == [["Name", "City"], ["José", "São Paulo"]])
    }

    @Test func utf16WithoutAByteOrderMark() throws {
        let data = try #require("Name,City\nJosé,Montréal\n".data(using: .utf16LittleEndian))
        #expect(data.first == UInt8(ascii: "N"))
        #expect(try DelimitedText.rows(in: data) == [["Name", "City"], ["José", "Montréal"]])
    }

    @Test func theOlderWindowsEncoding() throws {
        // é is 0xE9, and the curly quotes are 0x93 and 0x94, which aren't UTF-8 on their own.
        var bytes: [UInt8] = Array("Name,City,Note\nJos".utf8)
        bytes += [0xE9] + Array(",Montr".utf8)
        bytes += [0xE9] + Array("al,".utf8)
        bytes += [0x93] + Array("hi".utf8) + [0x94]
        let data = Data(bytes)
        #expect(try DelimitedText.rows(in: data) == [["Name", "City", "Note"], ["José", "Montréal", "“hi”"]])
    }

    @Test func shortAndLongRowsArePadded() throws {
        #expect(try rows("a,b,c\nd\ne,f,g,h") == [["a", "b", "c", ""], ["d", "", "", ""], ["e", "f", "g", "h"]])
    }

    @Test func blankLinesAreLeftOut() throws {
        #expect(try rows("a,b\n\n,\n  \nc,d\n\n") == [["a", "b"], ["c", "d"]])
    }

    @Test func spacesAroundACellAreTrimmed() throws {
        #expect(try rows("a , b\n  \"c, d\" ,e") == [["a", "b"], ["c, d", "e"]])
    }

    @Test func aQuoteInsideAWordIsKept() throws {
        #expect(try rows("5\" tall,x\n\"a\"b,c") == [["5\" tall", "x"], ["ab", "c"]])
    }

    @Test func anEmptyFile() {
        #expect(error(Data()) == .empty)
        #expect(error(Data([0xEF, 0xBB, 0xBF])) == .empty)
        #expect(error(Data("\n\n  \n,,\n".utf8)) == .empty)
    }

    @Test func somethingThatIsntText() {
        let picture = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52])
        #expect(error(picture) == .notText)
    }

    @Test func aSpreadsheetFileThatWasntSavedAsCSV() {
        let excel = Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x06, 0x00]) + Data("[Content_Types].xml".utf8)
        let olderExcel = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0x00, 0x00])
        #expect(error(excel) == .isSpreadsheetFile)
        #expect(error(olderExcel) == .isSpreadsheetFile)
    }

    @Test func aFileOverFiftyMegabytes() {
        #expect(error(Data(repeating: UInt8(ascii: "a"), count: 50 * 1024 * 1024 + 1)) == .tooBig)
    }

    /// The headings and 50,000 rows under them, as the Import sheet counts them.
    @Test func aFileOverFiftyThousandRows() throws {
        let rows = ["Name,Email"] + Array(repeating: "a,b", count: 50_000)
        #expect(try DelimitedText.rows(in: Data(rows.joined(separator: "\n").utf8)).count == 50_001)
        #expect(error(Data((rows + ["c,d"]).joined(separator: "\n").utf8)) == .tooBig)
    }

    @Test func aQuoteThatNeverCloses() {
        #expect(error(Data("a,b\r\nc,\"d\ne,f\n".utf8)) == .unclosedQuote(line: 2))
        #expect(error(Data("\"a\nb\",c\nd,\"e".utf8)) == .unclosedQuote(line: 3))
    }

    @Test func columnsWithNothingInThemAreLeftOut() throws {
        #expect(try DelimitedText.rows(in: Data("Name,,Email,,,\nSam Roe,,sam@example.org,,,\n".utf8)) == [["Name", "Email"], ["Sam Roe", "sam@example.org"]])
        // A heading or a value is enough to keep one.
        #expect(try DelimitedText.rows(in: Data("Name,Phone,\nSam Roe,,x\n".utf8)) == [["Name", "Phone", ""], ["Sam Roe", "", "x"]])
    }

    @Test func oneBadByteLeavesTheOtherAccentsAlone() throws {
        let data = Data("Name\nJosé Núñez\nAnn".utf8) + Data([0xE9]) + Data(" Poe\nZoë Kay\n".utf8)
        for start in [Data(), Data([0xEF, 0xBB, 0xBF])] {
            #expect(try DelimitedText.rows(in: start + data) == [["Name"], ["José Núñez"], ["Ann\u{FFFD} Poe"], ["Zoë Kay"]])
        }
    }
}

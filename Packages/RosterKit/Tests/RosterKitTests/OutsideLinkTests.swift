import Foundation
import Testing
@testable import RosterKit

/// The links that open Drew's email app and Apple Maps. Each holds one address and nothing else.
struct OutsideLinkTests {
    private func email(_ address: String) -> String? { OutsideLink.email(to: address)?.absoluteString }
    private func map(_ address: String) -> String? { OutsideLink.map(of: address)?.absoluteString }

    private func components(_ link: String?) throws -> URLComponents {
        let link = try #require(link)
        return try #require(URLComponents(string: link))
    }

    @Test func theLinkHoldsOnlyTheAddress() throws {
        #expect(email("jordan@example.org") == "mailto:jordan@example.org")
        #expect(email("  Jordan.Example+rent@mail.example.org\n") == "mailto:Jordan.Example%2Brent@mail.example.org")
        #expect(map("1 Example Way") == "maps://?q=1%20Example%20Way")
        let link = try components(map("1 Example Way, Springfield"))
        #expect(link.queryItems == [URLQueryItem(name: "q", value: "1 Example Way, Springfield")] && link.fragment == nil && link.path.isEmpty)
    }

    /// Whatever is in the field, the email starts empty and goes to one person.
    @Test(arguments: [
        "a@example.org?subject=Hi", "a@example.org?bcc=b@example.org", "a@example.org&cc=b@example.org", "a@example.org,b@example.org",
        "a@example.org, b@example.org", "a@example.org;b@example.org", "a@example.org\nbcc:b@example.org", "a@example.org%0Abcc:b@example.org",
        "a@example.org#b", "a@example.org/b", "a,b@example.org", "a;b@example.org", "Jordan <a@example.org>", "\"a b\"@example.org", "a:b@example.org",
        "mailto:a@example.org", "", " ", "a", "@example.org", "a@", "a@example", "a@example..org", "a@.example.org", "a@example.org.", "555-010-0101",
    ])
    func anAddressCantAddASubjectOrAnotherPerson(text: String) {
        #expect(OutsideLink.email(to: text) == nil)
    }

    /// These are allowed before the @, so they're written in a way that can't mean anything else.
    @Test func whatIsAllowedBeforeTheAtSignStaysPartOfTheAddress() throws {
        #expect(email("a?subject=hi&b%0A@example.org") == "mailto:a%3Fsubject%3Dhi%26b%250A@example.org")
        let link = try components(email("a?b=c@example.org"))
        #expect(link.query == nil && link.path == "a?b=c@example.org")
        #expect(email("josé@exämple.org")?.removingPercentEncoding == "mailto:josé@exämple.org")
    }

    @Test func aStreetAddressIsOneSearch() throws {
        for address in ["1 Example Way #4", "Café & Bar, 2 Example St", "3 Example St?z=1&t=k", "Straße 5 + 6; Köln = 7", "50% Off St"] {
            let text = try #require(map(address)), link = try components(text)
            #expect(link.queryItems?.count == 1 && link.fragment == nil, "\(address)")
            #expect(text.dropFirst("maps://?q=".count).allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "%") })
            #expect(link.queryItems?.first?.value == address)
        }
        // Several lines are one address.
        #expect(map("1 Example Way,\r\n  Apt 2\n\nSpringfield, CA 95000 \n")?.removingPercentEncoding == "maps://?q=1 Example Way, Apt 2, Springfield, CA 95000")
    }

    @Test func aBlankAddressHasNoMap() {
        #expect(map("") == nil && map(" \n ") == nil && map(",") == nil)
    }

    /// A web address for Maps can open in a browser, which would send the address to a website.
    @Test func theMapLinkNeverOpensABrowser() throws {
        for address in ["1 Example Way", "https://example.org", "//example.org/", "maps.apple.com"] {
            #expect(OutsideLink.map(of: address)?.scheme == "maps")
        }
    }
}

/// Crockford's base32: digits and capital letters without I, L, O or U, so nothing looks like anything else.
enum CrockfordBase32 {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// The bits of `bytes`, first bit first, padded at the end with zeros to fill the last character.
    static func encode(_ bytes: some Sequence<UInt8>) -> String {
        var text = ""
        var buffer: UInt32 = 0
        var bitCount = 0
        for byte in bytes {
            buffer = (buffer << 8) | UInt32(byte)
            bitCount += 8
            while bitCount >= 5 {
                bitCount -= 5
                text.append(alphabet[Int((buffer >> bitCount) & 31)])
            }
        }
        if bitCount > 0 {
            text.append(alphabet[Int((buffer << (5 - bitCount)) & 31)])
        }
        return text
    }

    /// The bytes in `characters`, or nil if there's a character that base32 doesn't use. Leftover bits are dropped.
    static func decode(_ characters: some Sequence<Character>) -> [UInt8]? {
        var bytes: [UInt8] = []
        var buffer: UInt32 = 0
        var bitCount = 0
        for character in characters {
            guard let value = alphabet.firstIndex(of: character) else { return nil }
            buffer = (buffer << 5) | UInt32(value)
            bitCount += 5
            if bitCount >= 8 {
                bitCount -= 8
                bytes.append(UInt8((buffer >> bitCount) & 255))
            }
        }
        return bytes
    }

    /// Uppercases, drops spaces and dashes, and reads the look-alikes O, I and L as 0, 1 and 1.
    static func normalize(_ text: String) -> [Character] {
        text.uppercased().compactMap { character in
            switch character {
            case "O": "0"
            case "I", "L": "1"
            case "-", "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2014}", "\u{2212}": nil
            case _ where character.isWhitespace: nil
            default: character
            }
        }
    }
}

import Foundation

enum TextDecode {
    static func string(from data: Data, preferringGBK: Bool) -> String? {
        if preferringGBK, let gbk = decodeGBK(data) {
            return gbk
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return decodeGBK(data)
    }

    static func decodeGBK(_ data: Data) -> String? {
        let encoding = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        return String(data: data, encoding: String.Encoding(rawValue: encoding))
    }

    static func unescapeUnicode(_ raw: String) -> String {
        var result = ""
        var index = raw.startIndex
        while index < raw.endIndex {
            if raw[index] == "\\",
               raw.index(after: index) < raw.endIndex,
               raw[raw.index(after: index)] == "u" {
                let hexStart = raw.index(index, offsetBy: 2)
                if let hexEnd = raw.index(hexStart, offsetBy: 4, limitedBy: raw.endIndex),
                   let value = UInt32(raw[hexStart..<hexEnd], radix: 16),
                   let scalar = UnicodeScalar(value) {
                    result.append(Character(scalar))
                    index = hexEnd
                    continue
                }
            }
            result.append(raw[index])
            index = raw.index(after: index)
        }
        return result
    }

    static func double(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "--" else { return nil }
        return Double(trimmed)
    }

    /// Extracts a `yyyy-MM-dd` calendar day from provider timestamps such as
    /// `20261204161436`, `2026-12-04`, or `2026/12/04 16:08:16`.
    static func localDay(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8 else { return nil }
        let bytes = Array(trimmed.utf8)
        let isDigit: (UInt8) -> Bool = { $0 >= 48 && $0 <= 57 }
        if bytes.count >= 10,
           (bytes[4] == 45 || bytes[4] == 47),
           bytes[7] == bytes[4],
           [0, 1, 2, 3, 5, 6, 8, 9].allSatisfy({ isDigit(bytes[$0]) }) {
            let y = String(bytes: bytes[0..<4], encoding: .ascii)!
            let m = String(bytes: bytes[5..<7], encoding: .ascii)!
            let d = String(bytes: bytes[8..<10], encoding: .ascii)!
            guard let mi = Int(m), (1...12).contains(mi),
                  let di = Int(d), (1...31).contains(di) else { return nil }
            return "\(y)-\(m)-\(d)"
        }
        if bytes[0..<8].allSatisfy(isDigit) {
            let y = String(bytes: bytes[0..<4], encoding: .ascii)!
            let m = String(bytes: bytes[4..<6], encoding: .ascii)!
            let d = String(bytes: bytes[6..<8], encoding: .ascii)!
            guard let mi = Int(m), (1...12).contains(mi),
                  let di = Int(d), (1...31).contains(di) else { return nil }
            return "\(y)-\(m)-\(d)"
        }
        return nil
    }

    /// Parses Sina US regular-close timestamps such as `"Aug 17 04:00PM EDT"` with year `"2026"` into `"2026-08-17"`.
    static func sinaUSMarketDay(timestamp: String, year: String) -> String? {
        let trimmedYear = year.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedYear.count == 4, trimmedYear.allSatisfy(\.isNumber) else { return nil }
        let parts = timestamp.split(whereSeparator: \.isWhitespace)
        guard parts.count >= 2,
              let month = usMonthNumber[parts[0].lowercased()],
              let day = Int(parts[1]), (1...31).contains(day) else { return nil }
        return String(format: "%@-%02d-%02d", trimmedYear, month, day)
    }

    private static let usMonthNumber: [String: Int] = [
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
        "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12,
    ]
}

struct JSONDouble: Decodable {
    var value: Double

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let double = try? container.decode(Double.self) {
            value = double
        } else if let string = try? container.decode(String.self), let double = TextDecode.double(string) {
            value = double
        } else {
            throw DecodingError.typeMismatch(
                Double.self,
                .init(codingPath: decoder.codingPath, debugDescription: "Not a number")
            )
        }
    }
}

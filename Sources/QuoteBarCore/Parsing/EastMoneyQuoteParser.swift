import Foundation

public enum EastMoneyQuoteParser {
    public static func parse(_ data: Data) throws -> [Quote] {
        let decoded = try JSONDecoder().decode(EastMoneyList.self, from: data)
        return (decoded.data?.diff ?? []).compactMap(quote(from:))
    }

    static func quote(from row: EastMoneyRow) -> Quote? {
        guard let last = row.f2, let percent = row.f3, let change = row.f4, let code = row.f12, let marketNo = row.f13 else {
            return nil
        }
        guard let market = ProviderCodes.market(fromEastMoney: marketNo, code: code) else {
            return nil
        }
        var symbol = SymbolID.classify(market: market, code: code, quoteMarket: marketNo)
        if marketNo == 107 || marketNo == 106, symbol.kind == .stock, SymbolID.usETFCodes.contains(symbol.code) {
            symbol = .usETF(symbol.code)
        }
        let previousClose = row.f18.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let quoteDay = row.f124.flatMap { ts -> String? in
            guard ts.isFinite, ts > 0 else { return nil }
            return MarketSession.localDayString(for: market, at: Date(timeIntervalSince1970: ts))
        }
        return Quote(
            symbol: symbol,
            name: row.f14 ?? symbol.code,
            last: last,
            change: change,
            changePercent: percent,
            source: .eastMoney,
            previousClose: previousClose,
            quoteDay: quoteDay
        )
    }
}

struct EastMoneyList: Decodable {
    var data: EastMoneyData?
}

struct EastMoneyData: Decodable {
    var diff: [EastMoneyRow]?
}

struct EastMoneyRow: Decodable {
    var f2: Double?
    var f3: Double?
    var f4: Double?
    var f12: String?
    var f13: Int?
    var f14: String?
    var f18: Double?
    var f124: TimeInterval?

    enum CodingKeys: String, CodingKey {
        case f2, f3, f4, f12, f13, f14, f18, f124
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        f2 = try? container.decodeIfPresent(Double.self, forKey: .f2)
        f3 = try? container.decodeIfPresent(Double.self, forKey: .f3)
        f4 = try? container.decodeIfPresent(Double.self, forKey: .f4)
        f12 = try? container.decodeIfPresent(String.self, forKey: .f12)
        f13 = try? container.decodeIfPresent(Int.self, forKey: .f13)
        f14 = try? container.decodeIfPresent(String.self, forKey: .f14)
        f18 = try? container.decodeIfPresent(Double.self, forKey: .f18)
        f124 = try? container.decodeIfPresent(TimeInterval.self, forKey: .f124)
    }
}

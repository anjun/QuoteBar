import Foundation

public enum SinaQuoteParser {
    public static func parse(_ body: String, at date: Date = Date()) -> [Quote] {
        var quotes: [Quote] = []
        for match in QuotedRecordScanner.scan(body, prefix: "hq_str_") {
            let key = match.key
            let payload = match.payload
            if key.hasPrefix("int_") { continue }
            guard let quote = parseRecord(key: key, payload: payload, at: date) else { continue }
            quotes.append(quote)
        }
        return quotes
    }

    static func parseRecord(key: String, payload: String, at date: Date) -> Quote? {
        let fields = payload.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        if key.hasPrefix("sh") || key.hasPrefix("sz") {
            return parseCN(key: key, fields: fields)
        }
        if key.hasPrefix("rt_hk") {
            return parseHK(key: key, fields: fields)
        }
        if key.hasPrefix("hf_") {
            return parseHF(key: key, fields: fields)
        }
        if key.hasPrefix("nf_") {
            return parseCNFuture(key: key, fields: fields)
        }
        if key.hasPrefix("gb_") {
            return parseUS(key: key, fields: fields, at: date)
        }
        if key.hasPrefix("btc_btc") {
            return parseCrypto(key: key, fields: fields)?.quote
        }
        return nil
    }

    public static func parseCryptoQuotes(_ body: String) -> [SymbolID: Quote] {
        var bestBySymbol: [SymbolID: (quote: Quote, timestamp: String, volume: Double)] = [:]
        for match in QuotedRecordScanner.scan(body, prefix: "hq_str_") where match.key.hasPrefix("btc_btc") {
            let fields = match.payload.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard let parsed = parseCrypto(key: match.key, fields: fields) else { continue }
            if let existing = bestBySymbol[parsed.quote.symbol] {
                if parsed.timestamp > existing.timestamp
                    || (parsed.timestamp == existing.timestamp && parsed.volume > existing.volume) {
                    bestBySymbol[parsed.quote.symbol] = parsed
                }
            } else {
                bestBySymbol[parsed.quote.symbol] = parsed
            }
        }
        return bestBySymbol.mapValues(\.quote)
    }

    static func parseCrypto(key: String, fields: [String]) -> (quote: Quote, timestamp: String, volume: Double)? {
        guard fields.count >= 12,
              let code = ProviderCodes.cryptoCode(fromSinaCryptoKey: key) else { return nil }
        let rawName = fields[9].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawName.contains("暗盘") else { return nil }
        let volume = TextDecode.double(fields[10]) ?? 0
        // Reject Sina equity dark-pool feeds that intermittently flap to "<TICKER>USDT" with zero volume.
        if rawName.uppercased() == "\(code)USDT", volume <= 0 {
            return nil
        }
        guard let previous = TextDecode.double(fields[3]), previous.isFinite, previous > 0,
              let last = TextDecode.double(fields[8]), last.isFinite, last > 0,
              (last / previous * 100).isFinite else { return nil }
        let change = last - previous
        let changePercent = change / previous * 100
        let symbol = SymbolID.crypto(code)
        let displayName = CryptoCatalog.name(for: code) ?? (rawName.isEmpty ? code : rawName)
        let timestamp = "\(fields[11]) \(fields[0])"
        let quote = Quote(
            symbol: symbol,
            name: displayName,
            last: last,
            change: change,
            changePercent: changePercent,
            source: .sina
        )
        return (quote, timestamp, volume.isFinite ? volume : 0)
    }

    public static func parseCryptoSearch(_ body: String, matchingTicker ticker: String) -> SearchHit? {
        guard let start = body.firstIndex(of: "\""), let end = body.lastIndex(of: "\""), start < end else { return nil }
        let payload = TextDecode.unescapeUnicode(String(body[body.index(after: start)..<end]))
        let normalizedTicker = CryptoCatalog.normalizeTicker(ticker) ?? ticker.uppercased()
        let allowedCodes = Set([
            "btc\(normalizedTicker.lowercased())usdt",
            "btc\(normalizedTicker.lowercased())usd",
        ])
        for record in payload.split(separator: ";") {
            let fields = record.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count > 12,
                  fields[1] == "71",
                  fields[12] == "1",
                  allowedCodes.contains(fields[3].lowercased()) else { continue }
            let rawName = fields[4].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawName.contains("暗盘") else { continue }
            let name = CryptoCatalog.name(for: normalizedTicker)
                ?? (rawName.isEmpty ? normalizedTicker : rawName)
            return SearchHit(symbol: .crypto(normalizedTicker), name: name)
        }
        return nil
    }

    static func parseCN(key: String, fields: [String]) -> Quote? {
        guard fields.count > 3,
              let prev = TextDecode.double(fields[2]),
              let last = TextDecode.double(fields[3]) else { return nil }
        let market: SymbolID.Market = key.hasPrefix("sz") ? .sz : .sh
        let code = String(key.dropFirst(2))
        let change = last - prev
        let percent = prev == 0 ? 0 : change / prev * 100
        let previousClose = (prev.isFinite && prev > 0) ? prev : nil
        let quoteDay = fields.count > 30 ? TextDecode.localDay(fields[30]) : nil
        return Quote(
            symbol: SymbolID.classify(market: market, code: code),
            name: fields[0],
            last: last,
            change: change,
            changePercent: percent,
            source: .sina,
            previousClose: previousClose,
            quoteDay: quoteDay
        )
    }

    static func parseHK(key: String, fields: [String]) -> Quote? {
        guard fields.count > 8,
              let last = TextDecode.double(fields[6]),
              let change = TextDecode.double(fields[7]),
              let percent = TextDecode.double(fields[8]) else { return nil }
        let code = String(key.dropFirst("rt_hk".count))
        let previousClose = TextDecode.double(fields[3]).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let quoteDay = fields.count > 17 ? TextDecode.localDay(fields[17]) : nil
        return Quote(
            symbol: SymbolID.classify(market: .hk, code: code),
            name: fields.count > 1 ? fields[1] : code,
            last: last,
            change: change,
            changePercent: percent,
            source: .sina,
            previousClose: previousClose,
            quoteDay: quoteDay
        )
    }

    static func parseUS(key: String, fields: [String], at date: Date) -> Quote? {
        guard fields.count > 4,
              let last = TextDecode.double(fields[1]),
              let percent = TextDecode.double(fields[2]),
              let change = TextDecode.double(fields[4]) else { return nil }
        let symbol = usSymbol(fromSinaKey: key)
        let previousClose = fields.count > 26
            ? TextDecode.double(fields[26]).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            : nil
        let quoteDay = fields.count > 29
            ? TextDecode.sinaUSMarketDay(timestamp: fields[25], year: fields[29])
            : nil
        let phase = MarketSession.phase(.us, at: date)
        if (phase == .preMarket || phase == .afterHours),
           fields.count > 24,
           let extLast = TextDecode.double(fields[21]), extLast > 0,
           let extPercent = TextDecode.double(fields[22]),
           let extChange = TextDecode.double(fields[23]),
           !fields[24].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Quote(
                symbol: symbol,
                name: fields[0],
                last: extLast,
                change: extChange,
                changePercent: extPercent,
                source: .sina,
                previousClose: previousClose,
                quoteDay: quoteDay
            )
        }
        return Quote(
            symbol: symbol,
            name: fields[0],
            last: last,
            change: change,
            changePercent: percent,
            source: .sina,
            previousClose: previousClose,
            quoteDay: quoteDay
        )
    }

    static func parseHF(key: String, fields: [String]) -> Quote? {
        guard fields.count > 7,
              let last = TextDecode.double(fields[0]),
              let prev = TextDecode.double(fields[7]), prev != 0 else { return nil }
        let code = String(key.dropFirst(3)).uppercased()
        let symbol: SymbolID
        switch code {
        case "ES": symbol = .usIndex("SPX")
        case "YM": symbol = .usIndex("DJI")
        case "NQ": symbol = .usIndex("NDX")
        default:
            guard let mapped = ProviderCodes.symbol(fromSinaHF: code) else { return nil }
            symbol = mapped
        }
        let change = last - prev
        return Quote(
            symbol: symbol,
            name: fields.count > 13 ? fields[13] : symbol.code,
            last: last,
            change: change,
            changePercent: change / prev * 100,
            source: .sina
        )
    }

    static func parseCNFuture(key: String, fields: [String]) -> Quote? {
        let raw = String(key.dropFirst(3))
        let last: Double
        let prev: Double
        let name: String
        if TextDecode.double(fields[0]) != nil {
            guard fields.count > 14,
                  let parsedLast = TextDecode.double(fields[3]),
                  let parsedPrev = TextDecode.double(fields[14]), parsedPrev != 0 else { return nil }
            last = parsedLast
            prev = parsedPrev
            name = fields.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? fields.last!
                : raw
        } else {
            guard fields.count > 10,
                  let parsedLast = TextDecode.double(fields[8]),
                  let parsedPrev = TextDecode.double(fields[10]), parsedPrev != 0 else { return nil }
            last = parsedLast
            prev = parsedPrev
            name = fields[0]
        }
        let change = last - prev
        return Quote(
            symbol: ProviderCodes.symbol(fromSinaNF: raw),
            name: name,
            last: last,
            change: change,
            changePercent: change / prev * 100,
            source: .sina
        )
    }

    static func usSymbol(fromSinaKey key: String) -> SymbolID {
        let code = String(key.dropFirst(3))
        switch code.lowercased() {
        case "qmi", "qiv": return .usIndex("NDX")
        default: return SymbolID.classify(market: .us, code: code)
        }
    }
}

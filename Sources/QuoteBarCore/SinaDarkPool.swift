import Foundation

public struct DarkPoolRelativeChange: Equatable, Sendable {
    public var previousCloseLocal: Double
    public var localCurrency: String
    public var previousCloseUSD: Double
    public var changeUSD: Double
    public var changePercent: Double
    public var fxRate: Double
    public var referenceSymbol: SymbolID?

    public init(
        previousCloseLocal: Double,
        localCurrency: String,
        previousCloseUSD: Double,
        changeUSD: Double,
        changePercent: Double,
        fxRate: Double,
        referenceSymbol: SymbolID? = nil
    ) {
        self.previousCloseLocal = previousCloseLocal
        self.localCurrency = localCurrency
        self.previousCloseUSD = previousCloseUSD
        self.changeUSD = changeUSD
        self.changePercent = changePercent
        self.fxRate = fxRate
        self.referenceSymbol = referenceSymbol
    }

    public var inlinePrefix: String {
        referenceSymbol?.market == .hk ? "较港股" : "较收盘"
    }

    public var summary: String {
        let pct = Self.formatPercent(changePercent)
        let usd = Self.formatSignedUSD(changeUSD)
        let closeUSD = Self.formatPrice(previousCloseUSD)
        if localCurrency == "USD" {
            return "较上个交易日收盘 \(pct)（\(usd)；收盘价 $\(closeUSD)）"
        }
        let local = Self.formatPrice(previousCloseLocal)
        let fx = String(format: "%.4f", fxRate)
        if let ref = referenceSymbol, ref.market == .hk {
            return "暗盘锚定港股 \(ref.code)，较港股上个交易日收盘 \(pct)（\(usd)；收盘价 \(local) \(localCurrency) ≈ $\(closeUSD)，汇率 \(fx)）"
        }
        return "较上个交易日收盘 \(pct)（\(usd)；收盘价 \(local) \(localCurrency) ≈ $\(closeUSD)，汇率 \(fx)）"
    }

    private static func formatPrice(_ value: Double) -> String {
        let magnitude = abs(value)
        if magnitude == 0 { return "0.00" }
        if magnitude >= 1000 { return String(format: "%.2f", value) }
        if magnitude < 0.01 { return String(format: "%.6f", value) }
        if magnitude < 10 { return String(format: "%.3f", value) }
        return String(format: "%.2f", value)
    }

    private static func formatSignedUSD(_ value: Double) -> String {
        let normalized = abs(value) < 1e-9 ? 0 : value
        if normalized > 0 { return "+$" + formatPrice(normalized) }
        if normalized < 0 { return "-$" + formatPrice(abs(normalized)) }
        return "$" + formatPrice(0)
    }

    private static func formatPercent(_ value: Double) -> String {
        let normalized = abs(value) < 0.005 ? 0 : value
        let prefix = normalized > 0 ? "+" : ""
        return prefix + String(format: "%.2f%%", normalized)
    }
}

public struct DarkPoolInfo: Equatable, Sendable {
    public var code: String
    public var name: String
    public var volume: Double
    public var quotedAt: Date
    public var currency: String
    public var provider: String
    public var isUTC0Baseline: Bool
    public var relativeToPreviousClose: DarkPoolRelativeChange?

    public init(
        code: String,
        name: String,
        volume: Double,
        quotedAt: Date,
        currency: String,
        provider: String,
        isUTC0Baseline: Bool = false,
        relativeToPreviousClose: DarkPoolRelativeChange? = nil
    ) {
        self.code = code
        self.name = name
        self.volume = volume
        self.quotedAt = quotedAt
        self.currency = currency
        self.provider = provider
        self.isUTC0Baseline = isUTC0Baseline
        self.relativeToPreviousClose = relativeToPreviousClose
    }

    var isUSDTFeed: Bool {
        SinaDarkPool.isUSDTFeed(code: code, provider: provider)
    }

    public var detail: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "MM-dd HH:mm:ss"
        let origin = provider.isEmpty ? "新浪财经" : provider
        let volumeText = volume > 0 ? "；成交量 \(Self.formatVolume(volume))" : ""
        let unit = currency.isEmpty ? "" : "；计价币种 \(currency)"
        let basis = isUTC0Baseline ? "涨跌按 UTC+0 自然日（北京时间 08:00）计算" : "涨跌按暗盘自身基准计算"
        var lines = [
            "\(name)（\(code)）",
            "\(origin)\(volumeText)\(unit)",
            "报价时间 \(formatter.string(from: quotedAt))（北京时间）",
            basis,
        ]
        if let relativeToPreviousClose {
            lines.append(relativeToPreviousClose.summary)
        }
        return lines.joined(separator: "\n")
    }

    private static func formatVolume(_ value: Double) -> String {
        if value.rounded() == value {
            return String(format: "%.0f", value)
        }
        return String(format: "%.2f", value)
    }
}

struct SinaDarkPoolCandidate: Equatable, Sendable {
    var code: String
    var name: String
}

struct SinaDarkPoolLookup: Equatable, Sendable {
    var candidates: [SinaDarkPoolCandidate]
    var hkCounterpart: SymbolID?
}

struct SinaFXRates: Equatable, Sendable {
    var usdcnh: Double?
    var usdhkd: Double?

    mutating func merge(_ other: SinaFXRates) {
        if let usdcnh = other.usdcnh { self.usdcnh = usdcnh }
        if let usdhkd = other.usdhkd { self.usdhkd = usdhkd }
    }
}

struct SinaDarkPoolSnapshot: Sendable {
    var info: DarkPoolInfo
    var last: Double
    var previous: Double
    var source: QuoteSource = .sina

    func overlay(_ quote: Quote) -> Quote {
        Quote(symbol: quote.symbol, name: quote.name, last: last,
              change: last - previous, changePercent: (last / previous - 1) * 100,
              source: source, darkPool: info,
              previousClose: quote.previousClose, quoteDay: quote.quoteDay)
    }
}

enum SinaDarkPool {
    // Prefer a regular close to a dark-pool price that has stopped updating.
    static let maximumAge: TimeInterval = 15 * 60

    static func eligible(_ symbol: SymbolID, at date: Date) -> Bool {
        symbol.kind == .stock && [.sh, .sz, .hk, .us].contains(symbol.market)
            && MarketSession.phase(symbol.market, at: date) == .closed
    }

    private static func normalizeCompanyName(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "－", with: "-")
            .replacingOccurrences(of: "Ｗ", with: "W")
            .replacingOccurrences(of: "Ｓ", with: "S")
            .uppercased()
        for suffix in ["-SW", "-W", "-B"] where text.hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    static func candidates(_ body: String, matching quote: Quote) -> [SinaDarkPoolCandidate] {
        guard let start = body.firstIndex(of: "\""), let end = body.lastIndex(of: "\""), start < end else { return [] }
        let payload = TextDecode.unescapeUnicode(String(body[body.index(after: start)..<end]))
        var seen = Set<String>()
        return payload.split(separator: ";").compactMap { record in
            let fields = record.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            let category = fields.count > 12 ? fields[12] : nil
            guard fields.count > 4, fields[1] == "71", fields[3].hasPrefix("btc"),
                  fields[3].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }),
                  matches(name: fields[4], code: "btc_" + fields[3], quote: quote, category: category),
                  seen.insert(fields[3]).inserted else { return nil }
            return SinaDarkPoolCandidate(code: "btc_" + fields[3], name: fields[4])
        }
    }

    /// Finds the HKD H-share counterpart for an A-share stock from a combined Sina `type=71,31` suggest response.
    /// Offshore dark-pool perpetuals for A+H dual-listed stocks (e.g. 中际旭创, 兆易创新) anchor to the H-share price.
    static func hkCounterpart(_ body: String, matching quote: Quote) -> SymbolID? {
        guard quote.symbol.kind == .stock,
              quote.symbol.market == .sh || quote.symbol.market == .sz,
              let start = body.firstIndex(of: "\""), let end = body.lastIndex(of: "\""), start < end else {
            return nil
        }
        let cleanQuoteName = normalizeCompanyName(quote.name)
        guard !cleanQuoteName.isEmpty else { return nil }
        let payload = TextDecode.unescapeUnicode(String(body[body.index(after: start)..<end]))
        var exactMatch: SymbolID?
        var sharesSuffixMatch: SymbolID?
        for record in payload.split(separator: ";") {
            let fields = record.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count > 4, fields[1] == "31" else { continue }
            let code = fields[2].trimmingCharacters(in: .whitespacesAndNewlines)
            // Keep main HKD 5-digit stock codes; exclude RMB dual-counter (8xxxx) tickers.
            guard code.count == 5, code.allSatisfy(\.isNumber), !code.hasPrefix("8") else { continue }
            let rawName = fields[4].trimmingCharacters(in: .whitespacesAndNewlines)
            let upperRaw = rawName.replacingOccurrences(of: "－", with: "-").uppercased()
            guard !upperRaw.hasSuffix("-R") else { continue }
            let hkName = normalizeCompanyName(rawName)
            guard !hkName.isEmpty else { continue }
            let symbol = SymbolID.classify(market: .hk, code: code)
            guard symbol.kind == .stock else { continue }
            if hkName == cleanQuoteName {
                exactMatch = exactMatch ?? symbol
            } else if hkName == cleanQuoteName + "股份" {
                sharesSuffixMatch = sharesSuffixMatch ?? symbol
            }
        }
        return exactMatch ?? sharesSuffixMatch
    }

    static func matches(name: String, code: String = "", quote: Quote, category: String? = nil, last: Double? = nil) -> Bool {
        let name = name.replacingOccurrences(of: "（", with: "(").replacingOccurrences(of: "）", with: ")")
        let normal = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
        // Sina intermittently reports US *usdt dark pools as "<TICKER>USDT" instead of "<中文>（暗盘）".
        if quote.symbol.market == .us,
           code.uppercased() == "BTC_BTC" + quote.symbol.code.uppercased() + "USDT",
           normal(name) == quote.symbol.code.uppercased() + "USDT" {
            if let category, category != "5" { return false }
            if let last {
                guard quote.last > 0, last >= quote.last * 0.5, last <= quote.last * 2.0 else { return false }
            }
            return category == "5" || last != nil
        }
        guard name.contains("暗盘"), !name.lowercased().contains("ipo") else { return false }
        // Compare whole names, never substrings (e.g. 苹果 must not match 苹果杠杆ETF).
        let parts = name.replacingOccurrences(of: "暗盘", with: "")
            .split(whereSeparator: { $0 == "(" || $0 == ")" }).map { normal(String($0)) }
        let cleanQuoteName = normalizeCompanyName(quote.name)
        if parts.contains(normal(quote.name)) || (!cleanQuoteName.isEmpty && parts.contains(cleanQuoteName)) {
            return true
        }
        // US wrappers use suffixes such as NVDAx, NVDAB, NVDAon, NVDAc.
        guard quote.symbol.market == .us, let ticker = parts.first else { return false }
        let suffixes = ["", "X", "B", "ON", "C", "USDT"]
        return suffixes.contains { ticker == quote.symbol.code + $0 }
            || suffixes.contains { code.uppercased() == "BTC_BTC" + quote.symbol.code + $0 }
    }

    static func isUSDTFeed(code: String, provider: String) -> Bool {
        code.lowercased().hasSuffix("usdt") && !provider.localizedCaseInsensitiveContains("DEX")
    }

    static func isUSUsdtTickerName(code: String, name: String, provider: String) -> Bool {
        guard isUSDTFeed(code: code, provider: provider),
              provider.isEmpty,
              code.lowercased().hasPrefix("btc_btc") else { return false }
        let suffix = String(code.dropFirst("btc_btc".count)).uppercased()
        let normalName = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return !suffix.isEmpty && normalName == suffix
    }

    static func usdtProbeCode(for symbol: SymbolID) -> String? {
        guard symbol.market == .us,
              !symbol.code.isEmpty,
              symbol.code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return "btc_btc" + symbol.code.lowercased() + "usdt"
    }

    static func utcDayStart(for date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.startOfDay(for: date)
    }

    static func parseFXRates(_ body: String) -> SinaFXRates {
        var rates = SinaFXRates()
        for record in QuotedRecordScanner.scan(body, prefix: "hq_str_") where record.key == "fx_susdcnh" || record.key == "fx_susdhkd" {
            let f = record.payload.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            let rate = (f.count > 8 ? TextDecode.double(f[8]) : nil)
                ?? (f.count > 1 ? TextDecode.double(f[1]) : nil)
            guard let rate, rate.isFinite, rate > 0 else { continue }
            if record.key == "fx_susdcnh" { rates.usdcnh = rate }
            if record.key == "fx_susdhkd" { rates.usdhkd = rate }
        }
        return rates
    }

    static func localCurrency(for market: SymbolID.Market) -> String? {
        switch market {
        case .sh, .sz: return "CNY"
        case .hk: return "HKD"
        case .us: return "USD"
        default: return nil
        }
    }

    static func fxRate(for market: SymbolID.Market, fx: SinaFXRates) -> Double? {
        switch market {
        case .sh, .sz: return fx.usdcnh
        case .hk: return fx.usdhkd
        case .us: return 1.0
        default: return nil
        }
    }

    /// Resolves the most recent completed trading day's local-currency close price.
    /// On weekday mornings before market open (09:30 for CN/HK), once a provider rolls
    /// its quote date to today, `previousClose` holds the previous trading day's close
    /// even if `last` has reset or matched.
    static func previousTradingDayClose(for quote: Quote, at date: Date) -> Double? {
        let market = quote.symbol.market
        guard [.sh, .sz, .hk, .us].contains(market) else { return nil }
        let validLast = (quote.last.isFinite && quote.last > 0) ? quote.last : nil
        let validPrev = quote.previousClose.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if MarketSession.isWeekdayPreOpen(market, at: date),
           let quoteDay = quote.quoteDay,
           quoteDay == MarketSession.localDayString(for: market, at: date) {
            return validPrev ?? validLast
        }
        return validLast ?? validPrev
    }

    static func relativeToPreviousClose(
        darkLastUSD: Double,
        for quote: Quote,
        referenceQuote: Quote? = nil,
        fx: SinaFXRates,
        at date: Date
    ) -> DarkPoolRelativeChange? {
        let anchor = referenceQuote ?? quote
        let market = anchor.symbol.market
        guard quote.symbol.kind == .stock,
              anchor.symbol.kind == .stock,
              MarketSession.isPreOpenOrAfterClose(market, at: date),
              darkLastUSD.isFinite, darkLastUSD > 0,
              let localCurrency = localCurrency(for: market),
              let localPerUSD = fxRate(for: market, fx: fx), localPerUSD.isFinite, localPerUSD > 0,
              let previousCloseLocal = previousTradingDayClose(for: anchor, at: date) else {
            return nil
        }
        let previousCloseUSD = previousCloseLocal / localPerUSD
        guard previousCloseUSD.isFinite, previousCloseUSD > 0 else { return nil }
        let changeUSD = darkLastUSD - previousCloseUSD
        let changePercent = (darkLastUSD / previousCloseUSD - 1) * 100
        guard changeUSD.isFinite, changePercent.isFinite else { return nil }
        let refSymbol: SymbolID? = anchor.symbol == quote.symbol ? nil : anchor.symbol
        return DarkPoolRelativeChange(
            previousCloseLocal: previousCloseLocal,
            localCurrency: localCurrency,
            previousCloseUSD: previousCloseUSD,
            changeUSD: changeUSD,
            changePercent: changePercent,
            fxRate: localPerUSD,
            referenceSymbol: refSymbol
        )
    }

    /// Ensures Sina fallback snapshots are expressed in USD; rejects non-US quotes whose local-currency inflation cannot be unwound.
    static func normalizeToUSD(
        _ snapshot: SinaDarkPoolSnapshot,
        for quote: Quote,
        referenceQuote: Quote? = nil,
        fx: SinaFXRates,
        at date: Date = Date()
    ) -> (snapshot: SinaDarkPoolSnapshot, divisor: Double)? {
        let anchor = referenceQuote ?? quote
        if anchor.symbol.market == .us || snapshot.info.provider.localizedCaseInsensitiveContains("DEX") {
            var copy = snapshot
            copy.info.currency = "USD"
            return (copy, 1.0)
        }
        let referenceLocal = previousTradingDayClose(for: anchor, at: date)
            ?? (anchor.last > 0 && anchor.last.isFinite ? anchor.last : nil)
        guard let referenceLocal, referenceLocal > 0, referenceLocal.isFinite else { return nil }
        let regularRate: Double?
        switch anchor.symbol.market {
        case .sh, .sz: regularRate = fx.usdcnh
        case .hk: regularRate = fx.usdhkd
        default: regularRate = 1.0
        }
        guard let localPerUSD = regularRate, localPerUSD > 0 else { return nil }
        let regularUSD = referenceLocal / localPerUSD
        guard regularUSD > 0, regularUSD.isFinite else { return nil }

        let candidates = [1.0, fx.usdcnh, fx.usdhkd].compactMap { $0 }.filter { $0 > 0 && $0.isFinite }
        var bestDivisor: Double?
        var bestDistance = Double.infinity
        for divisor in candidates {
            let usdCandidate = snapshot.last / divisor
            let ratio = usdCandidate / regularUSD
            guard ratio >= 0.4, ratio <= 2.5 else { continue }
            let distance = abs(log(ratio))
            if distance < bestDistance {
                bestDistance = distance
                bestDivisor = divisor
            }
        }
        guard let divisor = bestDivisor else { return nil }
        var normalized = snapshot
        normalized.last /= divisor
        normalized.previous /= divisor
        normalized.info.currency = "USD"
        return (normalized, divisor)
    }

    static func parse(_ body: String) -> [String: SinaDarkPoolSnapshot] {
        let formatter = shanghaiDateFormatter()
        var result: [String: SinaDarkPoolSnapshot] = [:]
        for record in QuotedRecordScanner.scan(body, prefix: "hq_str_") where record.key.hasPrefix("btc_btc") {
            let f = record.payload.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            let provider = f.count > 15 ? f[15] : ""
            guard f.count >= 12,
                  (f[9].contains("暗盘") && !f[9].lowercased().contains("ipo"))
                    || isUSUsdtTickerName(code: record.key, name: f[9], provider: provider),
                  let rawPrevious = TextDecode.double(f[3]), rawPrevious.isFinite, rawPrevious > 0,
                  let last = TextDecode.double(f[8]), last.isFinite, last > 0,
                  let volume = TextDecode.double(f[10]), volume.isFinite, volume >= 0,
                  let date = formatter.date(from: f[11] + " " + f[0]) else { continue }
            let isUTC0 = isUSDTFeed(code: record.key, provider: provider)
            // For *usdt feeds, Sina's f[3] comes from its daily kline (which can use a stale FX rate for
            // CNY/HKD-inflated dark pools), while f[5] is the live-FX UTC+0 open in the same unit as f[8].
            let utc0Open = TextDecode.double(f[5]).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            let previous = (isUTC0 ? utc0Open : nil) ?? rawPrevious
            guard (last / previous * 100).isFinite else { continue }
            let info = DarkPoolInfo(code: record.key, name: f[9], volume: volume, quotedAt: date,
                                    currency: f.count > 14 ? f[14] : "", provider: provider,
                                    isUTC0Baseline: isUTC0)
            result[record.key] = SinaDarkPoolSnapshot(info: info, last: last, previous: previous)
        }
        return result
    }

    static func best(_ snapshots: [SinaDarkPoolSnapshot], at date: Date) -> SinaDarkPoolSnapshot? {
        snapshots.filter {
            let age = date.timeIntervalSince($0.info.quotedAt)
            return age >= -60 && age <= maximumAge
        }.sorted {
            // Sina's *usdt dark-pool feeds update live and use UTC+0 (08:00 CST) natively,
            // while reporting volume == 0 in hq.sinajs.cn; prefer them over slower OKX DEX wrappers.
            if $0.info.isUSDTFeed != $1.info.isUSDTFeed { return $0.info.isUSDTFeed }
            if $0.info.volume != $1.info.volume { return $0.info.volume > $1.info.volume }
            return $0.info.code < $1.info.code
        }.first
    }

    private struct KlineResponse: Decodable {
        struct Result: Decodable {
            var data: [Bar]?
        }
        struct Bar: Decodable {
            var d: String
            var c: String
        }
        var result: Result?
    }

    static func parseUTC0Baseline(_ data: Data, at date: Date) -> (price: Double, exact: Bool)? {
        guard let decoded = try? JSONDecoder().decode(KlineResponse.self, from: data),
              let bars = decoded.result?.data, !bars.isEmpty else { return nil }
        let formatter = shanghaiDateFormatter()
        let boundary = utcDayStart(for: date)
        let oldestAllowed = boundary.addingTimeInterval(-72 * 3600)
        var bestBar: (date: Date, close: Double)?
        for bar in bars {
            guard let barDate = formatter.date(from: bar.d),
                  barDate <= boundary, barDate >= oldestAllowed,
                  let close = TextDecode.double(bar.c), close.isFinite, close > 0 else { continue }
            if bestBar == nil || barDate > bestBar!.date {
                bestBar = (barDate, close)
            }
        }
        guard let matched = bestBar else { return nil }
        return (matched.close, matched.date == boundary)
    }

    private static func shanghaiDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.isLenient = false
        return formatter
    }
}

actor SinaDarkPoolCache {
    struct Entry: Sendable {
        var lookup: SinaDarkPoolLookup
        var expiresAt: Date
    }
    struct BaselineEntry: Sendable {
        var price: Double?
        var expiresAt: Date
    }
    private var entries: [String: Entry] = [:]
    private var baselines: [String: BaselineEntry] = [:]

    func get(_ key: String, at date: Date) -> SinaDarkPoolLookup? {
        guard let entry = entries[key], date < entry.expiresAt else { return nil }
        return entry.lookup
    }

    func set(_ lookup: SinaDarkPoolLookup, key: String, at date: Date, failed: Bool = false) {
        if entries.count > 500 { entries = entries.filter { $0.value.expiresAt > date } }
        let lifetime: TimeInterval = failed ? 60 : (lookup.candidates.isEmpty ? 3600 : 21600)
        entries[key] = Entry(lookup: lookup, expiresAt: date.addingTimeInterval(lifetime))
    }

    func baseline(for key: String, at date: Date) -> BaselineEntry? {
        guard let entry = baselines[key], date < entry.expiresAt else { return nil }
        return entry
    }

    func setBaseline(_ price: Double?, key: String, expiresAt: Date, at date: Date) {
        if baselines.count > 500 { baselines = baselines.filter { $0.value.expiresAt > date } }
        baselines[key] = BaselineEntry(price: price, expiresAt: expiresAt)
    }
}

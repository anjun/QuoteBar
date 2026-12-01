import Foundation

public struct DarkPoolInfo: Equatable, Sendable {
    public var code: String
    public var name: String
    public var volume: Double
    public var quotedAt: Date
    public var currency: String
    public var provider: String
    public var isUTC0Baseline: Bool

    public init(code: String, name: String, volume: Double, quotedAt: Date,
                currency: String, provider: String, isUTC0Baseline: Bool = false) {
        self.code = code
        self.name = name
        self.volume = volume
        self.quotedAt = quotedAt
        self.currency = currency
        self.provider = provider
        self.isUTC0Baseline = isUTC0Baseline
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
        return "\(name)（\(code)）\n\(origin)\(volumeText)\(unit)\n报价时间 \(formatter.string(from: quotedAt))（北京时间）\n\(basis)"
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

struct SinaFXRates: Equatable, Sendable {
    var usdcnh: Double?
    var usdhkd: Double?
}

struct SinaDarkPoolSnapshot: Sendable {
    var info: DarkPoolInfo
    var last: Double
    var previous: Double
    var source: QuoteSource = .sina

    func overlay(_ quote: Quote) -> Quote {
        Quote(symbol: quote.symbol, name: quote.name, last: last,
              change: last - previous, changePercent: (last / previous - 1) * 100,
              source: source, darkPool: info)
    }
}

enum SinaDarkPool {
    // Prefer a regular close to a dark-pool price that has stopped updating.
    static let maximumAge: TimeInterval = 15 * 60

    private static let usOKXSlugAliases: [String: String] = [
        "ANT": "ANTHROPIC",
        "BRK": "BRKB",
    ]

    // Verified 1:1 ordinary-share OKX equity swaps (excludes multi-share ADRs such as BABA/JD/BIDU/LI).
    private static let nonUSOKXSwapsBySymbol: [SymbolID: String] = [
        .szStock("300308"): "ZHONGJI",
        .hkStock("03308"): "ZHONGJI",
        .shStock("688825"): "CXMT",
        .shStock("603986"): "GIGADEV",
        .hkStock("03986"): "GIGADEV",
        .hkStock("02513"): "ZHIPU",
        .hkStock("00100"): "MINIMAX",
        .hkStock("00700"): "TENCENT",
        .hkStock("01810"): "XIAOMI",
        .hkStock("03690"): "MEITUAN",
        .hkStock("01024"): "KUAISHOU",
        .hkStock("09992"): "POPMART",
        .hkStock("02269"): "WUXIBIO",
    ]

    private static let nonUSOKXSwapsByName: [String: String] = [
        "中际旭创": "ZHONGJI",
        "长鑫科技": "CXMT",
        "兆易创新": "GIGADEV",
        "智谱": "ZHIPU",
        "宇树科技": "UNITREE",
        "腾讯控股": "TENCENT",
        "小米集团": "XIAOMI",
        "美团": "MEITUAN",
        "快手": "KUAISHOU",
        "泡泡玛特": "POPMART",
        "药明生物": "WUXIBIO",
        "MINIMAX": "MINIMAX",
    ]

    static func eligible(_ symbol: SymbolID, at date: Date) -> Bool {
        symbol.kind == .stock && [.sh, .sz, .hk, .us].contains(symbol.market)
            && MarketSession.phase(symbol.market, at: date) == .closed
    }

    static func okxSwapSlug(for quote: Quote) -> String? {
        if quote.symbol.market == .us {
            let code = quote.symbol.code.uppercased()
            guard !code.isEmpty else { return nil }
            return usOKXSlugAliases[code] ?? code
        }
        if let mapped = nonUSOKXSwapsBySymbol[quote.symbol] {
            return mapped
        }
        let cleanedName = normalizeCompanyName(quote.name)
        return nonUSOKXSwapsByName[cleanedName]
    }

    static func usdtSlug(fromSinaCode code: String) -> String? {
        let lower = code.lowercased()
        guard lower.hasPrefix("btc_btc"), lower.hasSuffix("usdt") else { return nil }
        let middle = lower.dropFirst("btc_btc".count).dropLast("usdt".count)
        guard !middle.isEmpty else { return nil }
        let slug = String(middle).uppercased()
        return usOKXSlugAliases[slug] ?? slug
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

    private struct OKXInstrumentsResponse: Decodable {
        struct Instrument: Decodable {
            var instId: String
            var instCategory: String?
            var state: String?
        }
        var data: [Instrument]?
    }

    static func parseOKXEquitySwapSlugs(_ data: Data) -> Set<String>? {
        guard let decoded = try? JSONDecoder().decode(OKXInstrumentsResponse.self, from: data),
              let items = decoded.data else { return nil }
        let suffix = "-USDT-SWAP"
        var slugs = Set<String>()
        for item in items where item.instCategory == "3" && item.state == "live" && item.instId.uppercased().hasSuffix(suffix) {
            let slug = String(item.instId.dropLast(suffix.count)).uppercased()
            if !slug.isEmpty {
                slugs.insert(slug)
            }
        }
        return slugs
    }

    private struct OKXTickersResponse: Decodable {
        struct Ticker: Decodable {
            var instId: String
            var last: String
            var sodUtc0: String
            var volCcy24h: String?
            var vol24h: String?
            var ts: String
        }
        var data: [Ticker]?
    }

    static func parseOKXSwapTickers(_ data: Data, allowedSlugs: Set<String>, at date: Date) -> [String: SinaDarkPoolSnapshot] {
        guard let decoded = try? JSONDecoder().decode(OKXTickersResponse.self, from: data),
              let tickers = decoded.data else { return [:] }
        let suffix = "-USDT-SWAP"
        var result: [String: SinaDarkPoolSnapshot] = [:]
        for ticker in tickers {
            let instID = ticker.instId.uppercased()
            guard instID.hasSuffix(suffix) else { continue }
            let slug = String(instID.dropLast(suffix.count))
            guard allowedSlugs.contains(slug),
                  let last = TextDecode.double(ticker.last), last.isFinite, last > 0,
                  let sodUtc0 = TextDecode.double(ticker.sodUtc0), sodUtc0.isFinite, sodUtc0 > 0,
                  let tsMs = Double(ticker.ts), tsMs.isFinite, tsMs > 0,
                  (last / sodUtc0 * 100).isFinite else { continue }
            let quotedAt = Date(timeIntervalSince1970: tsMs / 1000.0)
            let age = date.timeIntervalSince(quotedAt)
            guard age >= -60 && age <= maximumAge else { continue }
            let rawVolume = ticker.volCcy24h.flatMap(TextDecode.double)
                ?? ticker.vol24h.flatMap(TextDecode.double)
                ?? 0
            let volume = (rawVolume.isFinite && rawVolume >= 0) ? rawVolume : 0
            let info = DarkPoolInfo(
                code: instID,
                name: slug,
                volume: volume,
                quotedAt: quotedAt,
                currency: "USDT",
                provider: "OKX",
                isUTC0Baseline: true
            )
            result[slug] = SinaDarkPoolSnapshot(info: info, last: last, previous: sodUtc0, source: .okx)
        }
        return result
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
        if provider == "OKX" && code.uppercased().hasSuffix("-USDT-SWAP") {
            return true
        }
        return code.lowercased().hasSuffix("usdt") && !provider.localizedCaseInsensitiveContains("DEX")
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

    /// Ensures Sina fallback snapshots are expressed in USD; rejects non-US quotes whose local-currency inflation cannot be unwound.
    static func normalizeToUSD(_ snapshot: SinaDarkPoolSnapshot, for quote: Quote, fx: SinaFXRates) -> (snapshot: SinaDarkPoolSnapshot, divisor: Double)? {
        if quote.symbol.market == .us || snapshot.info.provider.localizedCaseInsensitiveContains("DEX") {
            var copy = snapshot
            copy.info.currency = "USD"
            return (copy, 1.0)
        }
        guard quote.last > 0, quote.last.isFinite else { return nil }
        let regularRate: Double?
        switch quote.symbol.market {
        case .sh, .sz: regularRate = fx.usdcnh
        case .hk: regularRate = fx.usdhkd
        default: regularRate = 1.0
        }
        guard let localPerUSD = regularRate, localPerUSD > 0 else { return nil }
        let regularUSD = quote.last / localPerUSD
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
                  let previous = TextDecode.double(f[3]), previous.isFinite, previous > 0,
                  let last = TextDecode.double(f[8]), last.isFinite, last > 0,
                  let volume = TextDecode.double(f[10]), volume.isFinite, volume >= 0,
                  let date = formatter.date(from: f[11] + " " + f[0]),
                  (last / previous * 100).isFinite else { continue }
            let isUTC0 = isUSDTFeed(code: record.key, provider: provider)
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
        var candidates: [SinaDarkPoolCandidate]
        var expiresAt: Date
    }
    struct BaselineEntry: Sendable {
        var price: Double?
        var expiresAt: Date
    }
    struct OKXSlugsEntry: Sendable {
        var slugs: Set<String>
        var expiresAt: Date
    }
    private var entries: [String: Entry] = [:]
    private var baselines: [String: BaselineEntry] = [:]
    private var okxSlugsEntry: OKXSlugsEntry?

    func get(_ key: String, at date: Date) -> [SinaDarkPoolCandidate]? {
        guard let entry = entries[key], date < entry.expiresAt else { return nil }
        return entry.candidates
    }

    func set(_ candidates: [SinaDarkPoolCandidate], key: String, at date: Date, failed: Bool = false) {
        if entries.count > 500 { entries = entries.filter { $0.value.expiresAt > date } }
        let lifetime: TimeInterval = failed ? 60 : (candidates.isEmpty ? 3600 : 21600)
        entries[key] = Entry(candidates: candidates, expiresAt: date.addingTimeInterval(lifetime))
    }

    func baseline(for key: String, at date: Date) -> BaselineEntry? {
        guard let entry = baselines[key], date < entry.expiresAt else { return nil }
        return entry
    }

    func setBaseline(_ price: Double?, key: String, expiresAt: Date, at date: Date) {
        if baselines.count > 500 { baselines = baselines.filter { $0.value.expiresAt > date } }
        baselines[key] = BaselineEntry(price: price, expiresAt: expiresAt)
    }

    func okxSlugs(at date: Date) -> Set<String>? {
        guard let entry = okxSlugsEntry, date < entry.expiresAt else { return nil }
        return entry.slugs
    }

    func setOKXSlugs(_ slugs: Set<String>, at date: Date, failed: Bool = false) {
        let lifetime: TimeInterval = (failed || slugs.isEmpty) ? 60 : 21600
        okxSlugsEntry = OKXSlugsEntry(slugs: slugs, expiresAt: date.addingTimeInterval(lifetime))
    }
}

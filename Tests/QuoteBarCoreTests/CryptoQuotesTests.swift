import Foundation
import Testing
@testable import QuoteBarCore

@Test func sinaCryptoParserMapsUSDAndUSDTPairsAndRejectsDarkPoolFeeds() throws {
    let body = """
    var hq_str_btc_btcbtcusd="15:54:26,0.0000,0.0000,52853.1600,0,52853.1600,53637.5400,50304.0000,50351.3800,比特币美元指数(BTC/USD),26575.9500,2026-12-04,1381556766.9630,20119925.0000,USD,,0";
    var hq_str_btc_btcdogeusdt="15:54:15,0.0000,0.0000,0.05643,0,0.05643,0.0576,0.05511,0.05517,狗狗币（DOGE/USDT）,263635263.0000,2026-12-04,14847761.7330,157012682859.0700,USD,,0";
    var hq_str_btc_btcpepeusd="15:54:33,0.0000,0.0000,0.00000331,0,0.00000332,0.00000338,0.00000323,0.00000324,PEPE,3999553808497.0000,2026-12-04,13161236.0381,413772343402507.7500,USD,,0";
    var hq_str_btc_btcnvdausdt="15:55:03,0.0000,0.0000,150.1300,0,150.1300,151.3400,142.8000,142.8800,英伟达（暗盘）,0.0000,2026-12-04,0.0000,0.0000,USD,,0";
    var hq_str_btc_btcamdusdt="15:55:03,0.0000,0.0000,150.0000,0,150.0000,151.0000,142.0000,149.0000,AMDUSDT,0.0000,2026-12-04,0.0000,0.0000,USD,,0";
    """
    let quotes = SinaQuoteParser.parseCryptoQuotes(body)

    let btc = try #require(quotes[.crypto("BTC")])
    #expect(btc.name == "比特币")
    #expect(btc.last == 50351.38)
    #expect(abs(btc.change - (50351.38 - 52853.16)) < 0.0001)
    #expect(abs(btc.changePercent - ((50351.38 - 52853.16) / 52853.16 * 100)) < 0.0001)
    #expect(btc.source == .sina)
    #expect(btc.symbol.market == .crypto)
    #expect(btc.symbol.kind == .spot)
    #expect(btc.shortDisplayName == "比特币")

    let doge = try #require(quotes[.crypto("DOGE")])
    #expect(doge.name == "狗狗币")
    #expect(doge.last == 0.05517)
    #expect(doge.source == .sina)

    let pepe = try #require(quotes[.crypto("PEPE")])
    #expect(pepe.name == "PEPE")
    #expect(pepe.last == 0.00000324)
    #expect(pepe.source == .sina)

    #expect(quotes[.crypto("NVDA")] == nil)
    #expect(quotes[.crypto("AMD")] == nil)
}

@Test func sinaCryptoParserPrefersFresherTimestampWhenBothUSDAndUSDTExist() throws {
    let body = """
    var hq_str_btc_btctonusdt="07:59:58,0.0000,0.0000,1.6030,0,1.6030,1.6140,1.5850,1.6000,Toncoin,291746.7900,2026-07-01,466332.3571,2686354889.5600,USD,,0";
    var hq_str_btc_btctonusd="15:54:00,0.0000,0.0000,1.8000,0,1.8000,1.8500,1.7900,1.8200,Toncoin,1000.0000,2026-12-04,1820.0000,2686354889.5600,USD,,0";
    """
    let quotes = SinaQuoteParser.parseCryptoQuotes(body)
    let ton = try #require(quotes[.crypto("TON")])
    #expect(ton.last == 1.82)
}

@Test func sinaCryptoSearchAcceptsCategory1CryptoAndRejectsCategory5DarkPools() {
    let cryptoSuggest = #"var suggestdata="BTCAAVEUSDT,71,btcaaveusdt,btcaaveusdt,AAVE,,AAVE,99,1,,92.94,,1";"#
    let hit = SinaQuoteParser.parseCryptoSearch(cryptoSuggest, matchingTicker: "aave")
    #expect(hit == SearchHit(symbol: .crypto("AAVE"), name: "AAVE"))

    let trumpSuggest = #"var suggestdata="BTCTRUMPUSD,71,btctrumpusd,btctrumpusd,特朗普币,,特朗普币,99,1,,0.818,,1";"#
    let trumpHit = SinaQuoteParser.parseCryptoSearch(trumpSuggest, matchingTicker: "TRUMP")
    #expect(trumpHit == SearchHit(symbol: .crypto("TRUMP"), name: "特朗普币"))

    let darkPoolSuggest = #"var suggestdata="BTCNVDAUSDT,71,btcnvdausdt,btcnvdausdt,英伟达（暗盘）,,英伟达（暗盘）,99,1,,150.13,,5";"#
    #expect(SinaQuoteParser.parseCryptoSearch(darkPoolSuggest, matchingTicker: "NVDA") == nil)
}

@Test func cryptoTickerNormalizationStripsPairSuffix() {
    #expect(CryptoCatalog.normalizeTicker("btc") == "BTC")
    #expect(CryptoCatalog.normalizeTicker("BTCUSDT") == "BTC")
    #expect(CryptoCatalog.normalizeTicker("eth-usd") == "ETH")
    #expect(CryptoCatalog.normalizeTicker("sol_usdt") == "SOL")
    #expect(CryptoCatalog.normalizeTicker("比特币") == nil)
    #expect(SymbolID.crypto("btcusdt").code == "BTC")
}

@Test func searchBitcoinAliasPrefersCryptoOverUSETF() {
    let etf = SearchHit(symbol: .usStock("BTC"), name: "Grayscale Bitcoin Mini Trust ET")
    let ranked = SearchResolver.resolve(
        query: "btc",
        tencent: [],
        eastMoney: [etf],
        crypto: CryptoCatalog.hits(matching: "btc")
    )
    let first = ranked.first
    #expect(first?.symbol == SymbolID.crypto("BTC"))
    #expect(first?.name == "比特币")
    #expect(ranked.contains { $0.symbol == etf.symbol })
}

@Test func searchChineseAndEnglishBitcoinNameHitsCryptoCaseInsensitively() {
    for query in ["比特币", "bitcoin", "Bitcoin", "BITCOIN", "BTC", "btc"] {
        let ranked = SearchResolver.resolve(query: query, tencent: [], eastMoney: [])
        #expect(ranked.first?.symbol == SymbolID.crypto("BTC"))
        #expect(ranked.first?.name == "比特币")
    }
    #expect(CryptoCatalog.hits(matching: "btb").isEmpty)
    #expect(CryptoCatalog.hits(matching: "bk").isEmpty)
}

@Test func searchEthereumFullNameAndTickerWithoutJianpin() {
    #expect(SearchResolver.resolve(query: "eth", tencent: [], eastMoney: []).first?.symbol == SymbolID.crypto("ETH"))
    #expect(SearchResolver.resolve(query: "ETH", tencent: [], eastMoney: []).first?.symbol == SymbolID.crypto("ETH"))
    #expect(SearchResolver.resolve(query: "以太坊", tencent: [], eastMoney: []).first?.symbol == SymbolID.crypto("ETH"))
    #expect(SearchResolver.resolve(query: "Ethereum", tencent: [], eastMoney: []).first?.symbol == SymbolID.crypto("ETH"))
    #expect(SearchResolver.resolve(query: "ytf", tencent: [], eastMoney: []).isEmpty)
}

@Test func providerCodesForCryptoUseSinaBTCFeeds() {
    let btc = SymbolID.crypto("BTC")
    #expect(ProviderCodes.sinaCryptoCodes(btc) == ["btc_btcbtcusdt", "btc_btcbtcusd"])
    #expect(ProviderCodes.cryptoCode(fromSinaCryptoKey: "btc_btcbtcusd") == "BTC")
    #expect(ProviderCodes.cryptoCode(fromSinaCryptoKey: "btc_btcdogeusdt") == "DOGE")
    #expect(ProviderCodes.cryptoCode(fromSinaCryptoKey: "btc_btcnvda") == nil)
    #expect(ProviderCodes.sinaListCode(btc) == nil)
    #expect(ProviderCodes.tonghuashunTimeCode(btc) == nil)
}

@Test func cryptoUsesSinaDomesticSourceOnly() {
    #expect(QuoteSourceChain.sources(for: .crypto("BTC")) == [.sina])
}

@Test func sinaBatchResolverFillsCryptoQuotes() {
    let btc = SymbolID.crypto("BTC")
    let eth = SymbolID.crypto("ETH")
    let sinaBTC = Quote(symbol: btc, name: "比特币", last: 80000, change: 2000, changePercent: 2.5, source: .sina)
    let sinaETH = Quote(symbol: eth, name: "以太坊", last: 2500, change: 50, changePercent: 2, source: .sina)
    let resolved = QuoteBatchResolver.resolve(
        symbols: [btc, eth],
        tencent: nil,
        eastMoney: nil,
        sina: [btc: sinaBTC, eth: sinaETH]
    )
    #expect(resolved[btc]?.source == .sina)
    #expect(resolved[btc]?.last == 80000)
    #expect(resolved[eth]?.source == .sina)
    #expect(resolved[eth]?.last == 2500)
}

@Test func watchlistGroupsCryptoSeparately() {
    var list = Watchlist(items: [
        .shIndex("000001"),
        .metal("AUUSDO"),
        .crypto("BTC"),
        .future("aum", quoteMarket: 113),
    ])
    let groups = list.groups()
    #expect(groups.map(\.family) == [.cn, .futures, .metal, .crypto])
    #expect(groups.first { $0.family == .crypto }?.items == [.crypto("BTC")])

    list.move(.crypto("BTC"), by: -1)
    #expect(list.groups().first { $0.family == .crypto }?.items == [.crypto("BTC")])
}

@Test func cryptoSessionIsAlwaysOpenIncludingWeekend() {
    #expect(MarketSession.isOpen(.crypto, at: weekday(tz: utc, hour: 10, minute: 0)))
    #expect(MarketSession.isOpen(.crypto, at: weekday(tz: utc, hour: 3, minute: 0)))
    #expect(MarketSession.isOpen(.crypto, at: saturday(tz: utc, hour: 10, minute: 0)))
    #expect(MarketSession.phase(.crypto, at: saturday(tz: utc, hour: 10, minute: 0)) == .regular)
}

@Test func cryptoCatalogHitsPrefixForBitcoinCash() {
    let hits = CryptoCatalog.hits(matching: "比特")
    #expect(hits.contains { $0.symbol == SymbolID.crypto("BTC") })
    #expect(hits.contains { $0.symbol == SymbolID.crypto("BCH") })
}

@Suite(.serialized)
struct CryptoQuoteServiceSinaTests {
    @Test func cryptoQuotesUseSinaOnlyAndNeverTouchOverseasExchanges() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CryptoSinaMockProtocol.self]
        let service = QuoteService(session: URLSession(configuration: config), timeout: 2)
        defer { service.session.invalidateAndCancel() }
        CryptoSinaMockProtocol.state.reset()

        let quotes = await service.quotes(for: [.crypto("BTC"), .crypto("DOGE")])

        let btc = try #require(quotes[.crypto("BTC")])
        #expect(btc.source == .sina)
        #expect(btc.name == "比特币")
        #expect(btc.last == 50351.38)
        #expect(abs(btc.changePercent - ((50351.38 - 52853.16) / 52853.16 * 100)) < 0.0001)

        let doge = try #require(quotes[.crypto("DOGE")])
        #expect(doge.source == .sina)
        #expect(doge.name == "狗狗币")
        #expect(doge.last == 0.05517)

        let hosts = Set(CryptoSinaMockProtocol.state.capturedURLs().compactMap(\.host))
        #expect(hosts == ["hq.sinajs.cn"])
    }
}

private final class CryptoSinaMockProtocol: URLProtocol, @unchecked Sendable {
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let (status, body) = Self.state.handle(url: url)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body.data(using: encoding)!)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []

        func reset() { lock.withLock { urls = [] } }
        func capturedURLs() -> [URL] { lock.withLock { urls } }

        func handle(url: URL) -> (Int, String) {
            lock.withLock { urls.append(url) }
            guard url.host == "hq.sinajs.cn" else {
                return (404, "")
            }
            let body = """
            var hq_str_btc_btcbtcusdt="";
            var hq_str_btc_btcbtcusd="15:54:26,0.0000,0.0000,52853.1600,0,52853.1600,53637.5400,50304.0000,50351.3800,比特币美元指数(BTC/USD),26575.9500,2026-12-04,1381556766.9630,20119925.0000,USD,,0";
            var hq_str_btc_btcdogeusdt="15:54:15,0.0000,0.0000,0.05643,0,0.05643,0.0576,0.05511,0.05517,狗狗币（DOGE/USDT）,263635263.0000,2026-12-04,14847761.7330,157012682859.0700,USD,,0";
            var hq_str_btc_btcdogeusd="";
            """
            return (200, body)
        }
    }
}

private let utc = TimeZone(identifier: "UTC")!

private func weekday(tz: TimeZone, hour: Int, minute: Int) -> Date {
    date(tz: tz, year: 2026, month: 8, day: 18, hour: hour, minute: minute)
}

private func saturday(tz: TimeZone, hour: Int, minute: Int) -> Date {
    date(tz: tz, year: 2026, month: 8, day: 22, hour: hour, minute: minute)
}

private func date(tz: TimeZone, year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = tz
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

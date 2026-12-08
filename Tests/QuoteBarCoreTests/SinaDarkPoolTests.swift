import Foundation
import Testing
@testable import QuoteBarCore

private let weekend = ISO8601DateFormatter().date(from: "2026-11-15T08:10:00Z")!
private let nvda = Quote(symbol: .usStock("NVDA"), name: "英伟达", last: 162.85,
                         change: -3.34, changePercent: -2.01, source: .tencent)
private let zhongji = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 494.81,
                            change: -37.38, changePercent: -7.02, source: .tencent)
private let zhongjiHK = Quote(symbol: .hkStock("03308"), name: "中际旭创", last: 584.0,
                              change: -32.5, changePercent: -5.27, source: .sina)
private let zhipuHK = Quote(symbol: .hkStock("02513"), name: "智谱", last: 364.0,
                            change: 5.8, changePercent: 1.62, source: .sina)

private let darkSearch = """
var suggestdata="NVDA,41,nvda,nvda,英伟达;BTCNVDA,71,btcnvda,btcnvda,NVDA（英伟达暗盘）;BTCNVDAUSDT,71,btcnvdausdt,btcnvdausdt,英伟达（暗盘）;BTCNVDAX,71,btcnvdax,btcnvdax,NVDAx（英伟达暗盘）;IPO,71,btcipo,btcipo,英伟达（暗盘ipo）;ETF,71,btcother,btcother,英伟达杠杆ETF（暗盘）";
"""

// Fields and layout from Sina's public response; volumes intentionally differ from turnover.
private let darkQuotes = """
var hq_str_btc_btcnvda="16:09:02,0,0,160.4013,0,160.4013,164.2955,155.0326,159.4951,NVDA（英伟达暗盘）,115735,2026-11-15,100,0,USD,数据来源OKX DEX,0";
var hq_str_btc_btcnvdausdt="16:09:02,0,0,159.9800,0,159.9700,161.6100,157.6500,159.7800,英伟达（暗盘）,0,2026-11-15,999999999,0,USD,,0";
var hq_str_btc_btcnvdax="16:09:02,0,0,160,0,160,164,155,159,NVDAx（英伟达暗盘）,50,2026-11-15,900000000,0,USD,,0";
var hq_str_btc_btczhongjiusdt="16:09:02,0,0,523.6419,0,523.5754,528.4984,489.7423,498.9235,中际旭创（暗盘）,0,2026-11-15,0,0,USD,,0";
var hq_str_btc_btczhipuusdt="16:09:02,0,0,353.4467,0,355.4854,397.2824,351.3011,363.9044,智谱（暗盘）,0,2026-11-15,0,0,USD,,0";
var hq_str_btc_btcanthropicba="16:09:02,0,0,1345.49,0,1345.49,1349.99,1320,1334.23,ANTHROPIC（暗盘ipo）,10000,2026-11-15,0,825000000,USD,,0";
var hq_str_fx_susdcnh="16:09:02,6.654200,6.654800,6.652300,61,6.652200,6.656100,6.650000,6.654200,离岸人民币（香港）,0.030000,0.001900,0.000917,,6.995700,6.642700,,2026-11-15";
var hq_str_fx_susdhkd="16:09:02,7.837600,7.837800,7.831000,68,7.831000,7.837800,7.831000,7.837600,美元兑港元即期汇率,0.080000,0.006600,0.0008683,,7.849100,7.781500,,2026-11-15";
"""

@Test func darkSearchMatchesWholeCompanyOrUSTickerIncludesAHSharesAndExcludesIPO() {
    #expect(SinaDarkPool.candidates(darkSearch, matching: nvda).map(\.code) == [
        "btc_btcnvda", "btc_btcnvdausdt", "btc_btcnvdax",
    ])
    let search = "var suggestdata=\"中际旭创,71,btczhongjiusdt,btczhongjiusdt,中际旭创（暗盘）;其他,71,btcother,btcother,中际旭创概念（暗盘）\";"
    #expect(SinaDarkPool.candidates(search, matching: zhongji).map(\.code) == ["btc_btczhongjiusdt"])
    // Unified USD dark pool matches both A-share 300308 and H-share 03308.
    #expect(SinaDarkPool.candidates(search, matching: zhongjiHK).map(\.code) == ["btc_btczhongjiusdt"])

    var englishName = nvda
    englishName.name = "NVIDIA Corp"
    #expect(SinaDarkPool.candidates(darkSearch, matching: englishName).contains { $0.code == "btc_btcnvdax" })
    #expect(SinaDarkPool.candidates(darkSearch, matching: englishName).contains { $0.code == "btc_btcnvdausdt" })

    // Sina intermittently names US *usdt dark pools "<TICKER>USDT" with category 5 (never crypto category 1).
    let flappedSearch = """
    var suggestdata="BTCNVDAUSDT,71,btcnvdausdt,btcnvdausdt,NVDAUSDT,,NVDAUSDT,99,1,,165.41,,5;BTCNVDAUSDT1,71,btcnvdausdt,btcnvdausdt,NVDAUSDT,,NVDAUSDT,99,1,,165.41,,1";
    """
    #expect(SinaDarkPool.candidates(flappedSearch, matching: nvda).map(\.code) == ["btc_btcnvdausdt"])
    let cryptoCategoryOnly = """
    var suggestdata="BTCNVDAUSDT,71,btcnvdausdt,btcnvdausdt,NVDAUSDT,,NVDAUSDT,99,1,,165.41,,1";
    """
    #expect(SinaDarkPool.candidates(cryptoCategoryOnly, matching: nvda).isEmpty)

    let flappedQuote = """
    var hq_str_btc_btcnvdausdt="16:09:02,0,0,159.9800,0,159.9700,161.6100,157.6500,159.7800,NVDAUSDT,0,2026-11-15,0,0,USD,,0";
    var hq_str_btc_btcatomusdt="16:09:02,0,0,1.284,0,1.284,1.3,1.2,1.25,阿童木,0,2026-11-15,0,0,USD,,0";
    """
    let parsedFlapped = SinaDarkPool.parse(flappedQuote)
    #expect(parsedFlapped["btc_btcnvdausdt"]?.info.isUTC0Baseline == true)
    #expect(parsedFlapped["btc_btcatomusdt"] == nil)
    #expect(SinaDarkPool.matches(name: "NVDAUSDT", code: "btc_btcnvdausdt", quote: nvda, last: 159.78))
    #expect(!SinaDarkPool.matches(name: "NVDAUSDT", code: "btc_btcnvdausdt", quote: nvda, last: 5.0))
}

@Test func sinaFallbackNormalizesCNYAndHKDInflatedFeedsToUSDAndRejectsMissingFX() throws {
    let parsed = SinaDarkPool.parse(darkQuotes)
    let fx = SinaDarkPool.parseFXRates(darkQuotes)
    #expect(fx.usdcnh == 6.6542)
    #expect(fx.usdhkd == 7.8376)

    let rawZhongji = try #require(parsed["btc_btczhongjiusdt"])
    let aShareUSD = try #require(SinaDarkPool.normalizeToUSD(rawZhongji, for: zhongji, fx: fx))
    #expect(abs(aShareUSD.snapshot.last - (498.9235 / 6.6542)) < 0.0001)
    #expect(abs(aShareUSD.snapshot.previous - (523.5754 / 6.6542)) < 0.0001)

    // H-share 03308 is in HKD (584), while Sina inflated btczhongjiusdt by USD/CNH (~498.9);
    // normalizeToUSD still detects the CNY inflation and unwinds to ~74.98 USD.
    let hShareUSD = try #require(SinaDarkPool.normalizeToUSD(rawZhongji, for: zhongjiHK, fx: fx))
    #expect(abs(hShareUSD.snapshot.last - (498.9235 / 6.6542)) < 0.0001)

    // Even when H/A premium exceeds 10% (above halfway between USD/CNH and USD/HKD),
    // passing the H-share reference quote keeps normalizeToUSD locked onto USD/CNH.
    let depressedAShare = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 400.0,
                                change: -40.0, changePercent: -9.09, source: .tencent)
    let highPremiumHShare = Quote(symbol: .hkStock("03308"), name: "中际旭创", last: 525.0,
                                  change: -5.0, changePercent: -0.94, source: .sina)
    let premiumQuote = """
    var hq_str_btc_btczhongjiusdt="16:09:02,0,0,474.0,0,446.5,450.0,440.0,445.8,中际旭创（暗盘）,0,2026-11-15,0,0,USD,,0";
    """
    let rawPremium = try #require(SinaDarkPool.parse(premiumQuote)["btc_btczhongjiusdt"])
    let anchoredUSD = try #require(SinaDarkPool.normalizeToUSD(
        rawPremium, for: depressedAShare, referenceQuote: highPremiumHShare, fx: fx
    ))
    #expect(anchoredUSD.divisor == fx.usdcnh)
    #expect(abs(anchoredUSD.snapshot.last - (445.8 / 6.6542)) < 0.0001)

    // HK-only 02513 智谱 is inflated by USD/HKD (~363.9); unwinds by 7.8376 to ~46.43 USD.
    let rawZhipu = try #require(parsed["btc_btczhipuusdt"])
    let zhipuUSD = try #require(SinaDarkPool.normalizeToUSD(rawZhipu, for: zhipuHK, fx: fx))
    #expect(abs(zhipuUSD.snapshot.last - (363.9044 / 7.8376)) < 0.0001)

    // Without FX rates, non-US local-currency feeds must never pass through as fake USD.
    #expect(SinaDarkPool.normalizeToUSD(rawZhongji, for: zhongji, fx: SinaFXRates()) == nil)
    #expect(SinaDarkPool.normalizeToUSD(rawZhipu, for: zhipuHK, fx: SinaFXRates()) == nil)
}

@Test func relativeToPreviousCloseCalculatesAHDualListingAndHandlesPreOpenRolloverAndLunchBreak() throws {
    let fx = SinaDarkPool.parseFXRates(darkQuotes)
    let darkZhongjiUSD = 498.9235 / 6.6542
    let darkZhipuUSD = 363.9044 / 7.8376

    // Weekend: A-share uses USD/CNH; H-share dual-listing uses USD/HKD.
    let aRel = try #require(SinaDarkPool.relativeToPreviousClose(darkLastUSD: darkZhongjiUSD, for: zhongji, fx: fx, at: weekend))
    #expect(aRel.localCurrency == "CNY")
    #expect(aRel.previousCloseLocal == 494.81)
    #expect(abs(aRel.previousCloseUSD - (494.81 / 6.6542)) < 0.0001)
    #expect(abs(aRel.changePercent - ((498.9235 / 494.81 - 1) * 100)) < 0.0001)
    #expect(aRel.summary.contains("较上个交易日收盘"))
    #expect(aRel.summary.contains("CNY"))
    #expect(aRel.summary.contains("6.6542"))

    let hRel = try #require(SinaDarkPool.relativeToPreviousClose(darkLastUSD: darkZhongjiUSD, for: zhongjiHK, fx: fx, at: weekend))
    #expect(hRel.localCurrency == "HKD")
    #expect(hRel.previousCloseLocal == 584.0)
    #expect(abs(hRel.previousCloseUSD - (584.0 / 7.8376)) < 0.0001)
    #expect(abs(hRel.changePercent - ((darkZhongjiUSD / (584.0 / 7.8376) - 1) * 100)) < 0.0001)

    // HK-only 智谱: dark pool slightly below Friday close -> negative relative change even when UTC+0 is positive.
    let zhipuRel = try #require(SinaDarkPool.relativeToPreviousClose(darkLastUSD: darkZhipuUSD, for: zhipuHK, fx: fx, at: weekend))
    #expect(zhipuRel.localCurrency == "HKD")
    #expect(zhipuRel.changeUSD < 0)
    #expect(zhipuRel.changePercent < 0)

    // US stocks compute relative change directly in USD (no FX rate suffix in tooltip) during closed hours.
    let usRel = try #require(SinaDarkPool.relativeToPreviousClose(darkLastUSD: 159.78, for: nvda, fx: SinaFXRates(), at: weekend))
    #expect(usRel.localCurrency == "USD")
    #expect(usRel.fxRate == 1.0)
    #expect(usRel.previousCloseLocal == 162.85)
    #expect(usRel.previousCloseUSD == 162.85)
    #expect(abs(usRel.changeUSD - (159.78 - 162.85)) < 0.0001)
    #expect(abs(usRel.changePercent - ((159.78 / 162.85 - 1) * 100)) < 0.0001)
    #expect(usRel.summary.contains("较上个交易日收盘"))
    #expect(usRel.summary.contains("收盘价 $162.85"))
    #expect(!usRel.summary.contains("汇率"))

    // US 23/5: daily 20:00-21:00 EST maintenance pause (Mon 20:30 EST = Tue 01:30Z) and Fri 20:00+ / Sun <21:00 are closed;
    // overnight (Sun 21:00 EST = Mon 02:00Z, Mon 02:30 EST = Mon 07:30Z), pre-market, regular, and after-hours are excluded.
    let usMaintenancePause = ISO8601DateFormatter().date(from: "2026-11-17T01:30:00Z")!
    let usFridayPostClose = ISO8601DateFormatter().date(from: "2026-11-14T02:00:00Z")!
    let usSundayOvernight = ISO8601DateFormatter().date(from: "2026-11-16T02:00:00Z")!
    let usMondayOvernight = ISO8601DateFormatter().date(from: "2026-11-16T07:30:00Z")!
    let usPreMarket = ISO8601DateFormatter().date(from: "2026-11-16T10:00:00Z")!
    let usAfterHours = ISO8601DateFormatter().date(from: "2026-11-16T22:00:00Z")!
    #expect(SinaDarkPool.relativeToPreviousClose(darkLastUSD: 159.78, for: nvda, fx: SinaFXRates(), at: usMaintenancePause) != nil)
    #expect(SinaDarkPool.relativeToPreviousClose(darkLastUSD: 159.78, for: nvda, fx: SinaFXRates(), at: usFridayPostClose) != nil)
    #expect(SinaDarkPool.relativeToPreviousClose(darkLastUSD: 159.78, for: nvda, fx: SinaFXRates(), at: usSundayOvernight) == nil)
    #expect(SinaDarkPool.relativeToPreviousClose(darkLastUSD: 159.78, for: nvda, fx: SinaFXRates(), at: usMondayOvernight) == nil)
    #expect(SinaDarkPool.relativeToPreviousClose(darkLastUSD: 159.78, for: nvda, fx: SinaFXRates(), at: usPreMarket) == nil)
    #expect(SinaDarkPool.relativeToPreviousClose(darkLastUSD: 159.78, for: nvda, fx: SinaFXRates(), at: usAfterHours) == nil)

    // Weekday pre-open (Monday 2026-11-16 09:26 CST = 01:26Z):
    // 1) Before provider date rollover (still Friday 2026-11-13): last is Friday's close.
    let mondayPreOpen = ISO8601DateFormatter().date(from: "2026-11-16T01:26:00Z")!
    let unrolled = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 440.0,
                         change: -44.13, changePercent: -9.12, source: .tencent,
                         previousClose: 484.13, quoteDay: "2026-11-13")
    let unrolledRel = try #require(SinaDarkPool.relativeToPreviousClose(darkLastUSD: darkZhongjiUSD, for: unrolled, fx: fx, at: mondayPreOpen))
    #expect(unrolledRel.previousCloseLocal == 440.0)

    // 2) After provider rolls over to Monday (2026-11-16) and call auction matches at 455.0:
    //    previousClose (440.0) is Friday's close, NOT the auction match 455.0.
    let rolledAuction = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 455.0,
                              change: 15.0, changePercent: 3.41, source: .tencent,
                              previousClose: 440.0, quoteDay: "2026-11-16")
    let rolledRel = try #require(SinaDarkPool.relativeToPreviousClose(darkLastUSD: darkZhongjiUSD, for: rolledAuction, fx: fx, at: mondayPreOpen))
    #expect(rolledRel.previousCloseLocal == 440.0)

    // 3) Morning reset where Sina returns last == 0 before matching: still resolves via previousClose.
    let resetZero = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 0,
                          change: -440.0, changePercent: -100, source: .sina,
                          previousClose: 440.0, quoteDay: "2026-11-16")
    let parsed = SinaDarkPool.parse(darkQuotes)
    let rawZhongji = try #require(parsed["btc_btczhongjiusdt"])
    let normalizedReset = try #require(SinaDarkPool.normalizeToUSD(rawZhongji, for: resetZero, fx: fx, at: mondayPreOpen))
    let resetRel = try #require(SinaDarkPool.relativeToPreviousClose(darkLastUSD: normalizedReset.snapshot.last, for: resetZero, fx: fx, at: mondayPreOpen))
    #expect(resetRel.previousCloseLocal == 440.0)

    // 4) Friday after close (2026-11-13 16:30 CST = 08:30Z): same day, uses Friday's close (last = 440.0), not Thursday's prevClose (484.13).
    let fridayAfterClose = ISO8601DateFormatter().date(from: "2026-11-13T08:30:00Z")!
    let afterCloseRel = try #require(SinaDarkPool.relativeToPreviousClose(darkLastUSD: darkZhongjiUSD, for: unrolled, fx: fx, at: fridayAfterClose))
    #expect(afterCloseRel.previousCloseLocal == 440.0)

    // 5) Lunch breaks (Monday 12:15 CST = 04:15Z for A-share; 12:30 HKT = 04:30Z for HK) are excluded.
    let cnLunch = ISO8601DateFormatter().date(from: "2026-11-16T04:15:00Z")!
    let hkLunch = ISO8601DateFormatter().date(from: "2026-11-16T04:30:00Z")!
    #expect(SinaDarkPool.relativeToPreviousClose(darkLastUSD: darkZhongjiUSD, for: zhongji, fx: fx, at: cnLunch) == nil)
    #expect(SinaDarkPool.relativeToPreviousClose(darkLastUSD: darkZhipuUSD, for: zhipuHK, fx: fx, at: hkLunch) == nil)
}

@Test func darkParserUsesLiveFXUTC0OpenForUsdtFeedsAndKeepsMetadata() throws {
    let parsed = SinaDarkPool.parse(darkQuotes)
    let snapshot = try #require(parsed["btc_btczhongjiusdt"])
    let quote = snapshot.overlay(zhongji)
    #expect(quote.last == 498.9235)
    #expect(abs(quote.change - (498.9235 - 523.5754)) < 0.000001)
    #expect(abs(quote.changePercent - (498.9235 / 523.5754 - 1) * 100) < 0.000001)
    #expect(quote.symbol == zhongji.symbol)
    #expect(quote.name == zhongji.name)
    #expect(quote.darkPool?.volume == 0)
    #expect(quote.darkPool?.currency == "USD")
    #expect(quote.darkPool?.quotedAt == weekend.addingTimeInterval(-58))
    #expect(parsed["btc_btcanthropicba"] == nil)

    // Stale-FX f[3] (466.6765 using ~7.075 FX) must NOT drag down changePercent when f[5] (439.6901) is live-FX UTC+0 open.
    let staleFXBody = """
    var hq_str_btc_btczhongjiusdt="16:04:04,0,0,466.6765,0,439.6901,449.6614,425.7035,434.6493,中际旭创（暗盘）,0,2026-12-07,0,0,USD,,0";
    var hq_str_btc_btccxmtusdt="16:04:04,0,0,42.3885,0,0.0000,40.1233,38.0823,39.0084,长鑫科技（暗盘）,0,2026-12-07,0,0,USD,,0";
    var hq_str_btc_btcnvda="16:04:04,0,0,160.4013,0,158.0000,164.2955,155.0326,159.4951,NVDA（英伟达暗盘）,115735,2026-12-07,100,0,USD,数据来源OKX DEX,0";
    """
    let staleParsed = SinaDarkPool.parse(staleFXBody)
    let zj = try #require(staleParsed["btc_btczhongjiusdt"])
    #expect(zj.previous == 439.6901)
    #expect(abs(zj.overlay(zhongji).changePercent - ((434.6493 / 439.6901 - 1) * 100)) < 0.0001)
    // Missing/zero f[5] on a *usdt feed falls back cleanly to f[3].
    #expect(try #require(staleParsed["btc_btccxmtusdt"]).previous == 42.3885)
    // Non-USDT DEX feeds keep f[3] until aligned by 60-minute kline.
    #expect(try #require(staleParsed["btc_btcnvda"]).previous == 160.4013)
}

@Test func hkCounterpartMatchesAHDualListingsAndRejectsNonMatchesAndRMBCounters() {
    let zhongjiSuggest = """
    var suggestdata="中际旭创,31,03308,03308,中际旭创,,中际旭创,99,1,ESG,,,;中际旭创（暗盘）,71,btczhongjiusdt,btczhongjiusdt,中际旭创（暗盘）,,中际旭创（暗盘）,99,1,,466.6765,,5";
    """
    #expect(SinaDarkPool.hkCounterpart(zhongjiSuggest, matching: zhongji) == .hkStock("03308"))
    #expect(SinaDarkPool.hkCounterpart(zhongjiSuggest, matching: zhongjiHK) == nil)

    let byd = Quote(symbol: .szStock("002594"), name: "比亚迪", last: 100, change: 0, changePercent: 0, source: .tencent)
    let bydSuggest = """
    var suggestdata="比亚迪股份-R,31,81211,81211,比亚迪股份-R,,比亚迪股份-R,99,1,,,;比亚迪电子,31,00285,00285,比亚迪电子,,比亚迪电子,99,1,,,;比亚迪股份,31,01211,01211,比亚迪股份,,比亚迪股份,99,1,,,";
    """
    #expect(SinaDarkPool.hkCounterpart(bydSuggest, matching: byd) == .hkStock("01211"))

    let cxmt = Quote(symbol: .shStock("688825"), name: "长鑫科技", last: 39.0, change: -0.3, changePercent: -0.76, source: .tencent)
    let cxmtSuggest = """
    var suggestdata="协鑫科技,31,03800,03800,协鑫科技,,协鑫科技,99,1,,,;长鑫科技（暗盘）,71,btccxmtusdt,btccxmtusdt,长鑫科技（暗盘）,,长鑫科技（暗盘）,99,1,,42.3885,,5;亨鑫科技,31,01085,01085,亨鑫科技,,亨鑫科技,99,1,,,";
    """
    #expect(SinaDarkPool.hkCounterpart(cxmtSuggest, matching: cxmt) == nil)
}

@Test func darkPrefersFreshUSDTFeedThenLargestVolumeAndRejectsStalePrices() throws {
    let parsed = SinaDarkPool.parse(darkQuotes)
    let snapshots = ["btc_btcnvda", "btc_btcnvdausdt", "btc_btcnvdax"].compactMap { parsed[$0] }
    #expect(SinaDarkPool.best(snapshots, at: weekend)?.info.code == "btc_btcnvdausdt")
    #expect(SinaDarkPool.best(snapshots, at: weekend)?.info.isUTC0Baseline == true)
    #expect(SinaDarkPool.best(snapshots, at: weekend.addingTimeInterval(901)) == nil)
    #expect(SinaDarkPool.best(snapshots, at: weekend.addingTimeInterval(-120)) == nil)

    // Without a fresh *usdt feed, prefer largest volume (not turnover).
    let dexOnly = ["btc_btcnvda", "btc_btcnvdax"].compactMap { parsed[$0] }
    #expect(SinaDarkPool.best(dexOnly, at: weekend)?.info.code == "btc_btcnvda")
    #expect(SinaDarkPool.best(dexOnly, at: weekend)?.info.isUTC0Baseline == false)

    var staleUSDT = try #require(parsed["btc_btcnvdausdt"])
    staleUSDT.info.quotedAt = weekend.addingTimeInterval(-1800)
    #expect(SinaDarkPool.best([staleUSDT, dexOnly[0], dexOnly[1]], at: weekend)?.info.code == "btc_btcnvda")

    var staleDex = try #require(parsed["btc_btcnvda"])
    staleDex.info.quotedAt = weekend.addingTimeInterval(-1800)
    #expect(SinaDarkPool.best([staleDex, dexOnly[1]], at: weekend)?.info.code == "btc_btcnvdax")

    var a = dexOnly[0]
    var b = dexOnly[1]
    a.info.volume = 0
    b.info.volume = 0
    #expect(SinaDarkPool.best([a, b], at: weekend)?.info.code == SinaDarkPool.best([b, a], at: weekend)?.info.code)
}

@Test func utc0BaselineParserMatchesShanghai0800BoundaryAndHandlesPreRollover() throws {
    let json = """
    {"result":{"status":{"code":0},"data":[
      {"d":"2026-11-15 00:00:00","o":"160","h":"162","l":"159","c":"161.50","v":"10","a":"1600"},
      {"d":"2026-11-15 07:00:00","o":"161","h":"162","l":"160","c":"160.20","v":"10","a":"1600"},
      {"d":"2026-11-15 08:00:00","o":"160.20","h":"161","l":"159.5","c":"159.98","v":"10","a":"1600"},
      {"d":"2026-11-15 09:00:00","o":"159.98","h":"161","l":"159","c":"160.40","v":"10","a":"1600"}
    ]}}
    """.data(using: .utf8)!
    let exact = try #require(SinaDarkPool.parseUTC0Baseline(json, at: weekend))
    #expect(exact.price == 159.98)
    #expect(exact.exact == true)

    // 2026-11-16 03:00 CST == 2026-11-15 19:00 UTC still belongs to the 2026-11-15 UTC+0 day.
    let preRollover = ISO8601DateFormatter().date(from: "2026-11-15T19:00:00Z")!
    let stillSameDay = try #require(SinaDarkPool.parseUTC0Baseline(json, at: preRollover))
    #expect(stillSameDay.price == 159.98)
    #expect(stillSameDay.exact == true)

    let sparseJson = """
    {"result":{"status":{"code":0},"data":[
      {"d":"2026-11-15 07:00:00","o":"161","h":"162","l":"160","c":"160.20","v":"10","a":"1600"},
      {"d":"2026-11-15 09:00:00","o":"159.98","h":"161","l":"159","c":"160.40","v":"10","a":"1600"}
    ]}}
    """.data(using: .utf8)!
    let sparse = try #require(SinaDarkPool.parseUTC0Baseline(sparseJson, at: weekend))
    #expect(sparse.price == 160.20)
    #expect(sparse.exact == false)

    for invalid in ["", "{}", #"{"result":{"data":[]}}"#, #"{"result":{"data":[{"d":"2026-11-15 08:00:00","c":"0"}]}}"#] {
        #expect(SinaDarkPool.parseUTC0Baseline(invalid.data(using: .utf8)!, at: weekend) == nil)
    }
}

@Test func malformedDarkPricesAndMissingVolumesCannotReplaceNormalQuotes() {
    let valid = "16:09:02,0,0,160,0,160,170,150,159,英伟达（暗盘）,10,2026-11-15"
    for payload in ["", valid.replacingOccurrences(of: ",159,", with: ",nan,"),
                    valid.replacingOccurrences(of: ",159,", with: ",0,"),
                    valid.replacingOccurrences(of: ",160,", with: ",0,"),
                    valid.replacingOccurrences(of: ",10,2026", with: ",,2026"),
                    valid.replacingOccurrences(of: ",10,2026", with: ",-1,2026"),
                    valid.replacingOccurrences(of: "2026-11-15", with: "invalid")] {
        #expect(SinaDarkPool.parse("var hq_str_btc_btcnvda=\"\(payload)\";").isEmpty)
    }
}

@Test func darkEligibilityPreservesRegularPreAndPostMarketAndExcludesOtherAssets() {
    #expect(SinaDarkPool.eligible(nvda.symbol, at: weekend))
    #expect(SinaDarkPool.eligible(zhongji.symbol, at: weekend))
    #expect(SinaDarkPool.eligible(zhongjiHK.symbol, at: weekend))
    for hour in [2, 7, 9, 15, 22] { // New York Sun 21:00 (overnight), Mon 02:00 (overnight), 04:00 (pre), 10:00 (regular), 17:00 (after) in November.
        let date = ISO8601DateFormatter().date(from: String(format: "2026-11-16T%02d:00:00Z", hour))!
        #expect(!SinaDarkPool.eligible(nvda.symbol, at: date))
    }
    // Daily 20:00-21:00 EST maintenance pause (Mon 20:30 EST = Tue 01:30Z) stays eligible for dark pool.
    let maintenancePause = ISO8601DateFormatter().date(from: "2026-11-17T01:30:00Z")!
    #expect(SinaDarkPool.eligible(nvda.symbol, at: maintenancePause))
    for symbol in [SymbolID.usETF("SPY"), .usIndex("NDX"), .crypto("BTC"), .metal("AUUSDO")] {
        #expect(!SinaDarkPool.eligible(symbol, at: weekend))
    }
}

@Test func darkMarkSurvivesCompactMenuBarTitle() {
    for style in [MenuBarTitleStyle.full, .compact] {
        let title = MenuBarTitle.text(name: "中际旭创", changePercent: -5.66, style: style, isDarkPool: true)
        #expect(title.contains("暗盘"))
        #expect(!MenuBarTitle.text(name: "中际旭创", changePercent: -5.66, style: style).contains("暗盘"))
    }
}

private let dexKline = """
{"result":{"status":{"code":0},"data":[{"d":"2026-11-15 00:00:00","c":"160.4013"},{"d":"2026-11-15 08:00:00","c":"159.0000"},{"d":"2026-11-15 09:00:00","c":"159.4951"}]}}
"""

@Suite(.serialized)
struct SinaDarkPoolServiceTests {
    @Test func sinaDarkPoolConvertsNonUSFeedsToUSDAndNeverTouchesOKX() async throws {
        let service = makeService()
        defer { service.session.invalidateAndCancel() }
        let zhongjiSearch = "var suggestdata=\"中际旭创,71,btczhongjiusdt,btczhongjiusdt,中际旭创（暗盘）\";"
        DarkPoolProtocol.state.configure(search: zhongjiSearch, quotes: darkQuotes)

        let overlaid = await service.overlayDarkPool(
            on: [zhongji.symbol: zhongji, zhongjiHK.symbol: zhongjiHK],
            at: weekend
        )
        let aShare = try #require(overlaid[zhongji.symbol])
        let hShare = try #require(overlaid[zhongjiHK.symbol])
        #expect(aShare.source == .sina)
        #expect(abs(aShare.last - (498.9235 / 6.6542)) < 0.0001)
        #expect(abs(hShare.last - (498.9235 / 6.6542)) < 0.0001)
        #expect(abs(aShare.change - ((498.9235 - 523.5754) / 6.6542)) < 0.0001)
        #expect(aShare.darkPool?.currency == "USD")
        let aRel = try #require(aShare.darkPool?.relativeToPreviousClose)
        let hRel = try #require(hShare.darkPool?.relativeToPreviousClose)
        #expect(abs(aRel.changePercent - ((498.9235 / 494.81 - 1) * 100)) < 0.0001)
        #expect(abs(hRel.changePercent - (((498.9235 / 6.6542) / (584.0 / 7.8376) - 1) * 100)) < 0.0001)
        #expect(aShare.darkPool?.detail.contains("较上个交易日收盘") == true)
        #expect(hShare.darkPool?.detail.contains("HKD") == true)
        #expect(!DarkPoolProtocol.state.hosts.contains("www.okx.com"))
    }

    @Test func ahDualListedAShareAnchorsRelativeCloseToHKCounterpartAndRespectsHKSession() async throws {
        let service = makeService()
        defer { service.session.invalidateAndCancel() }
        let ahSearch = """
        var suggestdata="中际旭创,31,03308,03308,中际旭创,,中际旭创,99,1,ESG,,,;中际旭创（暗盘）,71,btczhongjiusdt,btczhongjiusdt,中际旭创（暗盘）,,中际旭创（暗盘）,99,1,,466.6765,,5";
        """
        let ahQuotes = """
        var hq_str_btc_btczhongjiusdt="16:04:04,0,0,466.6765,0,439.6901,449.6614,425.7035,434.5884,中际旭创（暗盘）,0,2026-12-07,0,0,USD,,0";
        var hq_str_fx_susdcnh="16:04:21,6.666700,6.667000,6.665000,78,6.664500,6.670300,6.662500,6.666700,离岸人民币（香港）,0.03,0.0017,0.00117,,6.9957,6.6427,,2026-12-07";
        var hq_str_fx_susdhkd="16:04:19,7.835400,7.835600,7.834600,28,7.834600,7.835800,7.833000,7.835400,美元兑港元即期汇率,0.01,0.0008,0.0003574,,7.8491,7.7815,,2026-12-07";
        var hq_str_rt_hk03308="ZJ INNOLIGHT,中际旭创,516.000,526.000,527.500,501.000,510.000,-16.000,-3.042,509.500,510.000,1447488584.4,2813172,46.87,0,1322,473,2026/12/07,16:08:13,100|0,N|Y|Y,510|484.6|535.5,0|||0|0|0, |0,Y";
        """
        DarkPoolProtocol.state.configure(search: ahSearch, quotes: ahQuotes)

        let aOnly = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 409.60,
                          change: -30.40, changePercent: -6.91, source: .tencent,
                          previousClose: 440.00, quoteDay: "2026-12-07")

        // After both A-share (15:00) and HK (16:00) close: Monday 2026-12-07 16:05 CST = 08:05Z.
        let afterBothClose = ISO8601DateFormatter().date(from: "2026-12-07T08:05:00Z")!
        let overlaid = await service.overlayDarkPool(on: [aOnly.symbol: aOnly], at: afterBothClose)
        let q = try #require(overlaid[aOnly.symbol])
        #expect(DarkPoolProtocol.state.lastQuoteURL?.contains("rt_hk03308") == true)
        #expect(abs(q.last - (434.5884 / 6.6667)) < 0.0001)
        #expect(abs(q.changePercent - ((434.5884 / 439.6901 - 1) * 100)) < 0.001)
        let rel = try #require(q.darkPool?.relativeToPreviousClose)
        #expect(rel.referenceSymbol == .hkStock("03308"))
        #expect(rel.inlinePrefix == "较港股")
        #expect(rel.localCurrency == "HKD")
        #expect(rel.previousCloseLocal == 510.0)
        #expect(abs(rel.changePercent - (((434.5884 / 6.6667) / (510.0 / 7.8354) - 1) * 100)) < 0.001)
        #expect(rel.summary.contains("暗盘锚定港股 03308"))

        // Between 15:00 and 16:00 CST (Monday 2026-12-07 15:30 CST = 07:30Z): A-share closed, HK still open -> no relative close tag yet.
        let hkStillOpen = ISO8601DateFormatter().date(from: "2026-12-07T07:30:00Z")!
        DarkPoolProtocol.state.updateQuotes(ahQuotes.replacingOccurrences(of: "16:04:04", with: "15:29:00"))
        let midAfternoon = await service.overlayDarkPool(on: [aOnly.symbol: aOnly], at: hkStillOpen)
        let midQ = try #require(midAfternoon[aOnly.symbol])
        #expect(midQ.darkPool != nil)
        #expect(midQ.darkPool?.relativeToPreviousClose == nil)

        // If HK quote is missing from the Sina response, never fall back to A-share cross-market spread.
        let missingHK = ahQuotes
            .split(separator: "\n")
            .filter { !$0.contains("rt_hk03308") }
            .joined(separator: "\n")
        DarkPoolProtocol.state.updateQuotes(missingHK)
        let withoutHK = await service.overlayDarkPool(on: [aOnly.symbol: aOnly], at: afterBothClose)
        let withoutHKQ = try #require(withoutHK[aOnly.symbol])
        #expect(withoutHKQ.darkPool != nil)
        #expect(withoutHKQ.darkPool?.relativeToPreviousClose == nil)
    }

    @Test func lunchBreakDarkPoolKeepsUTC0OverlayWithoutRelativePreviousClose() async throws {
        let service = makeService()
        defer { service.session.invalidateAndCancel() }
        let lunch = ISO8601DateFormatter().date(from: "2026-11-16T04:15:00Z")! // Mon 12:15 CST/HKT
        let lunchQuotes = darkQuotes
            .replacingOccurrences(of: "2026-11-15", with: "2026-11-16")
            .replacingOccurrences(of: "16:09:02", with: "12:14:00")
        let search = "var suggestdata=\"中际旭创,71,btczhongjiusdt,btczhongjiusdt,中际旭创（暗盘）\";"
        DarkPoolProtocol.state.configure(search: search, quotes: lunchQuotes)

        let overlaid = await service.overlayDarkPool(
            on: [zhongji.symbol: zhongji, zhongjiHK.symbol: zhongjiHK],
            at: lunch
        )
        let aShare = try #require(overlaid[zhongji.symbol])
        let hShare = try #require(overlaid[zhongjiHK.symbol])
        #expect(aShare.darkPool != nil)
        #expect(hShare.darkPool != nil)
        #expect(aShare.darkPool?.relativeToPreviousClose == nil)
        #expect(hShare.darkPool?.relativeToPreviousClose == nil)
        #expect(aShare.darkPool?.detail.contains("较上个交易日收盘") == false)
    }

    @Test func refreshPrefersUsdtFeedFallsBackToAlignedDexAndReturnsToRegularAtOpen() async throws {
        let service = makeService()
        defer { service.session.invalidateAndCancel() }
        DarkPoolProtocol.state.configure(search: darkSearch, quotes: darkQuotes, kline: dexKline)

        // When OKX is unavailable, fresh Sina *usdt feed wins and needs zero kline calls.
        let first = await service.quotes(for: [nvda.symbol], at: weekend)
        let firstQuote = try #require(first[nvda.symbol])
        #expect(firstQuote.darkPool?.code == "btc_btcnvdausdt")
        #expect(firstQuote.darkPool?.isUTC0Baseline == true)
        let firstRel = try #require(firstQuote.darkPool?.relativeToPreviousClose)
        #expect(firstRel.localCurrency == "USD")
        #expect(firstRel.previousCloseLocal == 162.85)
        #expect(abs(firstRel.changePercent - ((159.78 / 162.85 - 1) * 100)) < 0.0001)
        #expect(firstQuote.darkPool?.detail.contains("UTC+0") == true)
        #expect(firstQuote.darkPool?.detail.contains("较上个交易日收盘") == true)
        #expect(DarkPoolProtocol.state.klineCount == 0)

        // When *usdt goes stale, fall back to highest-volume DEX and align baseline via 08:00 kline.
        let staleUsdtQuotes = darkQuotes.replacingOccurrences(of: "英伟达（暗盘）,0,2026-11-15", with: "英伟达（暗盘）,0,2026-11-14")
        DarkPoolProtocol.state.updateQuotes(staleUsdtQuotes)
        let second = await service.quotes(for: [nvda.symbol], at: weekend)
        let secondQuote = try #require(second[nvda.symbol])
        #expect(secondQuote.darkPool?.code == "btc_btcnvda")
        #expect(secondQuote.darkPool?.isUTC0Baseline == true)
        #expect(abs((secondQuote.darkPool?.relativeToPreviousClose?.changePercent ?? 0) - ((159.4951 / 162.85 - 1) * 100)) < 0.0001)
        #expect(abs(secondQuote.change - (159.4951 - 159.0)) < 0.0001)
        #expect(abs(secondQuote.changePercent - (159.4951 / 159.0 - 1) * 100) < 0.0001)
        #expect(DarkPoolProtocol.state.klineCount == 1)

        // Cached baseline avoids repeat kline fetches while fresh DEX volumes are still re-compared.
        let third = await service.quotes(for: [nvda.symbol], at: weekend)
        #expect(third[nvda.symbol]?.darkPool?.code == "btc_btcnvda")
        #expect(DarkPoolProtocol.state.klineCount == 1)
        DarkPoolProtocol.state.updateQuotes(staleUsdtQuotes.replacingOccurrences(of: "NVDAx（英伟达暗盘）,50,", with: "NVDAx（英伟达暗盘）,200000,"))
        let fourth = await service.quotes(for: [nvda.symbol], at: weekend)
        #expect(fourth[nvda.symbol]?.darkPool?.code == "btc_btcnvdax")
        #expect(DarkPoolProtocol.state.klineCount == 2)
        #expect(DarkPoolProtocol.state.searchCount == 1)

        let open = ISO8601DateFormatter().date(from: "2026-11-16T15:00:00Z")!
        let regular = await service.quotes(for: [nvda.symbol], at: open)
        #expect(regular[nvda.symbol]?.darkPool == nil)
        #expect(regular[nvda.symbol]?.last == 162.85)
        #expect(DarkPoolProtocol.state.searchCount == 1)
    }

    @Test func usOvernightOverlaysLiveSinaStockAndNQFuturesWithoutDarkPool() async throws {
        let service = makeService()
        defer { service.session.invalidateAndCancel() }
        let overnightSina = """
        var hq_str_gb_nvda="英伟达,138.8100,-7.81,2026-12-07 10:22:56,-11.7600,140.0500,141.1800,136.5100,243.1200,124.2500,345830898,367659043,3345321000000,9.34,14.860000,0.00,2.37,0.00,0.00,24100000000,69,137.7800,-0.74,-1.03,Dec 06 09:22PM EST,Dec 04 04:00PM EST,150.5700,0,1,2026,48066171572.9635,140.0000,133.6800,331141785.7086,137.0200,138.8100,2413095,1796610175";
        var hq_str_hf_NQ="26939.550,,26919.000,26920.750,27120.000,26621.500,10:22:59,26937.750,26923.750,0,1,1,2026-12-07,纳斯达克指数期货,0";
        """
        DarkPoolProtocol.state.configure(search: darkSearch, quotes: overnightSina)

        // 2026-12-07 10:22 CST == Sun 2026-12-06 21:22 EST (US overnight).
        let overnightDate = ISO8601DateFormatter().date(from: "2026-12-07T02:22:00Z")!
        let result = await service.quotes(for: [nvda.symbol, .usIndex("NDX")], at: overnightDate)
        let nvdaQuote = try #require(result[nvda.symbol])
        let ndxQuote = try #require(result[.usIndex("NDX")])
        #expect(nvdaQuote.name == "英伟达")
        #expect(nvdaQuote.last == 137.78)
        #expect(nvdaQuote.change == -1.03)
        #expect(nvdaQuote.changePercent == -0.74)
        #expect(nvdaQuote.darkPool == nil)
        #expect(ndxQuote.name == "纳斯达克100")
        #expect(abs(ndxQuote.last - 26939.55) < 0.001)
        #expect(ndxQuote.darkPool == nil)
        #expect(DarkPoolProtocol.state.searchCount == 0)
        #expect(DarkPoolProtocol.state.lastQuoteURL?.contains("gb_nvda") == true)
        #expect(DarkPoolProtocol.state.lastQuoteURL?.contains("hf_NQ") == true)
    }

    @Test func dexFallbackKeepsSinaBaselineWhenKlineFailsAndProbesUsdtForUSTicker() async throws {
        let service = makeService()
        defer { service.session.invalidateAndCancel() }
        // Search omits btcnvdausdt (like short tickers such as MU); service still probes btc_btcnvdausdt.
        let searchWithoutUsdt = """
        var suggestdata="BTCNVDA,71,btcnvda,btcnvda,NVDA（英伟达暗盘）;BTCNVDAX,71,btcnvdax,btcnvdax,NVDAx（英伟达暗盘）";
        """
        DarkPoolProtocol.state.configure(search: searchWithoutUsdt, quotes: darkQuotes, kline: "HTTP_FAILURE")
        let probed = await service.overlayDarkPool(on: [nvda.symbol: nvda], at: weekend)
        #expect(probed[nvda.symbol]?.darkPool?.code == "btc_btcnvdausdt")
        #expect(DarkPoolProtocol.state.lastQuoteURL?.contains("btc_btcnvdausdt") == true)

        // When *usdt is absent and kline fails, DEX falls back cleanly to Sina's own f[3] baseline.
        let dexOnlyQuotes = darkQuotes.replacingOccurrences(of: "英伟达（暗盘）,0,2026-11-15", with: "英伟达（暗盘）,0,2026-11-14")
        DarkPoolProtocol.state.updateQuotes(dexOnlyQuotes)
        let fallback = await service.overlayDarkPool(on: [nvda.symbol: nvda], at: weekend)
        let quote = try #require(fallback[nvda.symbol])
        #expect(quote.darkPool?.code == "btc_btcnvda")
        #expect(quote.darkPool?.isUTC0Baseline == false)
        #expect(abs(quote.change - (159.4951 - 160.4013)) < 0.0001)
    }

    @Test func failuresEmptyAndStaleDataPreserveOriginalQuote() async {
        for body in ["", darkQuotes.replacingOccurrences(of: "2026-11-15", with: "2026-11-14"), "HTTP_FAILURE"] {
            let service = makeService()
            DarkPoolProtocol.state.configure(search: darkSearch, quotes: body)
            let result = await service.overlayDarkPool(on: [nvda.symbol: nvda], at: weekend)
            #expect(result[nvda.symbol] == nvda)
            service.session.invalidateAndCancel()
        }
        let service = makeService()
        defer { service.session.invalidateAndCancel() }
        DarkPoolProtocol.state.configure(search: "HTTP_FAILURE", quotes: darkQuotes)
        #expect(await service.overlayDarkPool(on: [nvda.symbol: nvda], at: weekend)[nvda.symbol] == nvda)
        #expect(await service.overlayDarkPool(on: [nvda.symbol: nvda], at: weekend)[nvda.symbol] == nvda)
        #expect(DarkPoolProtocol.state.searchCount == 1)
    }

    @Test func hkDarkPoolStripsSuffixSupportsOKXDexAndBlocksNonOneToOneADR() async throws {
        // 1) Lookup queries strip HK board suffixes (-W/-SW/-WP/-S/fullwidth/inline) while keeping US ticker.
        let minimax = Quote(symbol: .hkStock("00100"), name: "MINIMAX-W", last: 170.3,
                            change: -3.5, changePercent: -2.01, source: .sina,
                            previousClose: 173.8, quoteDay: "2026-12-08")
        let minimaxWP = Quote(symbol: .hkStock("00100"), name: "MINIMAX-WP", last: 170.3,
                              change: -3.5, changePercent: -2.01, source: .sina)
        let babaHK = Quote(symbol: .hkStock("09988"), name: "阿里巴巴－Ｗ", last: 85.8,
                           change: 1.25, changePercent: 1.48, source: .sina)
        let nioHK = Quote(symbol: .hkStock("09866"), name: "蔚来－ＳＷ", last: 18.61,
                          change: -0.5, changePercent: -2.62, source: .sina)
        let biliInline = Quote(symbol: .hkStock("09626"), name: "哔哩哔哩w", last: 94.8,
                               change: 2.4, changePercent: 2.60, source: .sina)
        let tripHK = Quote(symbol: .hkStock("09961"), name: "携程集团－Ｓ", last: 325.8,
                           change: -0.2, changePercent: -0.06, source: .sina)
        #expect(SinaDarkPool.lookupQuery(for: minimax) == "MINIMAX")
        #expect(SinaDarkPool.lookupQuery(for: minimaxWP) == "MINIMAX")
        #expect(SinaDarkPool.lookupQuery(for: babaHK) == "阿里巴巴")
        #expect(SinaDarkPool.lookupQuery(for: nioHK) == "蔚来")
        #expect(SinaDarkPool.lookupQuery(for: biliInline) == "哔哩哔哩")
        #expect(SinaDarkPool.lookupQuery(for: tripHK) == "携程集团")
        #expect(SinaDarkPool.lookupQuery(for: nvda) == "NVDA")

        // 2) Unlisted English HK stocks dynamically match category=5 DEX contracts and reject category=1 crypto.
        let deepseek = Quote(symbol: .hkStock("09998"), name: "DEEPSEEK-W", last: 196.0,
                             change: 0, changePercent: 0, source: .sina)
        let dynamicSuggest = """
        var suggestdata="BTCDEEPSEEKB,71,btcdeepseekb,btcdeepseekb,DEEPSEEKB,,DEEPSEEKB,99,1,,25.10,,5;BTCDEEPSEEKX,71,btcdeepseekx,btcdeepseekx,DEEPSEEKx,,DEEPSEEKx,99,1,,25.20,,5;BTCFAKE,71,btcdeepseekb,btcdeepseekb,DEEPSEEKB,,DEEPSEEKB,99,1,,25.10,,1";
        """
        #expect(SinaDarkPool.candidates(dynamicSuggest, matching: deepseek).map(\.code) == [
            "btc_btcdeepseekb", "btc_btcdeepseekx",
        ])
        let cryptoOnlySuggest = """
        var suggestdata="BTCDEEPSEEKB,71,btcdeepseekb,btcdeepseekb,DEEPSEEKB,,DEEPSEEKB,99,1,,25.10,,1";
        """
        #expect(SinaDarkPool.candidates(cryptoOnlySuggest, matching: deepseek).isEmpty)

        // US label-less category=5 DEX contracts match, while single-letter US tickers do not collide.
        let meta = Quote(symbol: .usStock("META"), name: "Meta", last: 655.0,
                         change: 0, changePercent: 0, source: .tencent)
        let metaSuggest = """
        var suggestdata="BTCMETAB,71,btcmetab,btcmetab,METAB,,METAB,99,1,,653.48,,5;BTCMETAx,71,btcmetax,btcmetax,METAx,,METAx,99,1,,652.33,,5";
        """
        #expect(SinaDarkPool.candidates(metaSuggest, matching: meta).map(\.code) == [
            "btc_btcmetab", "btc_btcmetax",
        ])
        let agilent = Quote(symbol: .usStock("A"), name: "Agilent", last: 130.0,
                            change: 0, changePercent: 0, source: .tencent)
        #expect(!SinaDarkPool.matches(name: "AB", code: "btc_btcab", quote: agilent, category: "5"))

        // 3) parse() accepts OKX DEX USD ticker names without "暗盘" and rejects non-DEX crypto/IPO.
        let hkDexQuotes = """
        var hq_str_btc_btcminimaxb="16:05:00,0,0,22.1400,0,22.1400,23.1100,20.5800,21.9000,MINIMAXB,139.0000,2026-12-08,3017.8230,0,USD,数据来源OKX DEX,0";
        var hq_str_btc_btcminimaxx="16:05:00,0,0,22.3485,0,22.3485,23.1042,20.6474,21.9403,MINIMAXx,0.0000,2026-12-08,0,0,USD,数据来源OKX DEX,0";
        var hq_str_btc_btctencentb="16:05:00,0,0,43.9700,0,43.9700,45.1200,43.4052,44.6900,TENCENTB,196.0000,2026-12-08,8677.1532,0,USD,数据来源OKX DEX,0";
        var hq_str_btc_btcntesx="16:05:00,0,0,105.0352,0,105.0352,108.0000,102.0000,105.2560,NTESx（网易暗盘）,10.0000,2026-12-08,1052.56,0,USD,数据来源OKX DEX,0";
        var hq_str_btc_btcbaba="16:05:00,0,0,87.1526,0,87.1526,88.0910,85.6044,87.5187,BABA（阿里巴巴暗盘）,112.0000,2026-12-08,9777.65,0,USD,数据来源OKX DEX,0";
        var hq_str_btc_btclion="16:05:00,0,0,11.4884,0,11.4884,11.6000,11.3000,11.5000,LIon（理想汽车暗盘）,50.0000,2026-12-08,575.00,0,USD,数据来源OKX DEX,0";
        var hq_str_btc_btcdoge="16:05:00,0,0,0.1800,0,0.1800,0.1900,0.1700,0.1850,DOGE,99999,2026-12-08,18500,0,USD,,0";
        var hq_str_fx_susdcnh="16:05:00,6.670000,6.670200,6.669000,10,6.669000,6.671000,6.668000,6.670000,离岸人民币（香港）,0.01,0.0007,0.0001,,6.99,6.64,,2026-12-08";
        var hq_str_fx_susdhkd="16:05:00,7.832000,7.832200,7.831000,10,7.831000,7.833000,7.830000,7.832000,美元兑港元即期汇率,0.01,0.0008,0.0001,,7.85,7.78,,2026-12-08";
        """
        let parsed = SinaDarkPool.parse(hkDexQuotes)
        let fx = SinaDarkPool.parseFXRates(hkDexQuotes)
        #expect(parsed["btc_btcminimaxb"] != nil)
        #expect(parsed["btc_btcminimaxx"] != nil)
        #expect(parsed["btc_btctencentb"] != nil)
        #expect(parsed["btc_btcdoge"] == nil)

        // 4) normalizeToUSD enforces 1:1 USD parity for non-US DEX and blocks 2:1 / 5:1 / 8:1 ADRs and missing FX.
        let tencentHK = Quote(symbol: .hkStock("00700"), name: "腾讯控股", last: 350.0,
                              change: 10.8, changePercent: 3.18, source: .sina,
                              previousClose: 339.2, quoteDay: "2026-12-08")
        let ntesHK = Quote(symbol: .hkStock("09999"), name: "网易", last: 165.9,
                           change: 4.1, changePercent: 2.53, source: .sina,
                           previousClose: 161.8, quoteDay: "2026-12-08")
        let liHK = Quote(symbol: .hkStock("02015"), name: "理想汽车－Ｗ", last: 43.18,
                         change: 0.68, changePercent: 1.60, source: .sina,
                         previousClose: 42.5, quoteDay: "2026-12-08")
        let closedHK = ISO8601DateFormatter().date(from: "2026-12-08T08:10:00Z")! // Tue 16:10 HKT
        let minimaxSnap = try #require(parsed["btc_btcminimaxb"])
        let ntesSnap = try #require(parsed["btc_btcntesx"])
        let babaSnap = try #require(parsed["btc_btcbaba"])
        let liSnap = try #require(parsed["btc_btclion"])
        #expect(SinaDarkPool.normalizeToUSD(minimaxSnap, for: minimax, fx: fx, at: closedHK)?.divisor == 1.0)
        #expect(SinaDarkPool.normalizeToUSD(minimaxSnap, for: minimax, fx: SinaFXRates(), at: closedHK) == nil)
        #expect(SinaDarkPool.normalizeToUSD(ntesSnap, for: ntesHK, fx: fx, at: closedHK) == nil)
        #expect(SinaDarkPool.normalizeToUSD(babaSnap, for: babaHK, fx: fx, at: closedHK) == nil)
        #expect(SinaDarkPool.normalizeToUSD(liSnap, for: liHK, fx: fx, at: closedHK) == nil)

        // 5) End-to-end QuoteService overlay: MINIMAX-W strips -W, 00700 uses known HK table, ADRs stay regular.
        let service = makeService()
        defer { service.session.invalidateAndCancel() }
        DarkPoolProtocol.state.configure(
            search: "",
            quotes: hkDexQuotes,
            searchByKey: [
                "MINIMAX": #"var suggestdata="BTCMINIMAXB,71,btcminimaxb,btcminimaxb,MINIMAXB,,MINIMAXB,99,1,,22.14,,5;BTCMINIMAXx,71,btcminimaxx,btcminimaxx,MINIMAXx,,MINIMAXx,99,1,,22.3485,,5";"#,
                "腾讯控股": #"var suggestdata="";"#,
                "网易": #"var suggestdata="NTESx（网易暗盘）,71,btcntesx,btcntesx,NTESx（网易暗盘）,,NTESx（网易暗盘）,99,1,,105.0352,,5";"#,
                "理想汽车": #"var suggestdata="LIon（理想汽车暗盘）,71,btclion,btclion,LIon（理想汽车暗盘）,,LIon（理想汽车暗盘）,99,1,,11.4884,,5";"#,
            ],
            klineBySymbol: [
                "btcminimaxb": #"{"result":{"data":[{"d":"2026-12-08 08:00:00","c":"21.7900"},{"d":"2026-12-08 16:00:00","c":"21.9000"}]}}"#,
                "btctencentb": #"{"result":{"data":[{"d":"2026-12-08 08:00:00","c":"43.6300"},{"d":"2026-12-08 16:00:00","c":"44.6900"}]}}"#,
            ]
        )

        let overlaid = await service.overlayDarkPool(
            on: [
                minimax.symbol: minimax,
                tencentHK.symbol: tencentHK,
                ntesHK.symbol: ntesHK,
                liHK.symbol: liHK,
            ],
            at: closedHK
        )
        #expect(DarkPoolProtocol.state.searchKeys.contains("MINIMAX"))
        #expect(!DarkPoolProtocol.state.searchKeys.contains("MINIMAX-W"))
        #expect(DarkPoolProtocol.state.searchKeys.contains("理想汽车"))

        let minimaxOut = try #require(overlaid[minimax.symbol])
        #expect(minimaxOut.darkPool?.code == "btc_btcminimaxb")
        #expect(minimaxOut.darkPool?.isUTC0Baseline == true)
        #expect(abs(minimaxOut.changePercent - ((21.9 / 21.79 - 1) * 100)) < 0.001)
        let minimaxRel = try #require(minimaxOut.darkPool?.relativeToPreviousClose)
        #expect(minimaxRel.localCurrency == "HKD")
        #expect(abs(minimaxRel.changePercent - ((21.9 / (170.3 / 7.832) - 1) * 100)) < 0.001)

        let tencentOut = try #require(overlaid[tencentHK.symbol])
        #expect(tencentOut.darkPool?.code == "btc_btctencentb")
        #expect(tencentOut.darkPool?.isUTC0Baseline == true)
        #expect(abs(tencentOut.changePercent - ((44.69 / 43.63 - 1) * 100)) < 0.001)

        #expect(overlaid[ntesHK.symbol] == ntesHK)
        #expect(overlaid[liHK.symbol] == liHK)

        // 6) Even when Sina suggest fails, verified HK dark-pool codes still fall back cleanly.
        let fallbackService = makeService()
        defer { fallbackService.session.invalidateAndCancel() }
        DarkPoolProtocol.state.configure(search: "HTTP_FAILURE", quotes: hkDexQuotes)
        let fallbackOut = await fallbackService.overlayDarkPool(on: [minimax.symbol: minimax], at: closedHK)
        #expect(fallbackOut[minimax.symbol]?.darkPool?.code == "btc_btcminimaxb")
    }

    private func makeService() -> QuoteService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DarkPoolProtocol.self]
        return QuoteService(session: URLSession(configuration: config))
    }
}

private final class DarkPoolProtocol: URLProtocol, @unchecked Sendable {
    static let state = State()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let body = Self.state.response(for: url)
        if body == "HTTP_FAILURE" {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let encoding: String.Encoding = (url.host == "quotes.sina.cn")
            ? .utf8
            : String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body.data(using: encoding)!)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var search = ""
        private var searchByKey: [String: String] = [:]
        private var quotes = ""
        private var kline = ""
        private var klineBySymbol: [String: String] = [:]
        private var count = 0
        private var klines = 0
        private var recordedHosts: Set<String> = []
        private var recordedSearchKeys: [String] = []
        private var quoteURL: String?
        var searchCount: Int { lock.withLock { count } }
        var klineCount: Int { lock.withLock { klines } }
        var hosts: Set<String> { lock.withLock { recordedHosts } }
        var searchKeys: [String] { lock.withLock { recordedSearchKeys } }
        var lastQuoteURL: String? { lock.withLock { quoteURL } }
        func configure(
            search: String,
            quotes: String,
            kline: String = "",
            searchByKey: [String: String] = [:],
            klineBySymbol: [String: String] = [:]
        ) {
            lock.withLock {
                self.search = search
                self.searchByKey = searchByKey
                self.quotes = quotes
                self.kline = kline
                self.klineBySymbol = klineBySymbol
                count = 0
                klines = 0
                recordedHosts = []
                recordedSearchKeys = []
                quoteURL = nil
            }
        }
        func updateQuotes(_ body: String) { lock.withLock { quotes = body } }
        func response(for url: URL) -> String {
            lock.withLock {
                if let host = url.host { recordedHosts.insert(host) }
                if url.host == "suggest3.sinajs.cn" {
                    count += 1
                    let key = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "key" })?.value ?? ""
                    recordedSearchKeys.append(key)
                    if let mapped = searchByKey[key] { return mapped }
                    return search
                }
                if url.host == "hq.sinajs.cn" { quoteURL = url.absoluteString; return quotes }
                if url.host == "quotes.sina.cn" {
                    klines += 1
                    let sym = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "symbol" })?.value ?? ""
                    if let mapped = klineBySymbol[sym] { return mapped }
                    return kline.isEmpty ? "HTTP_FAILURE" : kline
                }
                if url.host == "qt.gtimg.cn" {
                    var nvdaFields = Array(repeating: "0", count: 33)
                    nvdaFields[1] = "英伟达"; nvdaFields[3] = "162.85"; nvdaFields[31] = "-3.34"; nvdaFields[32] = "-2.01"
                    var ndxFields = Array(repeating: "0", count: 33)
                    ndxFields[1] = "纳斯达克100"; ndxFields[3] = "26895.39"; ndxFields[31] = "-715.60"; ndxFields[32] = "-2.59"
                    return "v_usNVDA=\"\(nvdaFields.joined(separator: "~"))\";\nv_usNDX=\"\(ndxFields.joined(separator: "~"))\";"
                }
                return "HTTP_FAILURE"
            }
        }
    }
}

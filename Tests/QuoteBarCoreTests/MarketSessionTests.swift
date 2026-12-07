import Foundation
import Testing
@testable import QuoteBarCore

@Test func aShareRegularHoursExcludeLunchWeekendAndClose() {
    #expect(MarketSession.isOpen(.sh, at: weekday(tz: shanghai, hour: 10, minute: 0)))
    #expect(MarketSession.isOpen(.sz, at: weekday(tz: shanghai, hour: 14, minute: 0)))
    #expect(!MarketSession.isOpen(.sh, at: weekday(tz: shanghai, hour: 9, minute: 29)))
    #expect(!MarketSession.isOpen(.sh, at: weekday(tz: shanghai, hour: 12, minute: 0)))
    #expect(!MarketSession.isOpen(.sh, at: weekday(tz: shanghai, hour: 15, minute: 0)))
    #expect(!MarketSession.isOpen(.sh, at: saturday(tz: shanghai, hour: 10, minute: 0)))
}

@Test func hongKongRegularHoursIncludeAfternoonAfterAShareClose() {
    #expect(MarketSession.isOpen(.hk, at: weekday(tz: hongKong, hour: 10, minute: 0)))
    #expect(MarketSession.isOpen(.hk, at: weekday(tz: hongKong, hour: 15, minute: 30)))
    #expect(!MarketSession.isOpen(.hk, at: weekday(tz: hongKong, hour: 12, minute: 10)))
    #expect(!MarketSession.isOpen(.hk, at: weekday(tz: hongKong, hour: 16, minute: 0)))
}

@Test func preOpenOrAfterCloseAppliesToAShareAndHKExcludingLunchBreak() {
    // A-share: before 09:30, after 15:00, and weekends — never regular hours or 11:30-13:00 lunch.
    #expect(MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 0, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 9, minute: 29)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 9, minute: 30)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 11, minute: 29)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 11, minute: 30)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 12, minute: 15)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 12, minute: 59)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 13, minute: 0)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 14, minute: 59)))
    #expect(MarketSession.isPreOpenOrAfterClose(.sh, at: weekday(tz: shanghai, hour: 15, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.sz, at: weekday(tz: shanghai, hour: 21, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.sz, at: saturday(tz: shanghai, hour: 12, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.sh, at: sunday(tz: shanghai, hour: 12, minute: 0)))

    // Hong Kong: before 09:30, after 16:00, and weekends — never regular hours or 12:00-13:00 lunch.
    #expect(MarketSession.isPreOpenOrAfterClose(.hk, at: weekday(tz: hongKong, hour: 9, minute: 29)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.hk, at: weekday(tz: hongKong, hour: 9, minute: 30)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.hk, at: weekday(tz: hongKong, hour: 12, minute: 0)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.hk, at: weekday(tz: hongKong, hour: 12, minute: 30)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.hk, at: weekday(tz: hongKong, hour: 15, minute: 59)))
    #expect(MarketSession.isPreOpenOrAfterClose(.hk, at: weekday(tz: hongKong, hour: 16, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.hk, at: saturday(tz: hongKong, hour: 12, minute: 0)))

    // US 23/5: closed only during Mon-Thu 20:00-21:00 maintenance pause, Fri 20:00+, Saturday, and Sun <21:00.
    #expect(!MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 0, minute: 0)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 3, minute: 59)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 4, minute: 0)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 10, minute: 0)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 17, minute: 0)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 19, minute: 59)))
    #expect(MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 20, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 20, minute: 59)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.us, at: weekday(tz: newYork, hour: 21, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.us, at: friday(tz: newYork, hour: 21, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.us, at: saturday(tz: newYork, hour: 12, minute: 0)))
    #expect(MarketSession.isPreOpenOrAfterClose(.us, at: sunday(tz: newYork, hour: 20, minute: 59)))
    #expect(!MarketSession.isPreOpenOrAfterClose(.us, at: sunday(tz: newYork, hour: 21, minute: 0)))

    // Non-equity markets are never in this window.
    for market in [SymbolID.Market.qh, .metal, .crypto] {
        #expect(!MarketSession.isPreOpenOrAfterClose(market, at: saturday(tz: shanghai, hour: 12, minute: 0)))
        #expect(!MarketSession.isPreOpenOrAfterClose(market, at: weekday(tz: shanghai, hour: 8, minute: 30)))
    }
}

@Test func usSessionIncludes23By5OvernightPreAndAfterHours() {
    #expect(MarketSession.isOpen(.us, at: sunday(tz: newYork, hour: 21, minute: 0)))
    #expect(!MarketSession.isOpen(.us, at: sunday(tz: newYork, hour: 20, minute: 59)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 0, minute: 0)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 3, minute: 59)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 4, minute: 0)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 9, minute: 29)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 10, minute: 0)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 15, minute: 59)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 16, minute: 0)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 19, minute: 59)))
    #expect(!MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 20, minute: 0)))
    #expect(!MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 20, minute: 59)))
    #expect(MarketSession.isOpen(.us, at: weekday(tz: newYork, hour: 21, minute: 0)))
    #expect(MarketSession.isOpen(.us, at: friday(tz: newYork, hour: 3, minute: 30)))
    #expect(!MarketSession.isOpen(.us, at: friday(tz: newYork, hour: 20, minute: 0)))
    #expect(!MarketSession.isOpen(.us, at: friday(tz: newYork, hour: 21, minute: 0)))
    #expect(!MarketSession.isOpen(.us, at: saturday(tz: newYork, hour: 10, minute: 0)))
    // Beijing 10:00 on a summer weekday == New York 22:00 previous evening (US overnight).
    #expect(MarketSession.isOpen(.us, at: weekday(tz: shanghai, hour: 10, minute: 0)))
    // Beijing 08:30 on a summer weekday == New York 20:30 previous evening (maintenance pause).
    #expect(!MarketSession.isOpen(.us, at: weekday(tz: shanghai, hour: 8, minute: 30)))
}

@Test func usPhaseLabelsOvernightPreAndAfterHoursOnly() {
    #expect(MarketSession.phase(.us, at: sunday(tz: newYork, hour: 20, minute: 59)) == .closed)
    #expect(MarketSession.phase(.us, at: sunday(tz: newYork, hour: 21, minute: 0)) == .overnight)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 0, minute: 0)) == .overnight)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 3, minute: 59)) == .overnight)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 4, minute: 0)) == .preMarket)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 9, minute: 29)) == .preMarket)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 9, minute: 30)) == .regular)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 15, minute: 59)) == .regular)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 16, minute: 0)) == .afterHours)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 19, minute: 59)) == .afterHours)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 20, minute: 0)) == .closed)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 20, minute: 59)) == .closed)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 21, minute: 0)) == .overnight)
    #expect(MarketSession.phase(.us, at: friday(tz: newYork, hour: 21, minute: 0)) == .closed)
    #expect(MarketSession.phase(.us, at: saturday(tz: newYork, hour: 5, minute: 0)) == .closed)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 22, minute: 0)).label == "夜盘")
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 8, minute: 0)).label == "盘前")
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 12, minute: 0)).label == nil)
    #expect(MarketSession.phase(.us, at: weekday(tz: newYork, hour: 17, minute: 0)).label == "盘后")
    #expect(MarketSession.phase(.sh, at: weekday(tz: shanghai, hour: 10, minute: 0)).label == nil)
}

@Test func carouselKeepsOnlyOpenIndicesFromWatchlist() {
    let list = [
        SymbolID.shIndex("000001"),
        SymbolID.szIndex("399001"),
        SymbolID.hkIndex("HSI"),
        SymbolID.usIndex("NDX"),
        SymbolID.shETF("510300"),
        SymbolID.usStock("AAPL"),
    ]

    // Summer weekday 10:00 CST == Mon 22:00 EDT (US overnight is also open).
    let asiaMorning = CarouselSelection.indices(
        from: list,
        at: weekday(tz: shanghai, hour: 10, minute: 0)
    )
    #expect(asiaMorning == [
        SymbolID.shIndex("000001"),
        SymbolID.szIndex("399001"),
        SymbolID.hkIndex("HSI"),
        SymbolID.usIndex("NDX"),
    ])

    // Winter weekday 09:40 CST == previous day 20:40 EST (US daily 20:00-21:00 maintenance pause).
    let asiaMorningDuringUSPause = CarouselSelection.indices(
        from: list,
        at: date(tz: shanghai, year: 2026, month: 12, day: 8, hour: 9, minute: 40)
    )
    #expect(asiaMorningDuringUSPause == [
        SymbolID.shIndex("000001"),
        SymbolID.szIndex("399001"),
        SymbolID.hkIndex("HSI"),
    ])

    let hkAfternoonWithUSOvernight = CarouselSelection.indices(
        from: list,
        at: weekday(tz: hongKong, hour: 15, minute: 30)
    )
    #expect(hkAfternoonWithUSOvernight == [SymbolID.hkIndex("HSI"), SymbolID.usIndex("NDX")])

    let usHours = CarouselSelection.indices(
        from: list,
        at: weekday(tz: newYork, hour: 10, minute: 0)
    )
    #expect(usHours == [SymbolID.usIndex("NDX")])

    let weekend = CarouselSelection.indices(
        from: list,
        at: saturday(tz: shanghai, hour: 10, minute: 0)
    )
    #expect(weekend.isEmpty)
}

@Test func carouselIncludesUSIndicesDuringOvernightPreAndAfterHours() {
    let list = [
        SymbolID.shIndex("000001"),
        SymbolID.hkIndex("HSI"),
        SymbolID.usIndex("NDX"),
        SymbolID.usStock("AAPL"),
    ]

    #expect(CarouselSelection.indices(from: list, at: weekday(tz: newYork, hour: 5, minute: 0)) == [
        SymbolID.usIndex("NDX"),
    ])
    #expect(CarouselSelection.indices(from: list, at: weekday(tz: newYork, hour: 17, minute: 0)) == [
        SymbolID.usIndex("NDX"),
    ])
    #expect(CarouselSelection.indices(from: list, at: weekday(tz: newYork, hour: 21, minute: 0)) == [
        SymbolID.usIndex("NDX"),
    ])
    #expect(CarouselSelection.indices(from: list, at: sunday(tz: newYork, hour: 21, minute: 0)) == [
        SymbolID.usIndex("NDX"),
    ])
    #expect(CarouselSelection.indices(from: list, at: weekday(tz: newYork, hour: 20, minute: 30)).isEmpty)
    #expect(CarouselSelection.indices(from: list, at: friday(tz: newYork, hour: 21, minute: 0)).isEmpty)
}

@Test func carouselAddsOpenMetalsAndCryptoButNotStocksOrFutures() {
    let list = [
        SymbolID.shIndex("000001"),
        SymbolID.usIndex("NDX"),
        SymbolID.usStock("AAPL"),
        SymbolID.future("aum", quoteMarket: 113),
        SymbolID.metal("AUUSDO"),
        SymbolID.crypto("BTC"),
    ]

    #expect(CarouselSelection.indices(from: list, at: weekday(tz: newYork, hour: 10, minute: 0)) == [
        SymbolID.usIndex("NDX"),
        SymbolID.metal("AUUSDO"),
        SymbolID.crypto("BTC"),
    ])
    #expect(CarouselSelection.indices(from: list, at: weekday(tz: newYork, hour: 17, minute: 30)) == [
        SymbolID.usIndex("NDX"),
        SymbolID.crypto("BTC"),
    ])
    #expect(CarouselSelection.indices(from: list, at: saturday(tz: newYork, hour: 10, minute: 0)) == [
        SymbolID.crypto("BTC"),
    ])
    #expect(CarouselSelection.indices(from: list, at: sunday(tz: newYork, hour: 18, minute: 0)) == [
        SymbolID.metal("AUUSDO"),
        SymbolID.crypto("BTC"),
    ])
}

private let shanghai = TimeZone(identifier: "Asia/Shanghai")!
private let hongKong = TimeZone(identifier: "Asia/Hong_Kong")!
private let newYork = TimeZone(identifier: "America/New_York")!

private func weekday(tz: TimeZone, hour: Int, minute: Int) -> Date {
    date(tz: tz, year: 2026, month: 8, day: 18, hour: hour, minute: minute)
}

private func friday(tz: TimeZone, hour: Int, minute: Int) -> Date {
    date(tz: tz, year: 2026, month: 8, day: 21, hour: hour, minute: minute)
}

private func saturday(tz: TimeZone, hour: Int, minute: Int) -> Date {
    date(tz: tz, year: 2026, month: 8, day: 22, hour: hour, minute: minute)
}

private func sunday(tz: TimeZone, hour: Int, minute: Int) -> Date {
    date(tz: tz, year: 2026, month: 8, day: 23, hour: hour, minute: minute)
}

private func date(tz: TimeZone, year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = tz
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

import Foundation

public enum MarketSessionPhase: Equatable, Sendable {
    case closed
    case preMarket
    case regular
    case afterHours

    public var label: String? {
        switch self {
        case .preMarket: return "盘前"
        case .afterHours: return "盘后"
        case .regular, .closed: return nil
        }
    }
}

public enum MarketSession {
    public static func isOpen(_ market: SymbolID.Market, at date: Date = Date()) -> Bool {
        phase(market, at: date) != .closed
    }

    /// A 股、港股与美股「收盘后至次日开盘前」窗口：
    /// - A 股 / 港股：盘后、周末及早盘 09:30 前（不含午休与正常交易时段）
    /// - 美股：休市暗盘时段（周末及纽约时间 20:00 至次日 04:00 盘前开始前）
    public static func isPreOpenOrAfterClose(_ market: SymbolID.Market, at date: Date = Date()) -> Bool {
        switch market {
        case .sh, .sz, .hk:
            let zone = timeZone(for: market)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let weekday = calendar.component(.weekday, from: date)
            if weekday == 1 || weekday == 7 { return true }
            let minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
            let closeMinutes = market == .hk ? 16 * 60 : 15 * 60
            return minutes < 9 * 60 + 30 || minutes >= closeMinutes
        case .us:
            return phase(.us, at: date) == .closed
        case .qh, .metal, .crypto:
            return false
        }
    }

    /// 交易日早盘开盘前（A/H 为本地 00:00–09:30，美股为纽约时间 00:00–04:00）。
    static func isWeekdayPreOpen(_ market: SymbolID.Market, at date: Date = Date()) -> Bool {
        let cutoffMinutes: Int
        switch market {
        case .sh, .sz, .hk: cutoffMinutes = 9 * 60 + 30
        case .us: cutoffMinutes = 4 * 60
        case .qh, .metal, .crypto: return false
        }
        let zone = timeZone(for: market)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let weekday = calendar.component(.weekday, from: date)
        guard weekday != 1, weekday != 7 else { return false }
        let minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return minutes < cutoffMinutes
    }

    static func localDayString(for market: SymbolID.Market, at date: Date) -> String {
        let zone = timeZone(for: market)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    public static func phase(_ market: SymbolID.Market, at date: Date = Date()) -> MarketSessionPhase {
        let zone = timeZone(for: market)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let weekday = calendar.component(.weekday, from: date)
        let minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        switch market {
        case .sh, .sz:
            guard weekday != 1, weekday != 7 else { return .closed }
            if inRange(minutes, start: 9 * 60 + 30, end: 11 * 60 + 30)
                || inRange(minutes, start: 13 * 60, end: 15 * 60) {
                return .regular
            }
            return .closed
        case .hk:
            guard weekday != 1, weekday != 7 else { return .closed }
            if inRange(minutes, start: 9 * 60 + 30, end: 12 * 60)
                || inRange(minutes, start: 13 * 60, end: 16 * 60) {
                return .regular
            }
            return .closed
        case .us:
            guard weekday != 1, weekday != 7 else { return .closed }
            if inRange(minutes, start: 4 * 60, end: 9 * 60 + 30) { return .preMarket }
            if inRange(minutes, start: 9 * 60 + 30, end: 16 * 60) { return .regular }
            if inRange(minutes, start: 16 * 60, end: 20 * 60) { return .afterHours }
            return .closed
        case .qh:
            return domesticFuturesPhase(weekday: weekday, minutes: minutes)
        case .metal:
            return metalPhase(weekday: weekday, minutes: minutes)
        case .crypto:
            return .regular
        }
    }

    public static func timeZone(for market: SymbolID.Market) -> TimeZone {
        switch market {
        case .sh, .sz, .qh:
            return TimeZone(identifier: "Asia/Shanghai") ?? .current
        case .hk:
            return TimeZone(identifier: "Asia/Hong_Kong") ?? .current
        case .us, .metal:
            return TimeZone(identifier: "America/New_York") ?? .current
        case .crypto:
            return TimeZone(identifier: "UTC") ?? .current
        }
    }

    /// 国内商品：日盘 09:00–11:30 / 13:30–15:15，夜盘 21:00–02:30；周日 21:00 开周。
    static func domesticFuturesPhase(weekday: Int, minutes: Int) -> MarketSessionPhase {
        if weekday == 1 {
            return minutes >= 21 * 60 ? .regular : .closed
        }
        if weekday == 7 {
            return inRange(minutes, start: 0, end: 2 * 60 + 30) ? .regular : .closed
        }
        if inRange(minutes, start: 0, end: 2 * 60 + 30)
            || inRange(minutes, start: 9 * 60, end: 11 * 60 + 30)
            || inRange(minutes, start: 13 * 60 + 30, end: 15 * 60 + 15)
            || minutes >= 21 * 60 {
            return .regular
        }
        return .closed
    }

    /// 伦敦金等贵金属现货：纽约时间周日 18:00 至周五 17:00，其间每日 17:00–18:00 休息。
    static func metalPhase(weekday: Int, minutes: Int) -> MarketSessionPhase {
        if weekday == 7 { return .closed }
        if weekday == 1 {
            return minutes >= 18 * 60 ? .regular : .closed
        }
        if weekday == 6 {
            return minutes < 17 * 60 ? .regular : .closed
        }
        if inRange(minutes, start: 17 * 60, end: 18 * 60) { return .closed }
        return .regular
    }

    /// Half-open interval [start, end) in minutes from midnight.
    static func inRange(_ minutes: Int, start: Int, end: Int) -> Bool {
        minutes >= start && minutes < end
    }
}

public enum CarouselSelection {
    public static func indices(from symbols: [SymbolID], at date: Date = Date()) -> [SymbolID] {
        symbols.filter { eligible($0) && MarketSession.isOpen($0.market, at: date) }
    }

    /// Indices plus watchlist metals/crypto. Stocks, ETFs, and futures stay out unless pinned.
    static func eligible(_ symbol: SymbolID) -> Bool {
        switch symbol.market {
        case .crypto, .metal:
            return true
        case .sh, .sz, .hk, .us:
            return symbol.kind == .index
        case .qh:
            return false
        }
    }
}

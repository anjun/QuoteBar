import Foundation
import QuoteBarCore
import Testing
@testable import QuoteBar

@Test @MainActor func droppedOrderPersistsAndKeepsPinnedSymbol() {
    let suite = "QuoteBar.ReorderTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppModel(defaults: defaults)
    let first = SymbolID.szStock("300308")
    let second = SymbolID.shStock("600519")
    let otherGroup = SymbolID.hkStock("00700")
    model.watchlist = Watchlist(items: [first, second, otherGroup])
    model.pin(first)

    #expect(model.move(first, to: second))
    let restored = AppModel(defaults: defaults)
    #expect(restored.watchlist.items == [second, first, otherGroup])
    #expect(restored.pinnedSymbol == first)
    #expect(!model.move(first, to: otherGroup))
    #expect(WatchlistPersistence.load(from: defaults) == restored.watchlist)
}

@Test func darkPoolDisplayPriceUsesDollarPrefixWhileSignedChangeStaysNumeric() {
    let regular = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 494.81,
                        change: -37.38, changePercent: -7.02, source: .tencent)
    let darkInfo = DarkPoolInfo(code: "ZHONGJI-USDT-SWAP", name: "中际旭创（暗盘）", volume: 499040,
                                quotedAt: Date(), currency: "USDT", provider: "OKX", isUTC0Baseline: true)
    let dark = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 74.99,
                     change: -3.71, changePercent: -4.71, source: .okx, darkPool: darkInfo)
    let lowDark = Quote(symbol: .shStock("688825"), name: "长鑫科技", last: 5.914,
                        change: -0.082, changePercent: -1.37, source: .okx, darkPool: darkInfo)

    #expect(QuoteFormat.displayPrice(regular) == "494.81")
    #expect(QuoteFormat.displayPrice(dark) == "$74.99")
    #expect(QuoteFormat.displayPrice(lowDark) == "$5.914")
    #expect(QuoteFormat.signed(dark.change) == "-3.710")
}

import AppKit
import Foundation
import QuoteBarCore
import SwiftUI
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
    let darkInfo = DarkPoolInfo(code: "btc_btczhongjiusdt", name: "中际旭创（暗盘）", volume: 0,
                                quotedAt: Date(), currency: "USD", provider: "", isUTC0Baseline: true)
    let dark = Quote(symbol: .szStock("300308"), name: "中际旭创", last: 74.99,
                     change: -3.71, changePercent: -4.71, source: .sina, darkPool: darkInfo)
    let lowDark = Quote(symbol: .shStock("688825"), name: "长鑫科技", last: 5.914,
                        change: -0.082, changePercent: -1.37, source: .sina, darkPool: darkInfo)

    #expect(QuoteFormat.displayPrice(regular) == "494.81")
    #expect(QuoteFormat.displayPrice(dark) == "$74.99")
    #expect(QuoteFormat.displayPrice(lowDark) == "$5.914")
    #expect(QuoteFormat.signed(dark.change) == "-3.710")
}

@Test @MainActor func darkPoolRelativeCloseFormatsCleanlyAndKeepsPanelRowHeightStable() {
    let positive = DarkPoolRelativeChange(
        previousCloseLocal: 440.0,
        localCurrency: "CNY",
        previousCloseUSD: 66.0165,
        changeUSD: 1.5,
        changePercent: 2.272,
        fxRate: 6.665
    )
    let negative = DarkPoolRelativeChange(
        previousCloseLocal: 362.6,
        localCurrency: "HKD",
        previousCloseUSD: 46.2819,
        changeUSD: -0.6219,
        changePercent: -1.3437,
        fxRate: 7.8346
    )
    let nearZero = DarkPoolRelativeChange(
        previousCloseLocal: 100.0,
        localCurrency: "CNY",
        previousCloseUSD: 15.0,
        changeUSD: -0.0002,
        changePercent: -0.0013,
        fxRate: 6.6667
    )

    let usNegative = DarkPoolRelativeChange(
        previousCloseLocal: 138.81,
        localCurrency: "USD",
        previousCloseUSD: 138.81,
        changeUSD: -4.36,
        changePercent: -3.141,
        fxRate: 1.0
    )

    let ahAnchored = DarkPoolRelativeChange(
        previousCloseLocal: 510.0,
        localCurrency: "HKD",
        previousCloseUSD: 65.0892,
        changeUSD: 0.1308,
        changePercent: 0.201,
        fxRate: 7.8354,
        referenceSymbol: .hkStock("03308")
    )

    #expect(QuoteFormat.relativeCloseLabel(positive) == "较收盘 +2.27%")
    #expect(QuoteFormat.relativeCloseLabel(negative) == "较收盘 -1.34%")
    #expect(QuoteFormat.relativeCloseLabel(nearZero) == "较收盘 0.00%")
    #expect(QuoteFormat.relativeCloseLabel(usNegative) == "较收盘 -3.14%")
    #expect(QuoteFormat.relativeCloseLabel(ahAnchored) == "较港股 +0.20%")
    #expect(ahAnchored.summary.contains("暗盘锚定港股 03308"))
    #expect(!usNegative.summary.contains("汇率"))
    #expect(QuoteColorSign.of(changePercent: QuoteFormat.normalizedPercentValue(nearZero.changePercent)) == .flat)

    let suite = "QuoteBar.RelativeRowHeightTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppModel(defaults: defaults)
    let cn = SymbolID.szStock("300308")
    let hk = SymbolID.hkStock("02513")
    let us = SymbolID.usStock("NVDA")
    model.watchlist = Watchlist(items: [cn, hk, us])

    let baseInfo = DarkPoolInfo(code: "btc_btczhongjiusdt", name: "中际旭创（暗盘）", volume: 0,
                                quotedAt: Date(), currency: "USD", provider: "", isUTC0Baseline: true)
    model.quotes = [
        cn: Quote(symbol: cn, name: "中际旭创", last: 64.63, change: -3.50, changePercent: -5.14, source: .sina, darkPool: baseInfo),
        hk: Quote(symbol: hk, name: "智谱", last: 45.66, change: 0.90, changePercent: 2.02, source: .sina, darkPool: baseInfo),
        us: Quote(symbol: us, name: "英伟达", last: 134.45, change: 0.61, changePercent: 0.46, source: .sina, darkPool: baseInfo),
    ]
    let withoutRelHost = NSHostingView(rootView: WatchlistPanel(model: model))
    withoutRelHost.layoutSubtreeIfNeeded()
    let baseHeight = withoutRelHost.fittingSize.height

    var cnInfo = baseInfo
    cnInfo.relativeToPreviousClose = positive
    var hkInfo = baseInfo
    hkInfo.relativeToPreviousClose = negative
    var usInfo = baseInfo
    usInfo.relativeToPreviousClose = usNegative
    model.quotes = [
        cn: Quote(symbol: cn, name: "中际旭创", last: 64.63, change: -3.50, changePercent: -5.14, source: .sina, darkPool: cnInfo),
        hk: Quote(symbol: hk, name: "智谱", last: 45.66, change: 0.90, changePercent: 2.02, source: .sina, darkPool: hkInfo),
        us: Quote(symbol: us, name: "英伟达", last: 134.45, change: 0.61, changePercent: 0.46, source: .sina, darkPool: usInfo),
    ]
    let withRelHost = NSHostingView(rootView: WatchlistPanel(model: model))
    withRelHost.layoutSubtreeIfNeeded()
    #expect(abs(withRelHost.fittingSize.height - baseHeight) < 1)
}

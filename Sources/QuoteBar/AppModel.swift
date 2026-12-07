import AppKit
import Combine
import Foundation
import QuoteBarCore
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var watchlist: Watchlist
    @Published var quotes: [SymbolID: Quote] = [:]
    @Published var searchText = ""
    @Published var searchResults: [SearchHit] = []
    @Published var isSearching = false
    @Published var carouselIndex = 0
    @Published var pinnedSymbol: SymbolID?
    @Published var titleStyle: MenuBarTitleStyle
    @Published var lastError: String?
    @Published var panelScreenVisibleHeight: CGFloat?

    let service: QuoteService
    let defaults: UserDefaults
    let refreshSeconds: TimeInterval
    let carouselSeconds: TimeInterval

    private var searchTask: Task<Void, Never>?
    private var loopsStarted = false

    init(
        service: QuoteService = QuoteService(),
        defaults: UserDefaults = .standard,
        refreshSeconds: TimeInterval = RefreshPolicy.defaultSeconds,
        carouselSeconds: TimeInterval = 8
    ) {
        self.service = service
        self.defaults = defaults
        self.refreshSeconds = RefreshPolicy.clamp(refreshSeconds)
        self.carouselSeconds = carouselSeconds
        self.watchlist = WatchlistPersistence.load(from: defaults)
        self.pinnedSymbol = PinnedSymbolPersistence.load(from: defaults)
        self.titleStyle = MenuBarTitleStylePersistence.load(from: defaults)
    }

    var openCarouselItems: [SymbolID] {
        CarouselSelection.indices(from: watchlist.items)
    }

    var statusBarSymbol: SymbolID? {
        StatusBarSelection.symbol(
            pinned: pinnedSymbol,
            watchlist: watchlist.items,
            openIndices: openCarouselItems,
            carouselIndex: carouselIndex
        )
    }

    var carouselQuote: Quote? {
        statusBarSymbol.flatMap { quotes[$0] }
    }

    var showsPinnedMark: Bool {
        StatusBarSelection.isPinnedDisplay(pinned: pinnedSymbol, watchlist: watchlist.items)
    }

    var menuBarTitle: String? {
        carouselQuote.map { QuoteFormat.menuBarTitle($0, style: titleStyle) }
    }

    var isCompactTitle: Bool { titleStyle == .compact }

    func toggleCompactTitle() {
        titleStyle = titleStyle == .compact ? .full : .compact
        MenuBarTitleStylePersistence.save(titleStyle, to: defaults)
    }

    func updatePanelScreenVisibleHeight(_ height: CGFloat?) {
        guard let height, height.isFinite, height > 0 else { return }
        if let current = panelScreenVisibleHeight, abs(current - height) <= 0.5 {
            return
        }
        panelScreenVisibleHeight = height
    }

    func start() {
        guard !loopsStarted else { return }
        loopsStarted = true
        NSApplication.shared.setActivationPolicy(.accessory)
        Task { await refresh() }
        Task { await refreshLoop() }
        Task { await carouselLoop() }
        Task { await AppUpdater.check(interactive: false) }
    }

    func refresh() async {
        let items = watchlist.items
        let fetched = await service.quotes(for: items)
        quotes = fetched
        if fetched.isEmpty, !items.isEmpty {
            lastError = "行情暂时不可用"
        } else {
            lastError = nil
        }
    }

    func add(_ hit: SearchHit) {
        watchlist.add(hit.symbol)
        persist()
        searchTask?.cancel()
        searchText = ""
        searchResults = []
        isSearching = false
        Task { await refresh() }
    }

    func remove(_ symbol: SymbolID) {
        watchlist.remove(symbol)
        quotes[symbol] = nil
        if pinnedSymbol == symbol {
            unpin()
        }
        persist()
    }

    func move(in family: MarketFamily, from offsets: IndexSet, to destination: Int) {
        watchlist.move(in: family, from: offsets, to: destination)
        persist()
    }

    @discardableResult
    func move(_ symbol: SymbolID, to target: SymbolID) -> Bool {
        guard watchlist.move(symbol, to: target) else { return false }
        persist()
        return true
    }

    func pin(_ symbol: SymbolID) {
        pinnedSymbol = symbol
        persistPin()
    }

    func unpin() {
        pinnedSymbol = nil
        persistPin()
    }

    func updateSearch(_ text: String) {
        searchText = text
        searchTask?.cancel()
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchResults = []
            isSearching = false
            return
        }
        searchResults = searchResults.filter { SearchRanker.matches($0, query: query) }
        isSearching = true
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            let hits = await self?.service.search(query) ?? []
            guard !Task.isCancelled,
                  self?.searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            self?.searchResults = hits
            self?.isSearching = false
        }
    }

    private func persist() {
        WatchlistPersistence.save(watchlist, to: defaults)
    }

    private func persistPin() {
        PinnedSymbolPersistence.save(pinnedSymbol, to: defaults)
    }

    private func refreshLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: UInt64(refreshSeconds * 1_000_000_000))
            await refresh()
        }
    }

    private func carouselLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: UInt64(carouselSeconds * 1_000_000_000))
            let items = openCarouselItems
            guard StatusBarSelection.shouldAdvance(
                pinned: pinnedSymbol,
                watchlist: watchlist.items,
                openIndexCount: items.count
            ) else { continue }
            carouselIndex = (carouselIndex + 1) % items.count
        }
    }
}

enum QuoteFormat {
    static func price(_ value: Double) -> String {
        let magnitude = abs(value)
        if magnitude >= 1000 {
            return String(format: "%.2f", value)
        }
        if magnitude < 0.01 {
            return String(format: "%.6f", value)
        }
        if magnitude < 10 {
            return String(format: "%.3f", value)
        }
        return String(format: "%.2f", value)
    }

    static func displayPrice(_ quote: Quote) -> String {
        quote.darkPool == nil ? price(quote.last) : "$" + price(quote.last)
    }

    static func signed(_ value: Double) -> String {
        let prefix = value > 0 ? "+" : ""
        return prefix + price(value)
    }

    static func percent(_ value: Double) -> String {
        let prefix = value > 0 ? "+" : ""
        return prefix + String(format: "%.2f%%", value)
    }

    static func normalizedPercentValue(_ value: Double) -> Double {
        abs(value) < 0.005 ? 0 : value
    }

    static func relativeCloseLabel(_ relative: DarkPoolRelativeChange) -> String {
        "\(relative.inlinePrefix) \(percent(normalizedPercentValue(relative.changePercent)))"
    }

    static func menuBarTitle(_ quote: Quote, style: MenuBarTitleStyle = .full) -> String {
        MenuBarTitle.text(name: quote.shortDisplayName, changePercent: quote.changePercent, style: style,
                         isDarkPool: quote.darkPool != nil)
    }
}



import Foundation

extension QuoteService {
    func overlayDarkPool(on regular: [SymbolID: Quote], at date: Date) async -> [SymbolID: Quote] {
        let targets = regular.values.filter { SinaDarkPool.eligible($0.symbol, at: date) }
        guard !targets.isEmpty else { return regular }

        var result = regular
        let lookups = await fetchSinaLookups(for: targets, at: date)

        let codes = Set(targets.flatMap { (lookups[$0.symbol]?.candidates ?? []).map(\.code) }).sorted()
        guard !codes.isEmpty else { return result }

        var hkQuotes = regular.filter { $0.key.market == .hk }
        let missingHKCodes = Array(Set(targets.compactMap { quote -> String? in
            guard let lookup = lookups[quote.symbol], !lookup.candidates.isEmpty,
                  let hkSymbol = lookup.hkCounterpart, hkQuotes[hkSymbol] == nil else { return nil }
            return ProviderCodes.sinaListCode(hkSymbol, phase: .regular)
        })).sorted()

        let needsFX = targets.contains { $0.symbol.market != .us }
        var requestCodes = codes
        if needsFX {
            requestCodes.append(contentsOf: ["fx_susdcnh", "fx_susdhkd"])
        }
        requestCodes.append(contentsOf: missingHKCodes)

        var snapshots: [String: SinaDarkPoolSnapshot] = [:]
        var fxRates = SinaFXRates()
        for offset in stride(from: 0, to: requestCodes.count, by: 50) {
            let batch = Array(requestCodes[offset..<min(offset + 50, requestCodes.count)])
            do {
                let url = try url("https://hq.sinajs.cn/list=\(batch.joined(separator: ","))")
                let data = try await get(url, headers: ["Referer": "https://finance.sina.com.cn/"])
                guard let body = TextDecode.string(from: data, preferringGBK: true) else { continue }
                snapshots.merge(SinaDarkPool.parse(body)) { _, new in new }
                if needsFX {
                    fxRates.merge(SinaDarkPool.parseFXRates(body))
                }
                if !missingHKCodes.isEmpty {
                    for parsed in SinaQuoteParser.parse(body, at: date) where parsed.symbol.market == .hk {
                        hkQuotes[parsed.symbol] = parsed
                    }
                }
            } catch { continue }
        }

        var selected: [(quote: Quote, snapshot: SinaDarkPoolSnapshot, divisor: Double, hkCounterpart: SymbolID?, anchorQuote: Quote?)] = []
        for quote in targets {
            let lookup = lookups[quote.symbol]
            let hkCounterpart = lookup?.hkCounterpart
            let anchorQuote = hkCounterpart.flatMap { hkQuotes[$0] }
            let available: [(SinaDarkPoolSnapshot, Double)] = (lookup?.candidates ?? [])
                .compactMap { snapshots[$0.code] }
                .filter {
                    SinaDarkPool.matches(
                        name: $0.info.name,
                        code: $0.info.code,
                        quote: quote,
                        last: $0.last,
                        provider: $0.info.provider
                    )
                }
                .compactMap { SinaDarkPool.normalizeToUSD($0, for: quote, referenceQuote: anchorQuote, fx: fxRates, at: date) }
            if let bestSnapshot = SinaDarkPool.best(available.map(\.0), at: date),
               let matched = available.first(where: { $0.0.info.code == bestSnapshot.info.code }) {
                selected.append((quote, matched.0, matched.1, hkCounterpart, anchorQuote))
            }
        }

        let needBaseline = Array(Set(selected.compactMap { $0.snapshot.info.isUTC0Baseline ? nil : $0.snapshot.info.code })).sorted()
        var utc0Baselines: [String: Double] = [:]
        for offset in stride(from: 0, to: needBaseline.count, by: 4) {
            let batch = Array(needBaseline[offset..<min(offset + 4, needBaseline.count)])
            await withTaskGroup(of: (String, Double?).self) { group in
                for code in batch {
                    group.addTask { (code, await darkPoolUTC0Baseline(for: code, at: date)) }
                }
                for await (code, price) in group {
                    if let price { utc0Baselines[code] = price }
                }
            }
        }

        for entry in selected {
            var best = entry.snapshot
            if !best.info.isUTC0Baseline, let baseline = utc0Baselines[best.info.code], entry.divisor > 0 {
                best.previous = baseline / entry.divisor
                best.info.isUTC0Baseline = true
            }
            if entry.hkCounterpart != nil {
                // For A+H dual-listed stocks, the offshore dark pool anchors to the H-share;
                // never fall back to comparing against the A-share close if the HK quote failed to load.
                if let anchorQuote = entry.anchorQuote {
                    best.info.relativeToPreviousClose = SinaDarkPool.relativeToPreviousClose(
                        darkLastUSD: best.last,
                        for: entry.quote,
                        referenceQuote: anchorQuote,
                        fx: fxRates,
                        at: date
                    )
                }
            } else {
                best.info.relativeToPreviousClose = SinaDarkPool.relativeToPreviousClose(
                    darkLastUSD: best.last,
                    for: entry.quote,
                    fx: fxRates,
                    at: date
                )
            }
            result[entry.quote.symbol] = best.overlay(entry.quote)
        }
        return result
    }

    private func fetchSinaLookups(for targets: [Quote], at date: Date) async -> [SymbolID: SinaDarkPoolLookup] {
        var lookups: [SymbolID: SinaDarkPoolLookup] = [:]
        for offset in stride(from: 0, to: targets.count, by: 4) {
            let batch = Array(targets[offset..<min(offset + 4, targets.count)])
            await withTaskGroup(of: (SymbolID, SinaDarkPoolLookup).self) { group in
                for quote in batch {
                    group.addTask { (quote.symbol, await darkPoolLookup(for: quote, at: date)) }
                }
                for await (symbol, found) in group { lookups[symbol] = found }
            }
        }
        return lookups
    }

    func darkPoolLookup(for quote: Quote, at date: Date) async -> SinaDarkPoolLookup {
        let key = "\(quote.symbol.market.rawValue):\(quote.symbol.code):\(quote.name)"
        if let cached = await darkPoolCache.get(key, at: date) { return cached }
        let knownHKCandidates: [SinaDarkPoolCandidate] = quote.symbol.market == .hk
            ? SinaDarkPool.knownHKDarkPoolCodes(for: quote.symbol.code).map {
                SinaDarkPoolCandidate(code: $0, name: quote.name)
            }
            : []
        do {
            // US ticker searches find wrappers even when Tencent and Sina use different names;
            // HK queries strip board suffixes (-W/-SW/-WP/-S) so Sina suggest can match contracts like MINIMAXB.
            // A-share queries also include type 31 (HK) to detect A+H dual-listed counterparts in the same request.
            let query = SinaDarkPool.lookupQuery(for: quote)
            let type = (quote.symbol.market == .sh || quote.symbol.market == .sz) ? "71,31" : "71"
            let url = try urlWithQuery("https://suggest3.sinajs.cn/suggest/", query: [
                "type": type, "key": query, "name": "suggestdata",
            ])
            let data = try await get(url, headers: ["Referer": "https://finance.sina.com.cn/"])
            guard let body = TextDecode.string(from: data, preferringGBK: true),
                  body.contains("var suggestdata=") else { throw QuoteServiceError.decode }
            var found = SinaDarkPool.candidates(body, matching: quote)
            // Short US tickers (e.g. MU) can crowd out btc_btc<ticker>usdt from Sina's top-50 search hits.
            if !found.isEmpty, let usdtCode = SinaDarkPool.usdtProbeCode(for: quote.symbol),
               !found.contains(where: { $0.code.caseInsensitiveCompare(usdtCode) == .orderedSame }) {
                found.append(SinaDarkPoolCandidate(code: usdtCode, name: quote.name))
            }
            // Merge verified HK OKX DEX dark-pool abbreviations (e.g. TENCENTB/XIAOx/MINIMAXB).
            for known in knownHKCandidates
                where !found.contains(where: { $0.code.caseInsensitiveCompare(known.code) == .orderedSame }) {
                found.append(known)
            }
            let hkCounterpart = SinaDarkPool.hkCounterpart(body, matching: quote)
            let lookup = SinaDarkPoolLookup(candidates: found, hkCounterpart: hkCounterpart)
            await darkPoolCache.set(lookup, key: key, at: date)
            return lookup
        } catch {
            let fallback = SinaDarkPoolLookup(candidates: knownHKCandidates, hkCounterpart: nil)
            await darkPoolCache.set(fallback, key: key, at: date, failed: true)
            return fallback
        }
    }

    func darkPoolUTC0Baseline(for code: String, at date: Date) async -> Double? {
        let dayStart = SinaDarkPool.utcDayStart(for: date)
        let cacheKey = "\(code)|\(Int(dayStart.timeIntervalSince1970))"
        if let cached = await darkPoolCache.baseline(for: cacheKey, at: date) {
            return cached.price
        }
        let symbol = code.hasPrefix("btc_") ? String(code.dropFirst(4)) : code
        do {
            let url = try urlWithQuery(
                "https://quotes.sina.cn/fx/api/openapi.php/BtcService.getMinKline",
                items: [("symbol", symbol), ("scale", "60"), ("datalen", "36")]
            )
            let data = try await get(url, headers: ["Referer": "https://finance.sina.com.cn/"])
            guard let parsed = SinaDarkPool.parseUTC0Baseline(data, at: date) else {
                await darkPoolCache.setBaseline(nil, key: cacheKey, expiresAt: date.addingTimeInterval(60), at: date)
                return nil
            }
            let nextRollover = dayStart.addingTimeInterval(86_400)
            let expiresAt = (parsed.exact || date.timeIntervalSince(dayStart) >= 600)
                ? nextRollover
                : min(nextRollover, date.addingTimeInterval(60))
            await darkPoolCache.setBaseline(parsed.price, key: cacheKey, expiresAt: expiresAt, at: date)
            return parsed.price
        } catch {
            await darkPoolCache.setBaseline(nil, key: cacheKey, expiresAt: date.addingTimeInterval(60), at: date)
            return nil
        }
    }
}

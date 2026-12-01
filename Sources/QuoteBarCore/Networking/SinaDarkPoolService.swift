import Foundation

extension QuoteService {
    func overlayDarkPool(on regular: [SymbolID: Quote], at date: Date) async -> [SymbolID: Quote] {
        let targets = regular.values.filter { SinaDarkPool.eligible($0.symbol, at: date) }
        guard !targets.isEmpty else { return regular }

        var result = regular
        var sinaCandidatesBySymbol: [SymbolID: [SinaDarkPoolCandidate]] = [:]

        // 1. Primary: OKX native USDT equity perpetuals (instCategory=3 *-USDT-SWAP).
        let okxSlugs = await okxDarkPoolEquitySlugs(at: date)
        var targetOKXSlugs: [SymbolID: String] = [:]
        if !okxSlugs.isEmpty {
            var dynamicLookupTargets: [Quote] = []
            for quote in targets {
                if let slug = SinaDarkPool.okxSwapSlug(for: quote) {
                    if okxSlugs.contains(slug) {
                        targetOKXSlugs[quote.symbol] = slug
                    }
                } else if quote.symbol.market != .us {
                    dynamicLookupTargets.append(quote)
                }
            }
            if !dynamicLookupTargets.isEmpty {
                let discovered = await fetchSinaCandidates(for: dynamicLookupTargets, at: date)
                sinaCandidatesBySymbol.merge(discovered) { _, new in new }
                for quote in dynamicLookupTargets {
                    if let slug = (discovered[quote.symbol] ?? []).lazy.compactMap({ SinaDarkPool.usdtSlug(fromSinaCode: $0.code) }).first(where: { okxSlugs.contains($0) }) {
                        targetOKXSlugs[quote.symbol] = slug
                    }
                }
            }
            if !targetOKXSlugs.isEmpty {
                let okxSnapshots = await fetchOKXSwapDarkPoolTickers(allowedSlugs: Set(targetOKXSlugs.values), at: date)
                for quote in targets {
                    guard let slug = targetOKXSlugs[quote.symbol],
                          var snapshot = okxSnapshots[slug] else { continue }
                    snapshot.info.name = "\(quote.name)（暗盘）"
                    result[quote.symbol] = snapshot.overlay(quote)
                }
            }
        }

        // 2. Fallback: Sina dark pool (natively USD for US/OKX DEX, FX-unwound to USD for non-US feeds).
        let unresolved = targets.filter { result[$0.symbol]?.darkPool == nil }
        guard !unresolved.isEmpty else { return result }

        let needCandidateLookup = unresolved.filter { sinaCandidatesBySymbol[$0.symbol] == nil }
        if !needCandidateLookup.isEmpty {
            let discovered = await fetchSinaCandidates(for: needCandidateLookup, at: date)
            sinaCandidatesBySymbol.merge(discovered) { _, new in new }
        }

        let codes = Set(unresolved.flatMap { (sinaCandidatesBySymbol[$0.symbol] ?? []).map(\.code) }).sorted()
        guard !codes.isEmpty else { return result }

        let needsFX = unresolved.contains { $0.symbol.market != .us }
        var snapshots: [String: SinaDarkPoolSnapshot] = [:]
        var fxRates = SinaFXRates()
        let batchSize = needsFX ? 48 : 50
        for offset in stride(from: 0, to: codes.count, by: batchSize) {
            var batch = Array(codes[offset..<min(offset + batchSize, codes.count)])
            if offset == 0 && needsFX {
                batch.append(contentsOf: ["fx_susdcnh", "fx_susdhkd"])
            }
            do {
                let url = try url("https://hq.sinajs.cn/list=\(batch.joined(separator: ","))")
                let data = try await get(url, headers: ["Referer": "https://finance.sina.com.cn/"])
                guard let body = TextDecode.string(from: data, preferringGBK: true) else { continue }
                snapshots.merge(SinaDarkPool.parse(body)) { _, new in new }
                if offset == 0 && needsFX {
                    fxRates = SinaDarkPool.parseFXRates(body)
                }
            } catch { continue }
        }

        var selected: [(quote: Quote, snapshot: SinaDarkPoolSnapshot, divisor: Double)] = []
        for quote in unresolved {
            let available: [(SinaDarkPoolSnapshot, Double)] = (sinaCandidatesBySymbol[quote.symbol] ?? [])
                .compactMap { snapshots[$0.code] }
                .filter { SinaDarkPool.matches(name: $0.info.name, code: $0.info.code, quote: quote, last: $0.last) }
                .compactMap { SinaDarkPool.normalizeToUSD($0, for: quote, fx: fxRates) }
            if let bestSnapshot = SinaDarkPool.best(available.map(\.0), at: date),
               let matched = available.first(where: { $0.0.info.code == bestSnapshot.info.code }) {
                selected.append((quote, matched.0, matched.1))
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
            result[entry.quote.symbol] = best.overlay(entry.quote)
        }
        return result
    }

    private func fetchSinaCandidates(for targets: [Quote], at date: Date) async -> [SymbolID: [SinaDarkPoolCandidate]] {
        var candidates: [SymbolID: [SinaDarkPoolCandidate]] = [:]
        for offset in stride(from: 0, to: targets.count, by: 4) {
            let batch = Array(targets[offset..<min(offset + 4, targets.count)])
            await withTaskGroup(of: (SymbolID, [SinaDarkPoolCandidate]).self) { group in
                for quote in batch {
                    group.addTask { (quote.symbol, await darkPoolCandidates(for: quote, at: date)) }
                }
                for await (symbol, found) in group { candidates[symbol] = found }
            }
        }
        return candidates
    }

    func okxDarkPoolEquitySlugs(at date: Date) async -> Set<String> {
        if let cached = await darkPoolCache.okxSlugs(at: date) {
            return cached
        }
        do {
            let url = try urlWithQuery(
                "https://www.okx.com/api/v5/public/instruments",
                items: [("instType", "SWAP")]
            )
            let data = try await get(url, headers: [:])
            guard let slugs = SinaDarkPool.parseOKXEquitySwapSlugs(data), !slugs.isEmpty else {
                await darkPoolCache.setOKXSlugs([], at: date, failed: true)
                return []
            }
            await darkPoolCache.setOKXSlugs(slugs, at: date)
            return slugs
        } catch {
            await darkPoolCache.setOKXSlugs([], at: date, failed: true)
            return []
        }
    }

    func fetchOKXSwapDarkPoolTickers(allowedSlugs: Set<String>, at date: Date) async -> [String: SinaDarkPoolSnapshot] {
        guard !allowedSlugs.isEmpty else { return [:] }
        do {
            let url = try urlWithQuery(
                "https://www.okx.com/api/v5/market/tickers",
                items: [("instType", "SWAP")]
            )
            let data = try await get(url, headers: [:])
            return SinaDarkPool.parseOKXSwapTickers(data, allowedSlugs: allowedSlugs, at: date)
        } catch {
            return [:]
        }
    }

    func darkPoolCandidates(for quote: Quote, at date: Date) async -> [SinaDarkPoolCandidate] {
        let key = "\(quote.symbol.market.rawValue):\(quote.symbol.code):\(quote.name)"
        if let cached = await darkPoolCache.get(key, at: date) { return cached }
        do {
            // US ticker searches find wrappers even when Tencent and Sina use different names.
            let query = quote.symbol.market == .us ? quote.symbol.code : quote.name
            let url = try urlWithQuery("https://suggest3.sinajs.cn/suggest/", query: [
                "type": "71", "key": query, "name": "suggestdata",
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
            await darkPoolCache.set(found, key: key, at: date)
            return found
        } catch {
            await darkPoolCache.set([], key: key, at: date, failed: true)
            return []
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

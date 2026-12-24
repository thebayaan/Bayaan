import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func loadPage(script: MushafScript, rewayah: RewayahId, pageNumber: UInt16) throws -> PageLayout {
        let maxPage = script.totalPages
        guard (1...maxPage).contains(pageNumber) else {
            throw BayaanError.invalidPage(page: pageNumber, maxPage: maxPage)
        }
        let key = "\(script.rawValue):\(rewayah.rawValue):\(pageNumber)"
        return lock.withLock {
            activePageKey = key
            if let hit = cachedPages[key] {
                cacheHits += 1
                touchLRU(key)
                return hit
            }
            cacheMisses += 1
            let built = Self.buildSamplePage(script: script, rewayah: rewayah, pageNumber: pageNumber)
            insertLRU(key: key, layout: built)
            return built
        }
    }

    public func hitTestNormalized(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: UInt16,
        normalizedX: Float,
        normalizedY: Float
    ) throws -> WordHit? {
        guard (0.0...1.0).contains(normalizedX), (0.0...1.0).contains(normalizedY) else { return nil }
        let page = try loadPage(script: script, rewayah: rewayah, pageNumber: pageNumber)
        guard !page.lines.isEmpty else { return nil }
        let lineHeight = 1.0 / Float(page.lines.count)
        let lineIdx = min(page.lines.count - 1, max(0, Int(normalizedY / lineHeight)))
        let line = page.lines[lineIdx]
        guard !line.words.isEmpty else { return nil }
        let wordWidth = 1.0 / Float(line.words.count)
        let rtlPosition = 1.0 - normalizedX
        let wordIdx = min(line.words.count - 1, max(0, Int(rtlPosition / wordWidth)))
        let word = line.words[wordIdx]
        let rectX = 1.0 - Float(wordIdx + 1) * wordWidth
        let rectY = Float(lineIdx) * lineHeight
        return WordHit(
            wordId: word.id,
            verseKey: word.verseKey,
            position: word.position,
            lineNumber: line.lineNumber,
            isAyahEnd: word.isAyahEnd,
            rect: MushafRect(x: rectX, y: rectY, width: wordWidth, height: lineHeight)
        )
    }

    public func prefetchPages(script: MushafScript, rewayah: RewayahId, currentPage: UInt16) throws -> [UInt16] {
        let total = script.totalPages
        guard (1...total).contains(currentPage) else {
            throw BayaanError.invalidPage(page: currentPage, maxPage: total)
        }
        var window: [UInt16] = []
        if currentPage > 1 { window.append(currentPage - 1) }
        window.append(currentPage)
        if currentPage < total { window.append(currentPage + 1) }
        for page in window { _ = try loadPage(script: script, rewayah: rewayah, pageNumber: page) }
        lock.withLock { activePageKey = "\(script.rawValue):\(rewayah.rawValue):\(currentPage)" }
        return window
    }

    public func verseArabicText(rewayah: RewayahId, verseKey: VerseKey) throws -> String {
        let words = wbwForVerse(verseKey: verseKey, language: nil)
        return words.map(\.textUthmani).joined(separator: " ")
    }

    public func onMemoryPressure() -> UInt32 {
        lock.withLock {
            guard let active = activePageKey, let keep = cachedPages[active] else {
                let count = UInt32(cachedPages.count)
                cachedPages.removeAll()
                cacheOrder.removeAll()
                cacheEvictions += UInt64(count)
                return count
            }
            let evicted = UInt32(max(0, cachedPages.count - 1))
            cachedPages = [active: keep]
            cacheOrder = [active]
            cacheEvictions += UInt64(evicted)
            return evicted
        }
    }

    public func cacheStats() -> MushafCacheStats {
        lock.withLock {
            MushafCacheStats(
                hits: cacheHits,
                misses: cacheMisses,
                evictions: cacheEvictions,
                livePages: UInt32(cachedPages.count),
                capacity: UInt32(maxCachedPages),
                estimatedBytes: UInt64(cachedPages.count * 48_000)
            )
        }
    }

    private func touchLRU(_ key: String) {
        if let idx = cacheOrder.firstIndex(of: key) { cacheOrder.remove(at: idx) }
        cacheOrder.append(key)
    }

    private func insertLRU(key: String, layout: PageLayout) {
        cachedPages[key] = layout
        touchLRU(key)
        while cacheOrder.count > maxCachedPages {
            let oldest = cacheOrder.removeFirst()
            if oldest != activePageKey {
                cachedPages.removeValue(forKey: oldest)
                cacheEvictions += 1
            } else if !cacheOrder.isEmpty {
                let second = cacheOrder.removeFirst()
                cachedPages.removeValue(forKey: second)
                cacheOrder.append(oldest)
                cacheEvictions += 1
            }
        }
    }
}
#endif

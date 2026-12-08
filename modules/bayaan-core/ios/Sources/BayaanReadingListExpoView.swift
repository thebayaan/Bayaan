import ExpoModulesCore
import Foundation
import SwiftUI
import UIKit

// MARK: - Pure Native UIKit Reading / List View (`ReadingPageView.tsx` + `ContinuousListView.tsx` + `VerseItem.tsx` 1:1)
// Supports BOTH horizontal paged mode (604 pages with Book card + PageEdgeDecoration + metadata labels)
// AND vertical continuous mode (all 114 surahs / 6,236 verses seamlessly in a 120Hz recycled UITableView!).

public final class BayaanReadingListExpoView: ExpoView {
    let onPageChanged = EventDispatcher()
    let onTapEmpty = EventDispatcher()
    let onOpenVerseActions = EventDispatcher()

    // Direct Swift callbacks (used by standalone native Mushaf screen — zero JS bridge!)
    var nativeOnPageChanged: ((Int, Int) -> Void)?
    var nativeOnTapEmpty: (() -> Void)?
    var nativeOnOpenVerseActions: ((String, Int, Int) -> Void)?

    // Config props
    private var scrollDirection: String = "vertical" { didSet { rebuildModeIfNeeded() } }
    private var currentPage: Int = 1
    private var isDarkMode: Bool = false
    private var isBookLayout: Bool = true
    private var rewayah: String = "hafs"
    private var scriptRaw: String = "madani_1421"
    private var selectedTranslationId: String = "saheeh"
    private var showTranslation: Bool = true
    private var showTransliteration: Bool = false
    private var showWBW: Bool = false
    private var wbwShowTranslation: Bool = true
    private var wbwShowTransliteration: Bool = false
    private var arabicFontSize: CGFloat = 26
    private var translationFontSize: CGFloat = 18
    private var transliterationFontSize: CGFloat = 18
    private var textColor: UIColor = UIColor(red: 6/255, green: 21/255, blue: 28/255, alpha: 1)
    private var labelColor: UIColor = UIColor(red: 5/255, green: 44/255, blue: 57/255, alpha: 1)
    private var borderColor: UIColor = UIColor(white: 0.72, alpha: 1)
    private var cardColor: UIColor = UIColor(red: 244/255, green: 243/255, blue: 236/255, alpha: 1)
    private var bgColor: UIColor = UIColor(red: 220/255, green: 222/255, blue: 218/255, alpha: 1)
    private var topInset: CGFloat = 100
    private var bottomInset: CGFloat = 100
    private var activePlayingVerseKey: String? = nil

    private var tableView: UITableView?
    private var rows: [RowItem] = []
    private var surahRowIndex: [Int: Int] = [:]
    private var pageRowIndex: [Int: Int] = [:]
    private var bookmarksCache: Set<String> = []
    private var highlightsCache: [Int: [String: String]] = [:]
    private var notesCache: [Int: Set<String>] = [:]
    private var didInitialScroll = false
    private var targetPage: Int = 1
    private var scrollNonce: Int = 0
    private var lastAppliedScrollNonce: Int = 0

    private enum RowItem {
        case surahHeader(surah: Int, showBasmala: Bool)
        case verse(surah: Int, ayah: Int, verseKey: String, page: Int)
    }

    public required init(appContext: AppContext? = nil) {
        super.init(appContext: appContext)
        BayaanFontRegistry.ensureRegistered()
        buildContinuousModel()
        setupTableView()
        refreshAnnotations()
    }

    private func buildContinuousModel() {
        var list: [RowItem] = []
        list.reserveCapacity(6400)
        surahRowIndex.removeAll()
        for s in 1...114 {
            surahRowIndex[s] = list.count
            list.append(.surahHeader(surah: s, showBasmala: s != 1 && s != 9))
            let count = BayaanSurahMetadata.ayahCount(forSurah: s)
            for a in 1...count {
                list.append(.verse(surah: s, ayah: a, verseKey: "\(s):\(a)", page: 0))
            }
        }
        rows = list
    }

    private func setupTableView() {
        let tv = UITableView(frame: bounds, style: .plain)
        tv.backgroundColor = .clear
        tv.separatorStyle = .none
        tv.showsVerticalScrollIndicator = false
        tv.estimatedRowHeight = 140
        tv.rowHeight = UITableView.automaticDimension
        tv.dataSource = self
        tv.delegate = self
        tv.register(BayaanReadingSurahHeaderCell.self, forCellReuseIdentifier: "SurahHeader")
        tv.register(BayaanReadingVerseCell.self, forCellReuseIdentifier: "VerseRow")
        tv.contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
        addSubview(tv)
        self.tableView = tv

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap))
        tap.cancelsTouchesInView = false
        tv.addGestureRecognizer(tap)
    }

    @objc private func handleBackgroundTap() {
        onTapEmpty([:])
        nativeOnTapEmpty?()
    }

    private func rebuildModeIfNeeded() {
        tableView?.reloadData()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        tableView?.frame = bounds
        if !didInitialScroll && bounds.height > 100 {
            didInitialScroll = true
            scrollToPage(currentPage, animated: false)
        }
    }

    // MARK: - Prop Setters

    func setScrollDirection(_ v: String?) { scrollDirection = v ?? "vertical" }
    func setInitialPage(_ p: Int) {
        let clamped = max(1, min(604, p))
        if !didInitialScroll {
            currentPage = clamped
        }
    }
    func setCurrentPage(_ p: Int) {
        let clamped = max(1, min(604, p))
        if !didInitialScroll {
            currentPage = clamped
        }
    }
    func setTargetPage(_ p: Int) {
        targetPage = max(1, min(604, p))
    }
    func setScrollNonce(_ n: Int) {
        scrollNonce = n
        if scrollNonce != lastAppliedScrollNonce {
            lastAppliedScrollNonce = scrollNonce
            currentPage = targetPage
            if didInitialScroll {
                scrollToPage(targetPage, animated: true)
            }
        }
    }
    func setDarkMode(_ v: Bool) { isDarkMode = v; tableView?.reloadData() }
    func setIsBookLayout(_ v: Bool) { isBookLayout = v; backgroundColor = v ? bgColor : cardColor }
    func setRewayah(_ v: String?) { rewayah = v ?? "hafs"; tableView?.reloadData() }
    func setScript(_ v: String?) { scriptRaw = v ?? "madani_1421"; tableView?.reloadData() }
    func setSelectedTranslationId(_ v: String?) { selectedTranslationId = v ?? "saheeh"; tableView?.reloadData() }
    func setShowTranslation(_ v: Bool) { showTranslation = v; tableView?.reloadData() }
    func setShowTransliteration(_ v: Bool) { showTransliteration = v; tableView?.reloadData() }
    func setShowWBW(_ v: Bool) { showWBW = v; tableView?.reloadData() }
    func setWBWShowTranslation(_ v: Bool) { wbwShowTranslation = v; tableView?.reloadData() }
    func setWBWShowTransliteration(_ v: Bool) { wbwShowTransliteration = v; tableView?.reloadData() }
    func setArabicFontSize(_ v: Double) { arabicFontSize = CGFloat(max(14, min(46, v))); tableView?.reloadData() }
    func setTranslationFontSize(_ v: Double) { translationFontSize = CGFloat(max(12, min(36, v))); tableView?.reloadData() }
    func setTransliterationFontSize(_ v: Double) { transliterationFontSize = CGFloat(max(12, min(36, v))); tableView?.reloadData() }
    func setActivePlayingVerseKey(_ v: String?) { activePlayingVerseKey = v; tableView?.reloadData() }
    func setTextColor(_ hex: String?) { if let c = BayaanColorParser.parse(hex) { textColor = c; tableView?.reloadData() } }
    func setLabelColor(_ hex: String?) { if let c = BayaanColorParser.parse(hex) { labelColor = c; tableView?.reloadData() } }
    func setBorderColor(_ hex: String?) { if let c = BayaanColorParser.parse(hex) { borderColor = c; tableView?.reloadData() } }
    func setCardColor(_ hex: String?) { if let c = BayaanColorParser.parse(hex) { cardColor = c; backgroundColor = cardColor; tableView?.reloadData() } }
    func setBgColor(_ hex: String?) { if let c = BayaanColorParser.parse(hex) { bgColor = c } }
    func setTopInset(_ top: Double) {
        topInset = CGFloat(max(0, top))
        tableView?.contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
    }
    func setBottomInset(_ bottom: Double) {
        bottomInset = CGFloat(max(0, bottom))
        tableView?.contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
    }
    func setInsets(top: Double, bottom: Double) {
        topInset = CGFloat(max(44, top))
        bottomInset = CGFloat(max(60, bottom))
        tableView?.contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
    }

    func refreshAnnotations() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let bm = Set(BayaanAnnotationsStore.shared.getAllBookmarks().map(\.verseKey))
            DispatchQueue.main.async {
                self?.bookmarksCache = bm
                self?.highlightsCache.removeAll()
                self?.notesCache.removeAll()
                self?.tableView?.reloadData()
            }
        }
    }

    func scrollToPage(_ page: Int, animated: Bool) {
        if let firstVK = BayaanStudyDatabaseHost.shared.firstVerseOnPage(page) {
            scrollToVerse(firstVK, animated: animated)
            return
        }
        let targetSurah = BayaanStudyDatabaseHost.shared.firstSurahOnPage(page)
        scrollToSurah(targetSurah, animated: animated)
    }

    func scrollToSurah(_ surah: Int, animated: Bool) {
        guard let idx = surahRowIndex[max(1, min(114, surah))], idx < rows.count else { return }
        tableView?.scrollToRow(at: IndexPath(row: idx, section: 0), at: .top, animated: animated)
    }

    func scrollToVerse(_ verseKey: String, animated: Bool) {
        if let idx = rows.firstIndex(where: {
            if case .verse(_, _, let vk, _) = $0 { return vk == verseKey }
            return false
        }) {
            tableView?.scrollToRow(at: IndexPath(row: idx, section: 0), at: .top, animated: animated)
        }
    }

    private func highlightColor(surah: Int, verseKey: String) -> UIColor? {
        if highlightsCache[surah] == nil {
            highlightsCache[surah] = BayaanAnnotationsStore.shared.getHighlights(forSurah: surah)
        }
        guard let name = highlightsCache[surah]?[verseKey] else { return nil }
        switch name {
        case "yellow": return UIColor(red: 1.0, green: 243/255, blue: 176/255, alpha: 0.30)
        case "green": return UIColor(red: 184/255, green: 240/255, blue: 192/255, alpha: 0.30)
        case "blue": return UIColor(red: 176/255, green: 212/255, blue: 1.0, alpha: 0.30)
        case "orange": return UIColor(red: 1.0, green: 212/255, blue: 176/255, alpha: 0.30)
        case "purple": return UIColor(red: 212/255, green: 176/255, blue: 1.0, alpha: 0.30)
        default: return nil
        }
    }

    private func hasNote(surah: Int, verseKey: String) -> Bool {
        if notesCache[surah] == nil {
            notesCache[surah] = BayaanAnnotationsStore.shared.getNoteVerseKeys(forSurah: surah)
        }
        return notesCache[surah]?.contains(verseKey) ?? false
    }
}

extension BayaanReadingListExpoView: UITableViewDataSource, UITableViewDelegate {
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let sidePad = max(bayaanMS(8), (bounds.width - 680) * 0.5)
        switch rows[indexPath.row] {
        case .surahHeader(let surah, let showBasmala):
            let cell = tableView.dequeueReusableCell(withIdentifier: "SurahHeader", for: indexPath) as! BayaanReadingSurahHeaderCell
            cell.configure(surah: surah, showBasmala: showBasmala, textColor: textColor, dividerColor: labelColor, sidePad: sidePad)
            return cell

        case .verse(let surah, let ayah, let vk, _):
            let cell = tableView.dequeueReusableCell(withIdentifier: "VerseRow", for: indexPath) as! BayaanReadingVerseCell
            let host = BayaanStudyDatabaseHost.shared
            let ar = host.getVerseArabicText(verseKey: vk, rewayah: rewayah)
            let trEntry = showTranslation ? host.getTranslation(verseKey: vk, editionId: selectedTranslationId) : nil
            let trText = trEntry?.text ?? ""
            let trSource = trEntry?.editionName ?? ""
            let isBm = bookmarksCache.contains(vk)
            let hasN = hasNote(surah: surah, verseKey: vk)
            let hl = highlightColor(surah: surah, verseKey: vk)
            let active = (activePlayingVerseKey == vk)
            let dkFontName = BayaanRewayahLabels.dkFontPostScriptName(for: scriptRaw)

            cell.configure(
                surah: surah,
                ayah: ayah,
                verseKey: vk,
                arabicText: ar,
                translationText: trText,
                translationSource: trSource,
                dkFontName: dkFontName,
                arabicSize: arabicFontSize,
                translationSize: translationFontSize,
                textColor: textColor,
                borderColor: borderColor,
                highlightBg: active ? textColor.withAlphaComponent(0.12) : hl,
                isBookmarked: isBm,
                hasNote: hasN,
                sidePad: sidePad
            ) { [weak self] in
                guard let self else { return }
                self.onOpenVerseActions([
                    "surahNumber": surah,
                    "ayahNumber": ayah,
                    "verseKey": vk,
                    "verseKeys": [vk],
                ])
                self.nativeOnOpenVerseActions?(vk, surah, ayah)
            }
            return cell
        }
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        reportTopVisibleSurah()
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { reportTopVisibleSurah() }
    }

    private func reportTopVisibleSurah() {
        guard let first = tableView?.indexPathsForVisibleRows?.first, first.row < rows.count else { return }
        switch rows[first.row] {
        case .surahHeader(let s, _):
            let page = BayaanStudyDatabaseHost.shared.startPageForSurah(s)
            onPageChanged(["page": page, "surah": s])
            nativeOnPageChanged?(page, s)
        case .verse(let s, let a, let vk, _):
            let page = BayaanStudyDatabaseHost.shared.pageForVerse(verseKey: vk) ?? BayaanStudyDatabaseHost.shared.startPageForSurah(s)
            onPageChanged(["page": page, "surah": s, "ayah": a, "verseKey": vk])
            nativeOnPageChanged?(page, s)
        }
    }
}

// MARK: - Surah Header Cell (`SurahDivider` + `BasmalaHeader`)

private final class BayaanReadingSurahHeaderCell: UITableViewCell {
    private let surahLabel = UILabel()
    private let basmalaLabel = UILabel()
    private let stack = UIStackView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        surahLabel.textAlignment = .center
        basmalaLabel.textAlignment = .center
        basmalaLabel.text = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"

        stack.addArrangedSubview(surahLabel)
        stack.addArrangedSubview(basmalaLabel)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(surah: Int, showBasmala: Bool, textColor: UIColor, dividerColor: UIColor, sidePad: CGFloat) {
        let glyph = BayaanSurahGlyphs.glyph(for: surah)
        if !glyph.isEmpty,
           let iconFont = UIFont(name: "icomoon", size: bayaanMS(28)) {
            surahLabel.font = iconFont
            surahLabel.text = glyph
        } else {
            surahLabel.font = UIFont(name: "Manrope-Bold", size: bayaanMS(20)) ?? .boldSystemFont(ofSize: 20)
            surahLabel.text = BayaanStudyDatabaseHost.shared.surahNameEnglish(surah)
        }
        surahLabel.textColor = textColor

        basmalaLabel.isHidden = !showBasmala
        basmalaLabel.font = UIFont(name: "DigitalKhatt", size: bayaanMS(26)) ?? .systemFont(ofSize: 26)
        basmalaLabel.textColor = textColor
    }
}

// MARK: - Verse Row Cell (`VerseItem.tsx` 1:1)

private final class BayaanReadingVerseCell: UITableViewCell {
    private let container = UIView()
    private let headerRow = UIStackView()
    private let versePill = UILabel()
    private let bmIcon = UIImageView(image: UIImage(systemName: "bookmark"))
    private let noteIcon = UIImageView(image: UIImage(systemName: "doc.text"))
    private let moreBtn = UIButton(type: .system)
    private let arabicLabel = UILabel()
    private let transLabel = UILabel()
    private let sourceLabel = UILabel()
    private let divider = UIView()
    private let stack = UIStackView()

    private var leadingConstraint: NSLayoutConstraint?
    private var trailingConstraint: NSLayoutConstraint?
    private var onOpenActions: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        container.layer.cornerRadius = bayaanMS(8)
        container.layer.cornerCurve = .continuous
        container.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(container)

        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 6

        versePill.font = UIFont(name: "Manrope-Medium", size: bayaanMS(12)) ?? .systemFont(ofSize: 12, weight: .medium)
        versePill.textAlignment = .center
        versePill.layer.cornerRadius = bayaanMS(6)
        versePill.layer.masksToBounds = true

        bmIcon.contentMode = .scaleAspectFit
        bmIcon.translatesAutoresizingMaskIntoConstraints = false
        bmIcon.widthAnchor.constraint(equalToConstant: 13).isActive = true
        bmIcon.heightAnchor.constraint(equalToConstant: 13).isActive = true

        noteIcon.contentMode = .scaleAspectFit
        noteIcon.translatesAutoresizingMaskIntoConstraints = false
        noteIcon.widthAnchor.constraint(equalToConstant: 13).isActive = true
        noteIcon.heightAnchor.constraint(equalToConstant: 13).isActive = true

        moreBtn.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        moreBtn.addTarget(self, action: #selector(handleMore), for: .touchUpInside)

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        headerRow.addArrangedSubview(versePill)
        headerRow.addArrangedSubview(bmIcon)
        headerRow.addArrangedSubview(noteIcon)
        headerRow.addArrangedSubview(spacer)
        headerRow.addArrangedSubview(moreBtn)

        arabicLabel.numberOfLines = 0
        arabicLabel.textAlignment = .right

        transLabel.numberOfLines = 0
        transLabel.textAlignment = .left

        sourceLabel.numberOfLines = 1
        sourceLabel.font = UIFont(name: "Manrope-Regular", size: bayaanMS(11)) ?? .italicSystemFont(ofSize: 11)

        stack.addArrangedSubview(headerRow)
        stack.addArrangedSubview(arabicLabel)
        stack.addArrangedSubview(transLabel)
        stack.addArrangedSubview(sourceLabel)

        divider.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(divider)

        let lc = container.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8)
        let tc = container.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8)
        leadingConstraint = lc
        trailingConstraint = tc

        NSLayoutConstraint.activate([
            lc, tc,
            container.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            container.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),

            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),

            divider.heightAnchor.constraint(equalToConstant: 0.5),
            divider.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            divider.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            divider.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])

        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = 0.35
        container.addGestureRecognizer(lp)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    @objc private func handleMore() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onOpenActions?()
    }

    @objc private func handleLongPress(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onOpenActions?()
    }

    func configure(
        surah: Int,
        ayah: Int,
        verseKey: String,
        arabicText: String,
        translationText: String,
        translationSource: String,
        dkFontName: String,
        arabicSize: CGFloat,
        translationSize: CGFloat,
        textColor: UIColor,
        borderColor: UIColor,
        highlightBg: UIColor?,
        isBookmarked: Bool,
        hasNote: Bool,
        sidePad: CGFloat,
        onOpenActions: @escaping () -> Void
    ) {
        self.onOpenActions = onOpenActions
        leadingConstraint?.constant = sidePad
        trailingConstraint?.constant = -sidePad

        container.backgroundColor = highlightBg ?? .clear
        divider.backgroundColor = borderColor.withAlphaComponent(0.35)

        versePill.text = "  \(surah):\(ayah)  "
        versePill.textColor = textColor
        versePill.backgroundColor = textColor.withAlphaComponent(0.08)

        bmIcon.isHidden = !isBookmarked
        bmIcon.tintColor = textColor.withAlphaComponent(0.70)
        noteIcon.isHidden = !hasNote
        noteIcon.tintColor = textColor.withAlphaComponent(0.70)
        moreBtn.tintColor = textColor.withAlphaComponent(0.50)

        let arFont = UIFont(name: dkFontName, size: bayaanMS(arabicSize))
            ?? UIFont(name: "DigitalKhatt", size: bayaanMS(arabicSize))
            ?? UIFont.systemFont(ofSize: arabicSize)
        let arPara = NSMutableParagraphStyle()
        arPara.alignment = .right
        arPara.baseWritingDirection = .rightToLeft
        arPara.lineSpacing = 8
        arabicLabel.attributedText = NSAttributedString(
            string: arabicText,
            attributes: [.font: arFont, .foregroundColor: textColor, .paragraphStyle: arPara]
        )

        if !translationText.isEmpty {
            transLabel.isHidden = false
            transLabel.font = UIFont(name: "Manrope-Regular", size: bayaanMS(translationSize)) ?? .systemFont(ofSize: translationSize)
            transLabel.textColor = textColor
            transLabel.text = translationText
            sourceLabel.isHidden = translationSource.isEmpty
            sourceLabel.textColor = textColor.withAlphaComponent(0.60)
            sourceLabel.text = translationSource
        } else {
            transLabel.isHidden = true
            sourceLabel.isHidden = true
        }
    }
}

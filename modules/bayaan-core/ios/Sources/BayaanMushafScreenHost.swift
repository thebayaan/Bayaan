import Combine
import CoreGraphics
import Foundation
import SwiftUI
import UIKit

// MARK: - Standalone Zero-RN Native Mushaf Mini-App Host
// Presents a completely self-contained native UIKit + SwiftUI + Rust Mushaf experience
// (`UINavigationController` with iOS 26 Liquid Glass navigation bar + bottom toolbar).
// Zero React Native UI, zero Expo props bridge, zero JS round-trips while reading.

@MainActor
final class BayaanMushafScreenHost: NSObject {
    static let shared = BayaanMushafScreenHost()

    /// Fired ONCE when the user taps Back to leave the standalone Mushaf screen.
    var onClosed: (([String: Any]) -> Void)?

    private weak var presentedNavController: UINavigationController?
    private weak var mushafVC: BayaanMushafViewController?

    var isPresented: Bool {
        presentedNavController?.presentingViewController != nil
    }

    private override init() {
        super.init()
    }

    func present(raw: [String: Any]) {
        BayaanFontRegistry.ensureRegistered()
        guard let presenter = Self.topNonMushafPresenter() else { return }

        let isSystemDark = presenter.traitCollection.userInterfaceStyle == .dark
        let store = BayaanMushafNativeStore.shared
        store.applyLaunchPayload(raw, systemIsDark: isSystemDark)

        if let existingVC = mushafVC, presentedNavController?.presentingViewController != nil {
            existingVC.jumpToPage(store.currentPage, animated: false)
            existingVC.syncAllUI(rebuildMode: true)
            if (raw["playerOptions"] as? Bool) == true {
                existingVC.openPlayerOptions()
            }
            return
        }

        let vc = BayaanMushafViewController(
            store: store,
            openPlayerOptionsOnAppear: (raw["playerOptions"] as? Bool) == true,
            onRequestClose: { [weak self] lastPage, lastSurahId in
                self?.dismissInternal(lastPage: lastPage, lastSurahId: lastSurahId)
            }
        )
        let nav = BayaanMushafNavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        nav.modalTransitionStyle = .crossDissolve
        nav.isToolbarHidden = false

        self.mushafVC = vc
        self.presentedNavController = nav

        // Native iOS push-like slide transition from right so entering Mushaf feels seamless
        if let window = presenter.view.window {
            let transition = CATransition()
            transition.duration = 0.28
            transition.type = .push
            transition.subtype = .fromRight
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.layer.add(transition, forKey: kCATransition)
        }
        presenter.present(nav, animated: false)
    }

    func dismiss() {
        let store = BayaanMushafNativeStore.shared
        dismissInternal(lastPage: store.currentPage, lastSurahId: store.currentSurahId)
    }

    private func dismissInternal(lastPage: Int, lastSurahId: Int) {
        guard let nav = presentedNavController else { return }
        mushafVC?.teardownNativeHostHooks()
        presentedNavController = nil
        mushafVC = nil

        if let window = nav.view.window {
            let transition = CATransition()
            transition.duration = 0.24
            transition.type = .push
            transition.subtype = .fromLeft
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.layer.add(transition, forKey: kCATransition)
        }
        nav.dismiss(animated: false) { [weak self] in
            self?.onClosed?([
                "lastPage": lastPage,
                "lastSurahId": lastSurahId,
            ])
        }
    }

    private static func topNonMushafPresenter() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first
        var top = window?.rootViewController
        while let next = top?.presentedViewController {
            if next is BayaanMushafNavigationController { break }
            top = next
        }
        return top
    }
}

// MARK: - Orientation & Status Bar Aware Navigation Controller

private final class BayaanMushafNavigationController: UINavigationController {
    override var prefersStatusBarHidden: Bool {
        topViewController?.prefersStatusBarHidden ?? false
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        topViewController?.preferredStatusBarStyle ?? .default
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .allButUpsideDown
    }
}

// MARK: - Native Center Title Pill (1:1 Match to `main.tsx` Glass Title Pill)

private final class BayaanMushafTitlePillButton: UIControl {
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let tintOverlay = UIView()
    private let surahLabel = UILabel()
    private let chevronView = UIImageView()
    private let metaLabel = UILabel()
    private let topRow = UIStackView()
    private let vStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = 15
        layer.cornerCurve = .continuous

        blurView.isUserInteractionEnabled = false
        addSubview(blurView)

        tintOverlay.isUserInteractionEnabled = false
        addSubview(tintOverlay)

        surahLabel.font = UIFont(name: "Manrope-SemiBold", size: 16) ?? .systemFont(ofSize: 16, weight: .semibold)
        surahLabel.lineBreakMode = .byTruncatingTail
        surahLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let chevronCfg = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        chevronView.image = UIImage(systemName: "chevron.down", withConfiguration: chevronCfg)
        chevronView.contentMode = .scaleAspectFit
        chevronView.setContentCompressionResistancePriority(.required, for: .horizontal)

        topRow.axis = .horizontal
        topRow.alignment = .center
        topRow.spacing = 4
        topRow.isUserInteractionEnabled = false
        topRow.addArrangedSubview(surahLabel)
        topRow.addArrangedSubview(chevronView)

        metaLabel.font = UIFont(name: "Manrope-Regular", size: 11.5) ?? .systemFont(ofSize: 11.5, weight: .regular)
        metaLabel.textAlignment = .center
        metaLabel.lineBreakMode = .byTruncatingTail

        vStack.axis = .vertical
        vStack.alignment = .center
        vStack.spacing = 1
        vStack.isUserInteractionEnabled = false
        vStack.translatesAutoresizingMaskIntoConstraints = false
        vStack.addArrangedSubview(topRow)
        vStack.addArrangedSubview(metaLabel)
        addSubview(vStack)

        NSLayoutConstraint.activate([
            vStack.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            vStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            vStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            vStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            widthAnchor.constraint(lessThanOrEqualToConstant: 230),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        blurView.frame = bounds
        tintOverlay.frame = bounds
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.12) {
                self.alpha = self.isHighlighted ? 0.72 : 1.0
            }
        }
    }

    func configure(
        surahName: String,
        subtitle: String,
        isDarkMode: Bool,
        textColor: UIColor,
        secondaryColor: UIColor,
        cardTint: UIColor
    ) {
        surahLabel.text = surahName
        surahLabel.textColor = textColor
        chevronView.tintColor = secondaryColor
        metaLabel.text = subtitle
        metaLabel.textColor = secondaryColor
        blurView.effect = UIBlurEffect(style: isDarkMode ? .systemChromeMaterialDark : .systemThinMaterialLight)
        tintOverlay.backgroundColor = cardTint.withAlphaComponent(isDarkMode ? 0.35 : 0.38)
        layer.borderWidth = 0
        invalidateIntrinsicContentSize()
    }
}

// MARK: - Native QCF 1440 Pager View (100% Rust `qcf_get_page` + `patch_qcf_font_variant` + `layout_qcf_page`)

private final class BayaanQCFPagerCell: UICollectionViewCell {
    static let reuseId = "BayaanQCFPagerCell"

    let canvasView = BayaanQCFCanvasView()
    private let cardBackdrop = UIView()
    private let surahLabel = UILabel()
    private let juzLabel = UILabel()
    private let pageNumLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = true
        contentView.addSubview(cardBackdrop)
        contentView.addSubview(canvasView)

        let font = UIFont(name: "Manrope-Regular", size: 12) ?? .systemFont(ofSize: 12)
        for lbl in [surahLabel, juzLabel, pageNumLabel] {
            lbl.font = font
            lbl.isUserInteractionEnabled = false
            contentView.addSubview(lbl)
        }
        surahLabel.textAlignment = .left
        juzLabel.textAlignment = .right
        pageNumLabel.textAlignment = .center
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(
        page: Int,
        metrics: BayaanMushafLayoutMetrics,
        safeAreaTop: CGFloat,
        isBookLayout: Bool,
        isDarkMode: Bool,
        tajweedEnabled: Bool,
        arabicWeight: String,
        textColor: UIColor,
        labelColor: UIColor,
        cardColor: UIColor,
        bgColor: UIColor,
        selectedVerseKeys: Set<String>,
        activePlayingVerseKey: String?,
        highlightsByVerse: [String: UIColor],
        surahText: String,
        juzText: String,
        onTapEmpty: @escaping () -> Void,
        onLongPressVerse: @escaping (Int, Int, Int) -> Void
    ) {
        contentView.backgroundColor = isBookLayout ? bgColor : cardColor
        let pageW = metrics.pageWidth
        let offsetX = metrics.pageOffsetX
        let h = contentView.bounds.height

        if isBookLayout {
            cardBackdrop.isHidden = false
            cardBackdrop.backgroundColor = cardColor
            cardBackdrop.layer.cornerRadius = 40
            cardBackdrop.layer.cornerCurve = .continuous
            let inset: CGFloat = 4
            let isRight = (page % 2) == 1
            cardBackdrop.frame = CGRect(
                x: offsetX + (isRight ? 0 : inset),
                y: safeAreaTop,
                width: max(0, pageW - inset),
                height: max(0, h - safeAreaTop * 2)
            )
        } else {
            cardBackdrop.isHidden = true
        }

        let isRight = (page % 2) == 1
        let marginLeft: CGFloat = isBookLayout ? (isRight ? 2 : 14) : metrics.paddingHorizontal
        canvasView.frame = CGRect(x: offsetX, y: 0, width: pageW, height: h)
        canvasView.darkMode = isDarkMode
        canvasView.tajweedEnabled = tajweedEnabled
        canvasView.textColor = textColor
        canvasView.dividerColor = labelColor
        canvasView.arabicTextWeight = arabicWeight
        canvasView.contentWidth = metrics.contentWidth
        canvasView.contentHeight = metrics.contentHeight
        canvasView.contentMarginLeft = marginLeft
        canvasView.paddingTop = metrics.paddingTop
        canvasView.baseLineHeight = metrics.baseLineHeight
        canvasView.centerOpeningPages = metrics.centerShortPages
        canvasView.selectedVerseKeys = selectedVerseKeys
        canvasView.activePlayingVerseKey = activePlayingVerseKey
        canvasView.highlightsByVerse = highlightsByVerse
        canvasView.onTapEmpty = onTapEmpty
        canvasView.onLongPressVerse = onLongPressVerse
        canvasView.pageNumber = page

        surahLabel.text = surahText
        surahLabel.textColor = labelColor
        juzLabel.text = juzText
        juzLabel.textColor = labelColor
        pageNumLabel.text = "\(page)"
        pageNumLabel.textColor = labelColor

        let labelLeft = offsetX + marginLeft + 8
        let labelRight = offsetX + pageW - (isBookLayout ? (pageW - marginLeft - metrics.contentWidth) : metrics.paddingHorizontal) - 8
        juzLabel.sizeToFit()
        let jw = ceil(juzLabel.bounds.width)
        juzLabel.frame = CGRect(x: labelRight - jw, y: metrics.labelTop, width: jw, height: 16)
        surahLabel.frame = CGRect(x: labelLeft, y: metrics.labelTop, width: max(40, juzLabel.frame.minX - labelLeft - 8), height: 16)
        pageNumLabel.frame = CGRect(x: offsetX, y: h - metrics.pageNumberBottom - 16, width: pageW, height: 16)
    }
}

private final class BayaanQCFPagerView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let layout: UICollectionViewFlowLayout
    private let collectionView: UICollectionView
    private var currentPage: Int = 1
    private var didInitialScroll = false
    private var lastSize: CGSize = .zero

    var metrics: BayaanMushafLayoutMetrics?
    var safeAreaTop: CGFloat = 0
    var isBookLayout: Bool = true
    var isDarkMode: Bool = false
    var tajweedEnabled: Bool = false
    var arabicWeight: String = "normal"
    var textColor: UIColor = .label
    var labelColor: UIColor = .secondaryLabel
    var cardColor: UIColor = .systemBackground
    var bgColor: UIColor = .secondarySystemBackground
    var selectedVerseKeys: Set<String> = []
    var activePlayingVerseKey: String? = nil
    var highlightsByVerse: [String: UIColor] = [:]
    var surahLabels: [String] = []
    var juzLabels: [String] = []

    var onPageChanged: ((Int) -> Void)?
    var onTapEmpty: (() -> Void)?
    var onLongPressVerse: ((Int, String, Int, Int, Int) -> Void)?

    override init(frame: CGRect) {
        let fl = UICollectionViewFlowLayout()
        fl.scrollDirection = .horizontal
        fl.minimumLineSpacing = 0
        fl.minimumInteritemSpacing = 0
        self.layout = fl
        self.collectionView = UICollectionView(frame: .zero, collectionViewLayout: fl)
        super.init(frame: frame)

        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.isPagingEnabled = true
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.semanticContentAttribute = .forceLeftToRight
        collectionView.backgroundColor = .clear
        collectionView.register(BayaanQCFPagerCell.self, forCellWithReuseIdentifier: BayaanQCFPagerCell.reuseId)
        addSubview(collectionView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }
        let changed = abs(bounds.width - lastSize.width) > 0.5 || abs(bounds.height - lastSize.height) > 0.5
        if changed {
            lastSize = bounds.size
            layout.itemSize = bounds.size
            collectionView.frame = bounds
            layout.invalidateLayout()
            collectionView.layoutIfNeeded()
            scrollToPage(currentPage, animated: false)
        }
        if !didInitialScroll {
            didInitialScroll = true
            scrollToPage(currentPage, animated: false)
        }
    }

    func scrollToPage(_ page: Int, animated: Bool) {
        let clamped = max(1, min(604, page))
        currentPage = clamped
        guard bounds.width > 1 else { return }
        let item = 604 - clamped
        collectionView.setContentOffset(CGPoint(x: CGFloat(item) * bounds.width, y: 0), animated: animated)
    }

    func reloadAll() {
        backgroundColor = isBookLayout ? bgColor : cardColor
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        604
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: BayaanQCFPagerCell.reuseId, for: indexPath) as! BayaanQCFPagerCell
        let page = max(1, min(604, 604 - indexPath.item))
        let m = metrics ?? BayaanMushafLayoutMetrics.compute(size: bounds.size, safeAreaInsets: safeAreaInsets, isBookLayout: isBookLayout)
        let sText = (page - 1 < surahLabels.count) ? surahLabels[page - 1] : ""
        let jText = (page - 1 < juzLabels.count) ? juzLabels[page - 1] : "Juz \(BayaanJuzLookup.juz(forPage: page))"
        cell.configure(
            page: page,
            metrics: m,
            safeAreaTop: safeAreaTop,
            isBookLayout: isBookLayout,
            isDarkMode: isDarkMode,
            tajweedEnabled: tajweedEnabled,
            arabicWeight: arabicWeight,
            textColor: textColor,
            labelColor: labelColor,
            cardColor: cardColor,
            bgColor: bgColor,
            selectedVerseKeys: selectedVerseKeys,
            activePlayingVerseKey: activePlayingVerseKey,
            highlightsByVerse: highlightsByVerse,
            surahText: sText,
            juzText: jText,
            onTapEmpty: { [weak self] in self?.onTapEmpty?() },
            onLongPressVerse: { [weak self] s, a, pos in
                self?.onLongPressVerse?(page, "\(s):\(a)", s, a, pos)
            }
        )
        return cell
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { reportPage() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { reportPage() } }

    private func reportPage() {
        guard bounds.width > 1 else { return }
        let idx = max(0, min(603, Int(round(collectionView.contentOffset.x / bounds.width))))
        let page = 604 - idx
        if page != currentPage {
            currentPage = page
            onPageChanged?(page)
        }
    }
}

// MARK: - Main Standalone Mushaf ViewController (100% Native UIKit + SwiftUI + Rust)

@MainActor
final class BayaanMushafViewController: UIViewController {
    private let store: BayaanMushafNativeStore
    private let openPlayerOptionsOnAppear: Bool
    private let onRequestClose: (Int, Int) -> Void

    // Active content views (only the active renderer is mounted for minimal 24GB/RAM footprint)
    private enum ActiveRendererMode: Equatable {
        case dkPager
        case qcfPager
        case readingList
    }
    private var activeMode: ActiveRendererMode?
    private var dkPagerView: BayaanMushafPagerExpoView?
    private var qcfPagerView: BayaanQCFPagerView?
    private var readingListView: BayaanReadingListExpoView?

    // Native top header title pill
    private let titlePill = BayaanMushafTitlePillButton()

    // Drag-selection tracking (zero JS)
    private var dragStartVerseKey: String?
    private var flashClearWorkItem: DispatchWorkItem?
    private var cancellables: Set<AnyCancellable> = []

    // Saved previous callbacks on shared hosts so we restore cleanly on dismiss
    private var prevSearchAction: (([String: Any]) -> Void)?
    private var prevVerseAction: (([String: Any]) -> Void)?
    private var prevOptionEvent: (([String: Any]) -> Void)?
    private var prevPlayerOptionEvent: (([String: Any]) -> Void)?
    private var prevAudioStateEvent: (([String: Any]) -> Void)?
    private var prevRecitationSheetEvent: (([String: Any]) -> Void)?
    private var prevTranslationsSettingsEvent: (([String: Any]) -> Void)?
    private var prevTilawaStateEvent: (([String: Any]) -> Void)?
    private var prevTilawaWordUpdatesEvent: (([String: Any]) -> Void)?
    private var prevTilawaDownloadEvent: (([String: Any]) -> Void)?
    private var hooksInstalled = false

    private var lastLaidOutSize: CGSize = .zero

    init(
        store: BayaanMushafNativeStore,
        openPlayerOptionsOnAppear: Bool,
        onRequestClose: @escaping (Int, Int) -> Void
    ) {
        self.store = store
        self.openPlayerOptionsOnAppear = openPlayerOptionsOnAppear
        self.onRequestClose = onRequestClose
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override var prefersStatusBarHidden: Bool {
        store.isImmersive
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        store.effectiveIsDark ? .lightContent : .darkContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = BayaanColorParser.parse(store.pageBgHex) ?? .systemBackground
        edgesForExtendedLayout = .all
        extendedLayoutIncludesOpaqueBars = true

        setupNavigationBarChrome()
        installNativeHostHooks()
        observeStoreChanges()
        syncAllUI(rebuildMode: true)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Window safeAreaInsets are guaranteed populated once attached to window
        syncRendererProps()
        if openPlayerOptionsOnAppear {
            openPlayerOptions()
        }
        // If opened targeting a specific verse, auto-clear flash highlight after 3s (matches RN SELECTION_FLASH_MS)
        if !store.selectedVerseKeys.isEmpty {
            scheduleFlashClear()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let sz = view.bounds.size
        dkPagerView?.frame = view.bounds
        qcfPagerView?.frame = view.bounds
        readingListView?.frame = view.bounds

        if abs(sz.width - lastLaidOutSize.width) > 0.5 || abs(sz.height - lastLaidOutSize.height) > 0.5 {
            lastLaidOutSize = sz
            syncRendererProps()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        let sysDark = traitCollection.userInterfaceStyle == .dark
        if store.systemIsDark != sysDark {
            store.systemIsDark = sysDark
            syncAllUI(rebuildMode: false)
        }
    }

    // MARK: - Top Navigation Bar & Bottom Liquid Glass Toolbar (1:1 Parity with RN iOS 26)

    private func setupNavigationBarChrome() {
        titlePill.addTarget(self, action: #selector(handleTitlePillTap), for: .touchUpInside)
        navigationItem.titleView = titlePill

        let backCfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        let backImg = UIImage(systemName: "chevron.backward", withConfiguration: backCfg)
        let backBtn = UIBarButtonItem(image: backImg, style: .plain, target: self, action: #selector(handleBackTap))
        backBtn.accessibilityLabel = "Back"
        navigationItem.leftBarButtonItem = backBtn

        let iconCfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        let shareBtn = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up", withConfiguration: iconCfg),
            style: .plain,
            target: self,
            action: #selector(handleSharePageTap)
        )
        shareBtn.accessibilityLabel = "Share Page"

        let optionsBtn = UIBarButtonItem(
            image: UIImage(systemName: "slider.horizontal.3", withConfiguration: iconCfg),
            style: .plain,
            target: self,
            action: #selector(handleReadingOptionsTap)
        )
        optionsBtn.accessibilityLabel = "Reading Options"

        // Right-to-left order in rightBarButtonItems: [rightmost, left-of-rightmost]
        navigationItem.rightBarButtonItems = [optionsBtn, shareBtn]
    }

    private func updateNavigationAndToolbarAppearance() {
        let isDark = store.effectiveIsDark
        let textColor = BayaanColorParser.parse(store.textHex) ?? (isDark ? .white : .label)
        let secondaryColor = BayaanColorParser.parse(store.textSecondaryHex) ?? .secondaryLabel
        let cardColor = BayaanColorParser.parse(store.activeReadingTheme.backgroundHex) ?? .systemBackground

        overrideUserInterfaceStyle = isDark ? .dark : .light
        navigationController?.overrideUserInterfaceStyle = isDark ? .dark : .light

        // Transparent nav bar & toolbar so iOS 26 floats Liquid Glass pills cleanly over the Mushaf
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithTransparentBackground()
        navigationController?.navigationBar.standardAppearance = navAppearance
        navigationController?.navigationBar.scrollEdgeAppearance = navAppearance
        navigationController?.navigationBar.tintColor = textColor

        let barAppearance = UIToolbarAppearance()
        barAppearance.configureWithTransparentBackground()
        navigationController?.toolbar.standardAppearance = barAppearance
        if #available(iOS 15.0, *) {
            navigationController?.toolbar.scrollEdgeAppearance = barAppearance
        }
        navigationController?.toolbar.tintColor = textColor

        titlePill.configure(
            surahName: store.currentSurahName,
            subtitle: store.currentHeaderSubtitle,
            isDarkMode: isDark,
            textColor: textColor,
            secondaryColor: secondaryColor,
            cardTint: cardColor
        )
        titlePill.sizeToFit()

        // Immersive mode hides both bars smoothly (matches RN toggleImmersive)
        navigationController?.setNavigationBarHidden(store.isImmersive, animated: true)
        navigationController?.setToolbarHidden(store.isImmersive, animated: true)
        setNeedsStatusBarAppearanceUpdate()

        rebuildBottomToolbarItems(textColor: textColor)
    }

    /// Exact 1:1 port of `MushafToolbar()` in `Bayaan/app/mushaf.tsx` (lines 446-591).
    private func rebuildBottomToolbarItems(textColor: UIColor) {
        let flex = { UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil) }
        let symCfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)

        // 1. Live Tilawa Recitation Follow-Along mode
        if store.tilawaStatus != "idle" {
            var items: [UIBarButtonItem] = []
            let stopBtn = UIBarButtonItem(
                image: UIImage(systemName: "stop.fill", withConfiguration: symCfg),
                style: .plain,
                target: self,
                action: #selector(handleStopTilawaTap)
            )
            stopBtn.accessibilityLabel = "Stop Recitation"
            items.append(stopBtn)
            items.append(flex())

            if store.recitationHideText {
                let peekAyah = UIBarButtonItem(
                    image: UIImage(systemName: "chevron.left.2", withConfiguration: symCfg),
                    style: .plain,
                    target: self,
                    action: #selector(handlePeekAyahTap)
                )
                peekAyah.accessibilityLabel = "Reveal Next Ayah"
                items.append(peekAyah)

                let peekWord = UIBarButtonItem(
                    image: UIImage(systemName: "chevron.left", withConfiguration: symCfg),
                    style: .plain,
                    target: self,
                    action: #selector(handlePeekWordTap)
                )
                peekWord.accessibilityLabel = "Reveal Next Word"
                items.append(peekWord)
            }

            let micBtn = UIBarButtonItem(
                image: UIImage(systemName: "mic.fill", withConfiguration: symCfg),
                style: .plain,
                target: self,
                action: #selector(handleStopTilawaTap)
            )
            micBtn.tintColor = UIColor(red: 239/255, green: 68/255, blue: 68/255, alpha: 1) // LIVE_MIC_COLOR
            micBtn.accessibilityLabel = "Listening"
            items.append(micBtn)
            items.append(flex())

            let eyeBtn = UIBarButtonItem(
                image: UIImage(systemName: store.recitationHideText ? "eye.slash" : "eye", withConfiguration: symCfg),
                style: .plain,
                target: self,
                action: #selector(handleToggleHideTextTap)
            )
            eyeBtn.accessibilityLabel = store.recitationHideText ? "Show Text" : "Hide Text"
            items.append(eyeBtn)
            toolbarItems = items
            return
        }

        // 2. Idle mode: [Search] — flex — [Play] [Mic] — flex — [Options ...]
        if store.playbackState == "idle" {
            let searchBtn = UIBarButtonItem(
                image: UIImage(systemName: "magnifyingglass", withConfiguration: symCfg),
                style: .plain,
                target: self,
                action: #selector(handleSearchTap)
            )
            searchBtn.accessibilityLabel = "Search"

            let playBtn = UIBarButtonItem(
                image: UIImage(systemName: "play.fill", withConfiguration: symCfg),
                style: .plain,
                target: self,
                action: #selector(handlePlayTap)
            )
            playBtn.accessibilityLabel = "Play"

            let micBtn = UIBarButtonItem(
                image: UIImage(systemName: "mic", withConfiguration: symCfg),
                style: .plain,
                target: self,
                action: #selector(handleMicTap)
            )
            micBtn.accessibilityLabel = "Recite"

            let optionsBtn = UIBarButtonItem(
                image: UIImage(systemName: "ellipsis", withConfiguration: symCfg),
                style: .plain,
                target: self,
                action: #selector(handlePlayerOptionsTap)
            )
            optionsBtn.accessibilityLabel = "Listen Options"

            toolbarItems = [searchBtn, flex(), playBtn, micBtn, flex(), optionsBtn]
            return
        }

        // 3. Active Audio Playback mode: [Stop] — flex — [Prev] [Play/Pause] [Next] — flex — [Options ...]
        let stopBtn = UIBarButtonItem(
            image: UIImage(systemName: "stop.fill", withConfiguration: symCfg),
            style: .plain,
            target: self,
            action: #selector(handleStopAudioTap)
        )
        stopBtn.accessibilityLabel = "Stop Audio"

        let prevBtn = UIBarButtonItem(
            image: UIImage(systemName: "backward.end.fill", withConfiguration: symCfg),
            style: .plain,
            target: self,
            action: #selector(handlePrevVerseTap)
        )
        prevBtn.accessibilityLabel = "Previous Ayah"

        let playPauseIcon = store.playbackState == "playing" ? "pause.fill" : "play.fill"
        let playPauseBtn = UIBarButtonItem(
            image: UIImage(systemName: playPauseIcon, withConfiguration: symCfg),
            style: .plain,
            target: self,
            action: #selector(handlePlayPauseAudioTap)
        )
        playPauseBtn.isEnabled = store.playbackState != "loading"
        playPauseBtn.accessibilityLabel = store.playbackState == "playing" ? "Pause" : "Play"

        let nextBtn = UIBarButtonItem(
            image: UIImage(systemName: "forward.end.fill", withConfiguration: symCfg),
            style: .plain,
            target: self,
            action: #selector(handleNextVerseTap)
        )
        nextBtn.accessibilityLabel = "Next Ayah"

        let optionsBtn = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis", withConfiguration: symCfg),
            style: .plain,
            target: self,
            action: #selector(handlePlayerOptionsTap)
        )
        optionsBtn.accessibilityLabel = "Listen Options"

        toolbarItems = [stopBtn, flex(), prevBtn, playPauseBtn, nextBtn, flex(), optionsBtn]
    }

    // MARK: - Store Observation & Renderer Mounting

    private func observeStoreChanges() {
        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                DispatchQueue.main.async {
                    self.syncAllUI(rebuildMode: true)
                }
            }
            .store(in: &cancellables)
    }

    private var desiredRendererMode: ActiveRendererMode {
        if store.viewMode == "list" { return .readingList }
        if store.isQCF { return .qcfPager }
        return .dkPager
    }

    func syncAllUI(rebuildMode: Bool) {
        view.backgroundColor = BayaanColorParser.parse(store.isBookLayout && !store.isVertical ? store.edgeBgHex : store.pageBgHex)
            ?? .systemBackground

        if rebuildMode && activeMode != desiredRendererMode {
            mountRenderer(desiredRendererMode)
        }
        syncRendererProps()
        updateNavigationAndToolbarAppearance()
    }

    private func mountRenderer(_ mode: ActiveRendererMode) {
        dkPagerView?.removeFromSuperview()
        dkPagerView = nil
        qcfPagerView?.removeFromSuperview()
        qcfPagerView = nil
        readingListView?.removeFromSuperview()
        readingListView = nil
        activeMode = mode

        switch mode {
        case .dkPager:
            let pager = BayaanMushafPagerExpoView(appContext: nil)
            pager.frame = view.bounds
            pager.setInitialPage(store.currentPage)
            pager.nativeOnPageChanged = { [weak self] page in
                self?.store.updateCurrentPage(page)
            }
            pager.nativeOnTapEmpty = { [weak self] _, _, _ in
                self?.toggleImmersive()
            }
            pager.nativeOnVerseDragStart = { [weak self] page, vk, _, _, _ in
                self?.handleVerseDragStart(page: page, verseKey: vk)
            }
            pager.nativeOnVerseDragUpdate = { [weak self] page, vk, _, _, _ in
                self?.handleVerseDragUpdate(page: page, verseKey: vk)
            }
            pager.nativeOnVerseDragEnd = { [weak self] page, vk, _, _, _ in
                self?.handleVerseDragEnd(page: page, verseKey: vk)
            }
            view.addSubview(pager)
            self.dkPagerView = pager

        case .qcfPager:
            let qcf = BayaanQCFPagerView(frame: view.bounds)
            qcf.onPageChanged = { [weak self] page in
                self?.store.updateCurrentPage(page)
            }
            qcf.onTapEmpty = { [weak self] in
                self?.toggleImmersive()
            }
            qcf.onLongPressVerse = { [weak self] page, vk, _, _, _ in
                self?.store.selectedVerseKeys = [vk]
                self?.store.selectedPageNumber = page
                self?.openVerseActions(verseKeys: [vk])
            }
            view.addSubview(qcf)
            qcf.scrollToPage(store.currentPage, animated: false)
            self.qcfPagerView = qcf

        case .readingList:
            let list = BayaanReadingListExpoView(appContext: nil)
            list.frame = view.bounds
            list.setInitialPage(store.currentPage)
            list.nativeOnPageChanged = { [weak self] page, surah in
                self?.store.updateCurrentPage(page, explicitSurahId: surah)
            }
            list.nativeOnTapEmpty = { [weak self] in
                self?.toggleImmersive()
            }
            list.nativeOnOpenVerseActions = { [weak self] vk, _, _ in
                self?.openVerseActions(verseKeys: [vk])
            }
            view.addSubview(list)
            self.readingListView = list
        }
    }

    private func syncRendererProps() {
        let size = view.bounds.size
        guard size.width > 10, size.height > 10 else { return }
        // IMPORTANT: Use hardware `window.safeAreaInsets` (status bar + home indicator ONLY),
        // NOT `view.safeAreaInsets` (which includes UINavigationBar & UIToolbar heights inside
        // UINavigationController), matching RN `useSafeAreaInsets()` 1:1 pixel-for-pixel!
        let safeInsets = view.window?.safeAreaInsets ?? UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)
        let metrics = BayaanMushafLayoutMetrics.compute(
            size: size,
            safeAreaInsets: safeInsets,
            isBookLayout: store.isBookLayout,
            isVertical: store.isVertical
        )
        let labels = store.pageLabelsArrays()
        let hlMap = store.highlightsUIColorMap()
        let selectedSet = Set(store.selectedVerseKeys)

        if let pager = dkPagerView {
            pager.setScrollDirection(store.scrollDirection)
            pager.setFacingPages(!store.isVertical && metrics.facingPages)
            pager.setFacingGap(Double(metrics.facingGap))
            pager.setContentTopInset(Double(safeInsets.top + 60))
            pager.setContentBottomInset(Double(safeInsets.bottom + 100))
            pager.setScript(store.activeScriptRaw)
            pager.setRewayah(store.rewayah)
            pager.setDarkMode(store.effectiveIsDark)
            pager.setTajweedEnabled(store.showTajweed && store.rewayah == "hafs")
            pager.setArabicTextWeight(store.arabicTextWeight)
            pager.setIsBookLayout(store.isVertical ? false : store.isBookLayout)
            pager.setSymmetricEdges(metrics.symmetricEdges)
            pager.setCenterShortPages(metrics.centerShortPages)

            pager.setTextColor(store.textHex)
            pager.setDividerColor(store.textSecondaryHex)
            pager.setLabelColor(store.textSecondaryHex)
            pager.setBorderColor(store.edgeBorderUIColor.bayaanHexString)
            pager.setCardColor(store.pageBgHex)
            pager.setBgColor(store.isVertical ? store.activeReadingTheme.backgroundHex : store.edgeBgHex)
            pager.setEdgeStripOuterColor(store.edgeStripOuterUIColor.bayaanHexString)
            pager.setEdgeStripInnerColor(store.edgeStripInnerUIColor.bayaanHexString)

            pager.setPageWidth(Double(metrics.pageWidth))
            pager.setPageOffsetX(Double(metrics.pageOffsetX))
            pager.setContentWidth(Double(metrics.contentWidth))
            pager.setContentHeight(Double(metrics.contentHeight))
            pager.setBaseLineHeight(Double(metrics.baseLineHeight))
            pager.setPaddingHorizontal(Double(metrics.paddingHorizontal))
            pager.setPaddingTop(Double(metrics.paddingTop))
            pager.setSafeAreaTop(Double(safeInsets.top))
            pager.setLabelTop(Double(metrics.labelTop))
            pager.setPageNumberBottom(Double(metrics.pageNumberBottom))

            pager.setPageLabels(surahs: labels.surahs, juzs: labels.juzs, pages: labels.pages)
            pager.setNativeVerseOverlayState(
                selectedVerseKeys: selectedSet,
                activePlayingVerseKey: store.playingVerseKey,
                highlightsByVerse: hlMap,
                recitationWordStatuses: store.recitationWordStatuses,
                allahNameHighlightColor: store.allahNameCGColor,
                recitationHideText: store.recitationHideText && store.tilawaStatus != "idle"
            )
            pager.didFinishUpdatingProps()
        }

        if let qcf = qcfPagerView {
            qcf.metrics = metrics
            qcf.safeAreaTop = safeInsets.top
            qcf.isBookLayout = store.isBookLayout
            qcf.isDarkMode = store.effectiveIsDark
            qcf.tajweedEnabled = store.showTajweed
            qcf.arabicWeight = store.arabicTextWeight
            qcf.textColor = BayaanColorParser.parse(store.textHex) ?? .label
            qcf.labelColor = BayaanColorParser.parse(store.textSecondaryHex) ?? .secondaryLabel
            qcf.cardColor = BayaanColorParser.parse(store.pageBgHex) ?? .systemBackground
            qcf.bgColor = BayaanColorParser.parse(store.edgeBgHex) ?? .secondarySystemBackground
            qcf.selectedVerseKeys = selectedSet
            qcf.activePlayingVerseKey = store.playingVerseKey
            qcf.highlightsByVerse = hlMap
            qcf.surahLabels = labels.surahs
            qcf.juzLabels = labels.juzs
            qcf.reloadAll()
        }

        if let list = readingListView {
            list.setScrollDirection(store.scrollDirection)
            list.setDarkMode(store.effectiveIsDark)
            list.setIsBookLayout(store.isBookLayout)
            list.setRewayah(store.rewayah)
            list.setScript(store.activeScriptRaw)
            list.setSelectedTranslationId(store.selectedTranslationId)
            list.setShowTranslation(store.showTranslation)
            list.setShowTransliteration(store.showTransliteration)
            list.setShowWBW(store.showWBW)
            list.setWBWShowTranslation(store.wbwShowTranslation)
            list.setWBWShowTransliteration(store.wbwShowTransliteration)
            list.setArabicFontSize(store.arabicFontSize)
            list.setTranslationFontSize(store.translationFontSize)
            list.setTransliterationFontSize(store.transliterationFontSize)
            list.setActivePlayingVerseKey(store.playingVerseKey)
            list.setTextColor(store.textHex)
            list.setLabelColor(store.textSecondaryHex)
            list.setBorderColor(store.borderHex)
            list.setCardColor(store.pageBgHex)
            list.setBgColor(store.edgeBgHex)
            list.setInsets(top: Double(safeInsets.top + 60), bottom: Double(safeInsets.bottom + 84))
        }
    }

    func jumpToPage(_ page: Int, explicitSurahId: Int? = nil, animated: Bool = false) {
        let clamped = max(1, min(store.totalPages, page))
        store.updateCurrentPage(clamped, explicitSurahId: explicitSurahId)
        dkPagerView?.scrollToPage(clamped, animated: animated)
        qcfPagerView?.scrollToPage(clamped, animated: animated)
        readingListView?.scrollToPage(clamped, animated: animated)
    }

    func jumpToVerse(_ verseKey: String, animated: Bool = false, flash: Bool = true) {
        let page = BayaanStudyDatabaseHost.shared.pageForVerse(verseKey)
        let s = Int(verseKey.split(separator: ":").first ?? "1") ?? 1
        jumpToPage(page, explicitSurahId: s, animated: animated)
        if let list = readingListView {
            list.scrollToVerse(verseKey, animated: animated)
        }
        if flash {
            store.selectedVerseKeys = [verseKey]
            store.selectedPageNumber = page
            syncRendererProps()
            scheduleFlashClear()
        }
    }

    private func scheduleFlashClear() {
        flashClearWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.store.selectedVerseKeys = []
            self.store.selectedPageNumber = nil
            self.syncRendererProps()
        }
        flashClearWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: item)
    }

    // MARK: - Multi-Verse Long-Press Drag Selection (100% Native)

    private func handleVerseDragStart(page: Int, verseKey: String) {
        flashClearWorkItem?.cancel()
        dragStartVerseKey = verseKey
        store.selectedVerseKeys = [verseKey]
        store.selectedPageNumber = page
        syncRendererProps()
    }

    private func handleVerseDragUpdate(page: Int, verseKey: String) {
        guard let startVK = dragStartVerseKey else { return }
        let study = BayaanStudyDatabaseHost.shared
        if let i1 = study.verseIndex(for: startVK), let i2 = study.verseIndex(for: verseKey) {
            let lo = min(i1, i2)
            let hi = min(max(i1, i2), lo + 14) // cap drag span to 15 verses cleanly
            var keys: [String] = []
            for idx in lo...hi {
                if let vk = study.verseKey(forVerseIndex: idx) {
                    keys.append(vk)
                }
            }
            if !keys.isEmpty && keys != store.selectedVerseKeys {
                store.selectedVerseKeys = keys
                store.selectedPageNumber = page
                syncRendererProps()
            }
        }
    }

    private func handleVerseDragEnd(page: Int, verseKey: String) {
        dragStartVerseKey = nil
        let keys = store.selectedVerseKeys.isEmpty ? [verseKey] : store.selectedVerseKeys
        store.selectedVerseKeys = keys
        store.selectedPageNumber = page
        syncRendererProps()
        openVerseActions(verseKeys: keys)
    }

    // MARK: - Button Actions (All Direct Native Swift, Zero JS)

    @objc private func handleBackTap() {
        BayaanMushafAudioEngine.shared.stop()
        BayaanTilawaSessionHost.shared.stopSession()
        onRequestClose(store.currentPage, store.currentSurahId)
    }

    @objc private func handleTitlePillTap() {
        BayaanMushafSearchHost.shared.present(raw: store.searchPayload(autoFocus: false))
    }

    @objc private func handleSearchTap() {
        BayaanMushafSearchHost.shared.present(raw: store.searchPayload(autoFocus: true))
    }

    @objc private func handleSharePageTap() {
        BayaanShareCardRenderer.shareMushafPageUrl(
            page: store.currentPage,
            isDarkMode: store.effectiveIsDark
        )
    }

    @objc private func handleReadingOptionsTap() {
        BayaanReadingOptionsHost.shared.present(raw: store.readingOptionsPayload())
    }

    @objc private func handlePlayTap() {
        openPlayerOptions()
    }

    @objc private func handlePlayerOptionsTap() {
        openPlayerOptions()
    }

    func openPlayerOptions(overrideStartSurah: Int? = nil, overrideStartAyah: Int? = nil) {
        BayaanMushafPlayerOptionsHost.shared.present(
            raw: store.playerOptionsPayload(
                overrideStartSurah: overrideStartSurah,
                overrideStartAyah: overrideStartAyah
            )
        )
    }

    func openVerseActions(verseKeys: [String], initialScreen: String? = nil, initialWordKey: String? = nil) {
        BayaanVerseActionsHost.shared.present(
            raw: store.verseActionsPayload(
                verseKeys: verseKeys,
                initialScreen: initialScreen,
                initialWordKey: initialWordKey
            )
        )
    }

    @objc private func handlePlayPauseAudioTap() {
        if store.playbackState == "playing" {
            BayaanMushafAudioEngine.shared.pause()
        } else {
            BayaanMushafAudioEngine.shared.resume()
        }
    }

    @objc private func handleStopAudioTap() {
        BayaanMushafAudioEngine.shared.stop()
    }

    @objc private func handlePrevVerseTap() {
        BayaanMushafAudioEngine.shared.previousVerse()
    }

    @objc private func handleNextVerseTap() {
        BayaanMushafAudioEngine.shared.nextVerse()
    }

    @objc private func handleMicTap() {
        if store.tilawaStatus != "idle" {
            BayaanTilawaSessionHost.shared.stopSession()
            return
        }
        if !store.hasSeenTilawaIntro {
            var payload = store.baseThemeDict()
            payload["modelDownloadSizeMB"] = 45
            BayaanRecitationSheetsHost.shared.present(kind: "recitation-intro", raw: payload)
        } else {
            startTilawaOnCurrentPage()
        }
    }

    @objc private func handleStopTilawaTap() {
        BayaanTilawaSessionHost.shared.stopSession()
        store.tilawaStatus = "idle"
        store.recitationWordStatuses = [:]
        syncAllUI(rebuildMode: false)
    }

    @objc private func handleToggleHideTextTap() {
        store.toggleRecitationHideText()
        syncAllUI(rebuildMode: false)
    }

    @objc private func handlePeekWordTap() {
        revealNextPending(wholeAyah: false)
    }

    @objc private func handlePeekAyahTap() {
        revealNextPending(wholeAyah: true)
    }

    private func revealNextPending(wholeAyah: Bool) {
        let bounds = store.pageBoundsVerses(for: store.currentPage)
        let study = BayaanStudyDatabaseHost.shared
        guard let startIdx = study.verseIndex(for: "\(bounds.startSurah):\(bounds.startAyah)"),
              let endIdx = study.verseIndex(for: "\(bounds.endSurah):\(bounds.endAyah)")
        else { return }

        var statuses = store.recitationWordStatuses
        for idx in startIdx...endIdx {
            guard let vk = study.verseKey(forVerseIndex: idx) else { continue }
            let words = study.getDKWords(verseKey: vk, rewayah: store.rewayah)
            var revealedAnyInVerse = false
            for w in words {
                if w.text.hasPrefix("\u{06DD}") { continue }
                let key = "\(vk):\(w.position)"
                let st = statuses[key]
                if st == nil || st == "pending" {
                    statuses[key] = "revealed"
                    revealedAnyInVerse = true
                    if !wholeAyah {
                        store.recitationWordStatuses = statuses
                        syncRendererProps()
                        return
                    }
                }
            }
            if wholeAyah && revealedAnyInVerse {
                store.recitationWordStatuses = statuses
                syncRendererProps()
                return
            }
        }
    }

    private func startTilawaOnCurrentPage() {
        let page = store.currentPage
        let script = store.activeScriptRaw
        let rewayah = store.rewayah
        store.tilawaStatus = "preparing"
        updateNavigationAndToolbarAppearance()

        Task.detached(priority: .userInitiated) {
            let result = await BayaanTilawaSessionHost.shared.startPageSession(
                pageNumber: page,
                scriptRaw: script,
                rewayahRaw: rewayah
            )
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let err = result["error"] as? String, !err.isEmpty {
                    self.store.tilawaStatus = "idle"
                    self.updateNavigationAndToolbarAppearance()
                }
            }
        }
    }

    private func toggleImmersive() {
        store.isImmersive.toggle()
        updateNavigationAndToolbarAppearance()
    }

    // MARK: - Direct Native Wiring of ALL 8 Hosts (ZERO React Native Bridge While Open)

    private func installNativeHostHooks() {
        guard !hooksInstalled else { return }
        hooksInstalled = true

        // Save previous hooks so non-Mushaf RN screens (if any) keep working after dismiss
        prevSearchAction = BayaanMushafSearchHost.shared.onSearchAction
        prevVerseAction = BayaanVerseActionsHost.shared.onActionEvent
        prevOptionEvent = BayaanReadingOptionsHost.shared.onOptionEvent
        prevPlayerOptionEvent = BayaanMushafPlayerOptionsHost.shared.onPlayerOptionEvent
        prevAudioStateEvent = BayaanMushafAudioEngine.shared.onStateEvent
        prevRecitationSheetEvent = BayaanRecitationSheetsHost.shared.onRecitationSheetEvent
        prevTranslationsSettingsEvent = BayaanTranslationsSettingsHost.shared.onSettingsEvent
        prevTilawaStateEvent = BayaanTilawaSessionHost.shared.onStateEvent
        prevTilawaWordUpdatesEvent = BayaanTilawaSessionHost.shared.onWordUpdatesEvent
        prevTilawaDownloadEvent = BayaanTilawaSessionHost.shared.onDownloadProgressEvent

        // 1. Search / Surah / Juz / Bookmarks / Recents Sheet
        BayaanMushafSearchHost.shared.onSearchAction = { [weak self] evt in
            Task { @MainActor [weak self] in
                self?.handleSearchEvent(evt)
            }
        }

        // 2. Reading Options Sheet
        BayaanReadingOptionsHost.shared.onOptionEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.store.applyReadingOptionEvent(evt)
                self.syncAllUI(rebuildMode: true)
            }
        }

        // 3. Verse Actions + Word Study + Translation/Tafseer + Notes + Share Card Sheet
        BayaanVerseActionsHost.shared.onActionEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                self?.handleVerseActionEvent(evt)
            }
        }

        // 4. Listen Options Sheet
        BayaanMushafPlayerOptionsHost.shared.onPlayerOptionEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                self?.handlePlayerOptionEvent(evt)
            }
        }

        // 5. Rust-Backed Audio Engine State Stream
        BayaanMushafAudioEngine.shared.onStateEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                self?.handleAudioStateEvent(evt)
            }
        }

        // 6. Tilawa Recitation Sheets
        BayaanRecitationSheetsHost.shared.onRecitationSheetEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                self?.handleRecitationSheetEvent(evt)
            }
        }

        // 7. Tilawa Live Audio/ASR Engine
        BayaanTilawaSessionHost.shared.onStateEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let st = evt["status"] as? String {
                    self.store.tilawaStatus = st
                    if st == "idle" {
                        self.store.recitationWordStatuses = [:]
                    }
                    self.syncAllUI(rebuildMode: false)
                }
            }
        }
        BayaanTilawaSessionHost.shared.onWordUpdatesEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let updates = evt["updates"] as? [String: String] {
                    for (k, v) in updates {
                        self.store.recitationWordStatuses[k] = v
                    }
                    self.syncRendererProps()
                }
            }
        }
        BayaanTilawaSessionHost.shared.onDownloadProgressEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let p = evt["progress"] as? Double {
                    self.store.tilawaDownloadProgress = p
                }
            }
        }

        // 8. Translations & Tafaseer Settings Manager (100% Native Download + Rust Import)
        BayaanTranslationsSettingsHost.shared.onSettingsEvent = { [weak self] evt in
            Task { @MainActor [weak self] in
                self?.handleTranslationsSettingsEvent(evt)
            }
        }
    }

    func teardownNativeHostHooks() {
        guard hooksInstalled else { return }
        hooksInstalled = false
        flashClearWorkItem?.cancel()
        BayaanMushafSearchHost.shared.onSearchAction = prevSearchAction
        BayaanVerseActionsHost.shared.onActionEvent = prevVerseAction
        BayaanReadingOptionsHost.shared.onOptionEvent = prevOptionEvent
        BayaanMushafPlayerOptionsHost.shared.onPlayerOptionEvent = prevPlayerOptionEvent
        BayaanMushafAudioEngine.shared.onStateEvent = prevAudioStateEvent
        BayaanRecitationSheetsHost.shared.onRecitationSheetEvent = prevRecitationSheetEvent
        BayaanTranslationsSettingsHost.shared.onSettingsEvent = prevTranslationsSettingsEvent
        BayaanTilawaSessionHost.shared.onStateEvent = prevTilawaStateEvent
        BayaanTilawaSessionHost.shared.onWordUpdatesEvent = prevTilawaWordUpdatesEvent
        BayaanTilawaSessionHost.shared.onDownloadProgressEvent = prevTilawaDownloadEvent
    }

    // MARK: - Event Handlers (100% Swift + Rust)

    private func handleSearchEvent(_ evt: [String: Any]) {
        guard let type = evt["type"] as? String else { return }
        switch type {
        case "navigateToPage":
            if let page = evt["page"] as? Int {
                jumpToPage(page, animated: false)
            }
        case "navigateToSurah":
            if let surahId = evt["surahId"] as? Int {
                let page = BayaanStudyDatabaseHost.shared.startPageForSurah(surahId)
                jumpToPage(page, explicitSurahId: surahId, animated: false)
            }
        case "navigateToVerse":
            if let vk = evt["verseKey"] as? String {
                jumpToVerse(vk, animated: false, flash: true)
            }
        case "resumeChain":
            if let page = evt["page"] as? Int {
                let s = evt["surahId"] as? Int
                jumpToPage(page, explicitSurahId: s, animated: false)
            }
        case "clearRecentReads":
            store.clearRecentReads()
        default:
            break
        }
    }

    private func handleVerseActionEvent(_ evt: [String: Any]) {
        guard let type = evt["type"] as? String else { return }
        switch type {
        case "dismissed":
            store.selectedVerseKeys = []
            store.selectedPageNumber = nil
            syncRendererProps()

        case "toggleBookmark":
            let keys = (evt["verseKeys"] as? [String]) ?? [evt["verseKey"] as? String].compactMap { $0 }
            let bookmarked = (evt["bookmarked"] as? Bool) ?? true
            if !keys.isEmpty {
                BayaanAnnotationsStore.shared.setBookmarks(
                    verseKeys: keys,
                    bookmarked: bookmarked,
                    rewayahId: store.rewayah
                )
            }

        case "setHighlight":
            let keys = (evt["verseKeys"] as? [String]) ?? [evt["verseKey"] as? String].compactMap { $0 }
            let color = (evt["color"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if !keys.isEmpty {
                BayaanAnnotationsStore.shared.setHighlights(
                    verseKeys: keys,
                    color: color,
                    rewayahId: store.rewayah
                )
            }

        case "saveNote":
            let vk = (evt["verseKey"] as? String) ?? ""
            let keys = (evt["verseKeys"] as? [String]) ?? (vk.isEmpty ? [] : [vk])
            let content = (evt["content"] as? String) ?? ""
            if !vk.isEmpty {
                if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    BayaanAnnotationsStore.shared.deleteNote(forVerse: vk)
                } else {
                    BayaanAnnotationsStore.shared.saveNote(
                        verseKey: vk,
                        verseKeys: keys,
                        content: content,
                        rewayahId: store.rewayah
                    )
                }
            }

        case "playSelection":
            let keys = (evt["verseKeys"] as? [String]) ?? [evt["verseKey"] as? String].compactMap { $0 }
            let firstVK = keys.first ?? "1:1"
            let lastVK = keys.last ?? firstVK
            let p1 = firstVK.split(separator: ":")
            let p2 = lastVK.split(separator: ":")
            let s1 = Int(p1.first ?? "1") ?? 1
            let a1 = Int(p1.last ?? "1") ?? 1
            let s2 = Int(p2.first ?? "1") ?? s1
            let a2 = Int(p2.last ?? "1") ?? a1
            let isRepeat = (evt["openOptions"] as? Bool) ?? false

            if isRepeat || store.selectedRewayatId == nil {
                openPlayerOptions(overrideStartSurah: s1, overrideStartAyah: a1)
            } else {
                store.startAudioPlayback(
                    startSurah: s1,
                    startAyah: a1,
                    endSurah: keys.count > 1 ? s2 : nil,
                    endAyah: keys.count > 1 ? a2 : nil
                )
            }

        case "navigateToVerse":
            if let vk = evt["verseKey"] as? String {
                jumpToVerse(vk, animated: false, flash: true)
            }

        case "openTranslationsSettings":
            let tab = (evt["tab"] as? String) ?? "translations"
            BayaanTranslationsSettingsHost.shared.present(
                raw: store.translationsSettingsPayload(initialTab: tab)
            )

        default:
            break
        }
    }

    private func handlePlayerOptionEvent(_ evt: [String: Any]) {
        guard let type = evt["type"] as? String else { return }
        switch type {
        case "selectReciter":
            if let rid = evt["rewayatId"] as? String {
                let name = (evt["reciterName"] as? String) ?? ""
                store.selectReciter(rewayatId: rid, reciterName: name)
            }

        case "startPlayback":
            let rid = evt["rewayatId"] as? String
            let name = evt["reciterName"] as? String
            let server = evt["serverUrl"] as? String
            let startS = (evt["startSurah"] as? Int) ?? store.currentSurahId
            let startA = (evt["startAyah"] as? Int) ?? 1
            let endS = evt["endSurah"] as? Int
            let endA = evt["endAyah"] as? Int
            let vr = evt["verseRepeat"] as? Int
            let rr = evt["rangeRepeat"] as? Int
            let rate = evt["rate"] as? Double
            store.startAudioPlayback(
                rewayatId: rid,
                reciterName: name,
                serverUrl: server,
                startSurah: startS,
                startAyah: startA,
                endSurah: endS,
                endAyah: endA,
                verseRepeat: vr,
                rangeRepeat: rr,
                rate: rate
            )

        case "setRate":
            if let r = evt["rate"] as? Double {
                store.audioRate = r
                store.persistPref("audioRate", "\(r)")
                BayaanMushafAudioEngine.shared.setRate(Float(r))
            }

        default:
            break
        }
    }

    private func handleAudioStateEvent(_ evt: [String: Any]) {
        guard let type = evt["type"] as? String else { return }
        switch type {
        case "state":
            let st = (evt["playbackState"] as? String) ?? "idle"
            store.playbackState = st
            if st == "idle" {
                store.playingSurah = 0
                store.playingAyah = 0
                store.playingVerseKey = nil
                store.basmalaIntroSurah = nil
            } else {
                if let s = evt["surah"] as? Int, s > 0 { store.playingSurah = s }
                if let a = evt["ayah"] as? Int, a > 0 { store.playingAyah = a }
                if store.playingSurah > 0 && store.playingAyah > 0 {
                    store.playingVerseKey = "\(store.playingSurah):\(store.playingAyah)"
                }
            }
            syncAllUI(rebuildMode: false)

        case "verse":
            let s = (evt["surah"] as? Int) ?? 0
            let a = (evt["ayah"] as? Int) ?? 0
            guard s > 0, a > 0 else { return }
            let vk = "\(s):\(a)"
            store.playingSurah = s
            store.playingAyah = a
            store.playingVerseKey = vk
            store.basmalaIntroSurah = nil

            // Auto-turn Mushaf page when audio advances to a verse on a different page
            let targetPage = BayaanStudyDatabaseHost.shared.pageForVerse(vk)
            if targetPage != store.currentPage {
                jumpToPage(targetPage, explicitSurahId: s, animated: true)
            } else {
                syncRendererProps()
            }
            updateNavigationAndToolbarAppearance()

        case "basmalaIntro":
            store.basmalaIntroSurah = evt["surah"] as? Int
            syncRendererProps()

        default:
            break
        }
    }

    private func handleRecitationSheetEvent(_ evt: [String: Any]) {
        guard let type = evt["type"] as? String else { return }
        switch type {
        case "allow":
            store.hasSeenTilawaIntro = true
            store.persistPref("hasSeenTilawaIntro", "1")
            startTilawaOnCurrentPage()

        case "listenAyah":
            if let s = evt["surah"] as? Int, let a = evt["ayah"] as? Int {
                store.startAudioPlayback(startSurah: s, startAyah: a, endSurah: s, endAyah: a)
            }

        case "showAyah", "openInMushaf":
            if let s = evt["surah"] as? Int, let a = evt["ayah"] as? Int {
                jumpToVerse("\(s):\(a)", animated: false, flash: true)
            } else if let p = evt["page"] as? Int {
                jumpToPage(p, animated: false)
            }

        case "playFromHere":
            if let s = evt["surah"] as? Int, let a = evt["ayah"] as? Int {
                jumpToVerse("\(s):\(a)", animated: false, flash: false)
                store.startAudioPlayback(startSurah: s, startAyah: a)
            }

        default:
            break
        }
    }

    private func handleTranslationsSettingsEvent(_ evt: [String: Any]) {
        guard let type = evt["type"] as? String else { return }
        switch type {
        case "selectTranslation":
            if let id = evt["identifier"] as? String, !id.isEmpty {
                store.selectedTranslationId = id
                store.persistPref("selectedTranslationId", id)
                syncRendererProps()
            }

        case "selectTafseer":
            if let id = evt["identifier"] as? String, !id.isEmpty {
                store.selectedTafseerId = id
                store.persistPref("selectedTafseerId", id)
            }

        case "downloadTranslation":
            if let id = evt["identifier"] as? String, !id.isEmpty {
                downloadTranslationNatively(identifier: id)
            }

        case "downloadTafseer":
            if let id = evt["identifier"] as? String, !id.isEmpty {
                downloadTafseerNatively(identifier: id)
            }

        default:
            break
        }
    }

    // MARK: - 100% Native URLSession + Rust Translation / Tafseer Downloads (Zero RN)

    private func downloadTranslationNatively(identifier: String) {
        guard let url = URL(string: "https://api.alquran.cloud/v1/quran/\(identifier)") else { return }
        BayaanTranslationsSettingsHost.shared.updateProgress(kind: "translation", id: identifier, progress: 15, done: false, failed: false)
        Task.detached(priority: .userInitiated) {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let json = String(data: data, encoding: .utf8),
                      let engine = BayaanCoreEngineHost.shared.ensureEngine()
                else {
                    await MainActor.run {
                        BayaanTranslationsSettingsHost.shared.updateProgress(kind: "translation", id: identifier, progress: 0, done: false, failed: true)
                    }
                    return
                }
                await MainActor.run {
                    BayaanTranslationsSettingsHost.shared.updateProgress(kind: "translation", id: identifier, progress: 75, done: false, failed: false)
                }
                _ = try engine.importTranslationJson(editionId: identifier, json: json)
                await MainActor.run {
                    BayaanTranslationsSettingsHost.shared.updateProgress(kind: "translation", id: identifier, progress: 100, done: true, failed: false)
                }
            } catch {
                await MainActor.run {
                    BayaanTranslationsSettingsHost.shared.updateProgress(kind: "translation", id: identifier, progress: 0, done: false, failed: true)
                }
            }
        }
    }

    private func downloadTafseerNatively(identifier: String) {
        BayaanTranslationsSettingsHost.shared.updateProgress(kind: "tafseer", id: identifier, progress: 1, done: false, failed: false)
        Task.detached(priority: .userInitiated) {
            guard let engine = BayaanCoreEngineHost.shared.ensureEngine() else {
                await MainActor.run {
                    BayaanTranslationsSettingsHost.shared.updateProgress(kind: "tafseer", id: identifier, progress: 0, done: false, failed: true)
                }
                return
            }
            for surah in 1...114 {
                guard let url = URL(string: "https://api.quran.com/api/v4/tafsirs/\(identifier)/by_chapter/\(surah)?per_page=300") else {
                    continue
                }
                do {
                    let (data, response) = try await URLSession.shared.data(from: url)
                    if let http = response as? HTTPURLResponse, http.statusCode == 200,
                       let json = String(data: data, encoding: .utf8) {
                        _ = try? engine.importTafseerChapterJson(editionId: identifier, surah: UInt16(surah), json: json)
                    }
                } catch {}
                if surah % 6 == 0 || surah == 114 {
                    let pct = min(99, Int(round(Double(surah) / 114.0 * 100.0)))
                    await MainActor.run {
                        BayaanTranslationsSettingsHost.shared.updateProgress(kind: "tafseer", id: identifier, progress: pct, done: false, failed: false)
                    }
                }
            }
            await MainActor.run {
                BayaanTranslationsSettingsHost.shared.updateProgress(kind: "tafseer", id: identifier, progress: 100, done: true, failed: false)
            }
        }
    }
}

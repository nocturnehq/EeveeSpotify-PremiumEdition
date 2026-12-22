import AVKit
import EeveeSpotifyC
import MediaPlayer
import Orion
import SwiftUI
import UIKit

// Eevee Home: a reimagined top of the Home tab. A greeting, a "now playing" hero card
// tinted from the current artwork (progress, controls, quick actions), one-tap glass
// tiles for the places people actually go and a row of pinned playlists/albums.
// Spotify's own shelves carry on underneath.
//
// The header lives inside Home's collection view, above its content, so it scrolls with
// the page and leaves Spotify's feed untouched.

struct EeveeHomeGroup: HookGroup {}

private let funkisClass: AnyClass? = NSClassFromString("_TtC19Home_FunkisPageImpl20FunkisViewController")

class EeveeHomePageHook: ClassHook<UIViewController> {
    typealias Group = EeveeHomeGroup
    static let targetName = "_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController"

    func viewDidLayoutSubviews() {
        orig.viewDidLayoutSubviews()
        EeveeHome.install(in: target)
    }
}

func activateEeveeHome() {
    let options = ExtrasOptions.launch
    guard options.eeveeHome, HomeSection.allCases.contains(where: options.shows) else { return }
    guard NSClassFromString(EeveeHomePageHook.targetName) != nil else {
        PremiumDiag.note("eevee home: page class missing")
        return
    }
    Connectivity.start()
    EeveeHomeGroup().activate()
    PremiumDiag.note("eevee home active")
}

enum EeveeHome {
    private static var stateKey: UInt8 = 0
    private static var logged = false

    private final class Install {
        let header = EeveeHomeHeader()
        weak var list: UICollectionView?
        var applied: CGFloat = 0
        var expected: CGFloat?
        var scrolledToTop = false
        var applying = false
        var insetWatch: NSKeyValueObservation?
        let topBlur = TopBlur()
        var offsetWatch: NSKeyValueObservation?
    }

    static func install(in page: UIViewController) {
        guard let root = page.viewIfLoaded,
              let list = root.subviews.first(where: { $0 is UICollectionView }) as? UICollectionView,
              list.bounds.width > 0 else { return }

        let state: Install
        if let existing = objc_getAssociatedObject(page, &stateKey) as? Install {
            state = existing
        } else {
            // Only Home's main feed, not other pages that reuse the same controller.
            var parent = page.parent
            var isHome = false
            while let current = parent {
                if let funkisClass, current.isKind(of: funkisClass) { isHome = true; break }
                parent = current.parent
            }
            guard isHome else { return }
            state = Install()
            objc_setAssociatedObject(page, &stateKey, state, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }

        if state.list !== list {
            state.list = list
            // Spotify also resets the inset outside layout (pull to refresh, the pill bar); putting
            // ours back in the same pass keeps the feed from sliding under the header for a frame.
            // Only the inset is restored from here: this can fire inside Spotify's own collection
            // view updates, where moving the scroll position is not safe.
            state.insetWatch = list.observe(\.contentInset, options: [.new]) { [weak state] list, _ in
                guard let state else { return }
                apply(state, to: list, adjustOffset: false)
            }
            root.insertSubview(state.topBlur, aboveSubview: list)
            state.offsetWatch = list.observe(\.contentOffset) { [weak state] list, _ in
                guard let state else { return }
                state.topBlur.show(list.contentOffset.y + list.adjustedContentInset.top > 8)
            }
            state.header.onHeightChange = { [weak state, weak list] in
                guard let state, let list else { return }
                apply(state, to: list)
            }
        }
        apply(state, to: list)
    }

    private static func apply(_ state: Install, to list: UICollectionView, adjustOffset: Bool = true) {
        guard !state.applying else { return }
        state.applying = true
        defer { state.applying = false }

        let header = state.header
        let height = header.preferredHeight(for: list.bounds.width)

        // Spotify sets its own top inset (for the pill bar); ours goes on top of whatever it chose.
        let current = list.contentInset.top
        let base = state.expected == current ? current - state.applied : current
        let wanted = base + height
        if current != wanted {
            let atTop = list.contentOffset.y <= -list.adjustedContentInset.top + 2
            list.contentInset.top = wanted
            if adjustOffset, atTop || !state.scrolledToTop {
                list.contentOffset.y = -list.adjustedContentInset.top
                state.scrolledToTop = true
            }
        }
        state.applied = height
        state.expected = wanted

        if header.superview !== list {
            header.layer.zPosition = 5
            list.addSubview(header)
        }
        let frame = CGRect(x: 0, y: -height, width: list.bounds.width, height: height)
        if header.frame != frame { header.frame = frame }
        // Down to the bottom of Spotify's filter chips, plus room to fade out.
        let blurFrame = CGRect(x: 0, y: 0, width: list.bounds.width, height: max(0, list.adjustedContentInset.top - height) + 20)
        if state.topBlur.frame != blurFrame { state.topBlur.frame = blurFrame }

        if !logged {
            logged = true
            PremiumDiag.note("eevee home header \(Int(frame.width))x\(Int(height)) in \(NSStringFromClass(type(of: list))), base inset \(base)")
        }
    }
}

// Behind Spotify's pinned filter chips once Home is scrolled, so cards don't show through them.
private final class TopBlur: UIVisualEffectView {
    private let fade = GradientView()
    private var shown = false

    init() {
        super.init(effect: nil)
        isUserInteractionEnabled = false
        fade.gradient.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        fade.gradient.locations = [0, 0.8, 1]
        mask = fade
    }

    required init?(coder: NSCoder) { fatalError() }

    // The effect itself is animated: blur views don't render properly at partial alpha.
    func show(_ on: Bool) {
        guard on != shown else { return }
        shown = on
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.effect = on ? UIBlurEffect(style: .systemThinMaterialDark) : nil
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fade.frame = bounds
    }
}

// MARK: - Style

private enum Style {
    static let margin: CGFloat = 16
    static let green = UIColor(red: 0.12, green: 0.84, blue: 0.38, alpha: 1)
    static let primary = UIColor.white
    static let secondary = UIColor(white: 1, alpha: 0.66)
    static let tertiary = UIColor(white: 1, alpha: 0.45)
    static let hairline = UIColor(white: 1, alpha: 0.12)

    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    // System text styles, scaled with Dynamic Type but capped so the header keeps its shape.
    static func font(_ style: UIFont.TextStyle, _ size: CGFloat, _ weight: UIFont.Weight,
                     rounded: Bool = false, monospacedDigits: Bool = false, max: CGFloat) -> UIFont {
        var font = monospacedDigits ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
                                    : UIFont.systemFont(ofSize: size, weight: weight)
        if rounded, let descriptor = font.fontDescriptor.withDesign(.rounded) {
            font = UIFont(descriptor: descriptor, size: size)
        }
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font, maximumPointSize: max)
    }

    static func spring(_ delay: TimeInterval = 0, _ animations: @escaping () -> Void) {
        guard !reduceMotion else {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: animations)
            return
        }
        UIView.animate(withDuration: 0.55, delay: delay, usingSpringWithDamping: 0.78, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: animations)
    }

    static func symbol(_ name: String, _ size: CGFloat, _ weight: UIImage.SymbolWeight = .bold) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: weight))
    }

    static func time(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }

    // Frames that survive a running transform (press and entrance animations scale views).
    static func place(_ view: UIView, _ frame: CGRect) {
        // Only scroll views keep their origin (it's their scroll position). On a plain view a
        // stray origin shifts every subview sideways, which pushed Home's cards off screen.
        let origin = view is UIScrollView ? view.bounds.origin : .zero
        if origin != view.bounds.origin, !loggedOrigin {
            loggedOrigin = true
            PremiumDiag.note("home: \(type(of: view)) had bounds origin \(view.bounds.origin), reset")
        }
        let bounds = CGRect(origin: origin, size: frame.size)
        if view.bounds != bounds { view.bounds = bounds }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if view.center != center { view.center = center }
    }
}

private var loggedOrigin = false

private enum Haptics {
    static var enabled = true
    private static let selection = UISelectionFeedbackGenerator()
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let notify = UINotificationFeedbackGenerator()

    static func prepare() {
        guard enabled else { return }
        selection.prepare()
        light.prepare()
    }

    static func tap() { if enabled { selection.selectionChanged() } }
    static func soft() { if enabled { light.impactOccurred() } }
    static func firm() { if enabled { medium.impactOccurred() } }
    static func success() { if enabled { notify.notificationOccurred(.success) } }
}

// Artwork accent: the most colourful of the artwork's dominant colours, brightened so it
// reads on a dark glass card. Greyscale covers fall back to a soft white.
private enum Accent {
    static let cache = NSCache<NSURL, UIColor>()

    static func from(_ image: UIImage, key: URL?, done: @escaping (UIColor) -> Void) {
        if let key, let cached = cache.object(forKey: key as NSURL) { done(cached); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let colors = AlbumArtColorExtractor.dominantColors(from: image, count: 4)
            let picked = colors.max { score($0) < score($1) } ?? colors.first
            let accent = picked.map(normalise) ?? Style.green
            if let key { cache.setObject(accent, forKey: key as NSURL) }
            DispatchQueue.main.async { done(accent) }
        }
    }

    private static func score(_ color: UIColor) -> CGFloat {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return s * min(1, b * 1.6)
    }

    private static func normalise(_ color: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.12 { return UIColor(white: 0.92, alpha: 1) }
        return UIColor(hue: h, saturation: min(max(s * 1.1, 0.4), 0.85), brightness: min(max(b, 0.78), 0.96), alpha: 1)
    }
}

// MARK: - Sheets

// Eevee pages opened from Home: in their own navigation stack, with a Done button, dark like Spotify.
private enum EeveeSheet {
    private struct Host<Content: View>: View {
        @Environment(\.presentationMode) private var presentation
        let content: Content

        var body: some View {
            NavigationView {
                content.navigationBarItems(trailing: Button("Done") { presentation.wrappedValue.dismiss() }.font(.body.weight(.semibold)))
            }
            .navigationViewStyle(StackNavigationViewStyle())
        }
    }

    static func make<Content: View>(@ViewBuilder _ content: () -> Content) -> UIViewController {
        let page = UIHostingController(rootView: Host(content: content()))
        page.overrideUserInterfaceStyle = .dark
        return page
    }
}

// MARK: - Header

final class EeveeHomeHeader: UIView {
    var onHeightChange: (() -> Void)?

    private let greeting = UILabel()
    private let sublineIcon = UIImageView()
    private let subline = UILabel()
    private let hero = HeroCard()
    private let sky = SkyBackdrop()
    private let pill = GreetingPill()
    private let bento = BentoHub()
    private let recentsHeader = SectionHeader(title: "Jump back in", action: "See all")
    private let recentsScroll = UIScrollView()
    private var recentCards: [RecentCard] = []
    private let pinnedHeader = SectionHeader(title: "Pinned", action: nil)
    private let pinnedScroll = UIScrollView()
    private var pinnedChips: [PinChip] = []
    private let statsHeader = SectionHeader(title: "Your listening", action: nil)
    private let statsCard = StatsCard()
    private var options = UserDefaults.extrasOptions
    private var ticker: Timer?
    private var ticks = 0
    private var appeared = false
    private var offline = Connectivity.isOffline
    private var lastHeight: CGFloat?

    private static let sectionGap: CGFloat = 24
    private static let headerGap: CGFloat = 10
    private static let maxRecents = 10

    private static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        overrideUserInterfaceStyle = .dark
        Haptics.enabled = options.homeHaptics

        greeting.textColor = Style.primary
        greeting.adjustsFontSizeToFitWidth = true
        greeting.minimumScaleFactor = 0.7
        greeting.accessibilityTraits = .header
        subline.textColor = Style.secondary
        subline.adjustsFontSizeToFitWidth = true
        subline.minimumScaleFactor = 0.8
        sublineIcon.contentMode = .center
        sublineIcon.tintColor = Style.green
        [greeting, sublineIcon, subline].forEach(addSubview)

        hero.onPin = { [weak self] in self?.togglePin() }
        addSubview(hero)

        insertSubview(sky, at: 0)
        addSubview(pill)
        addSubview(bento)
        // The old two-line greeting stays built (its text feeds the pill) but is never shown.
        [greeting, sublineIcon, subline].forEach { $0.isHidden = true }

        for scroll in [recentsScroll, pinnedScroll] {
            scroll.showsHorizontalScrollIndicator = false
            scroll.alwaysBounceHorizontal = true
            scroll.clipsToBounds = false
            scroll.decelerationRate = .fast
        }
        recentsHeader.onAction = {
            Haptics.tap()
            SpotifyNavigator.open("spotify:recently-played")
        }
        [recentsHeader, recentsScroll, pinnedHeader, pinnedScroll, statsHeader, statsCard].forEach(addSubview)

        // Tapping the listening card opens Recently played; holding the greeting opens Home's settings.
        statsCard.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(statsTapped)))
        statsCard.accessibilityTraits.insert(.button)
        greeting.isUserInteractionEnabled = true
        greeting.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(greetingHeld(_:))))
        greeting.accessibilityHint = "Hold to customise Eevee Home"

        applyFonts()
        rebuildPins()
        rebuildRecents()
        statsCard.update(ListeningLog.summary)
        hero.actionsEnabled = options.heroActions
        hero.tintsFromArtwork = options.homeArtworkTint

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(optionsChanged), name: .eeveeExtrasChanged, object: nil)
        center.addObserver(self, selector: #selector(connectivityChanged), name: .eeveeConnectivityChanged, object: nil)
        center.addObserver(self, selector: #selector(listeningChanged), name: .eeveeListeningChanged, object: nil)
        center.addObserver(self, selector: #selector(textSizeChanged), name: UIContentSizeCategory.didChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: UIApplication.didBecomeActiveNotification, object: nil)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        ticker?.invalidate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        ticker?.invalidate()
        ticker = nil
        guard window != nil else { return }
        offline = Connectivity.isOffline
        refresh()
        hero.windowDidChange()
        Haptics.prepare()
        let tick = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            self.refresh()
        }
        tick.tolerance = 0.2
        RunLoop.main.add(tick, forMode: .common)
        ticker = tick
        if !appeared {
            appeared = true
            layoutIfNeeded()
            playEntrance()
        }
    }

    // MARK: Sections

    private var sections: [HomeSection] {
        options.orderedSections.filter { section in
            guard options.shows(section) else { return false }
            switch section {
            case .recents: return !recentCards.isEmpty
            case .pinned: return !pinnedChips.isEmpty
            default: return true
            }
        }
    }

    private func views(of section: HomeSection) -> [UIView] {
        switch section {
        case .greeting: return [pill]
        case .nowPlaying: return [hero]
        case .shortcuts: return [bento]
        case .recents: return [recentsHeader, recentsScroll]
        case .pinned: return [pinnedHeader, pinnedScroll]
        case .stats: return [statsHeader, statsCard]
        }
    }

    private func sectionHeight(_ section: HomeSection, width: CGFloat) -> CGFloat {
        let headed = ceil(SectionHeader.height) + Self.headerGap
        switch section {
        case .greeting: return GreetingPill.height
        case .nowPlaying: return HeroCard.preferredHeight(for: width)
        case .shortcuts: return BentoHub.preferredHeight(for: width)
        case .recents: return headed + RecentCard.height
        case .pinned: return headed + PinChip.height
        case .stats: return headed + StatsCard.preferredHeight
        }
    }

    func preferredHeight(for width: CGFloat) -> CGFloat {
        let content = max(0, width - Style.margin * 2)
        let shown = sections
        var total: CGFloat = 4
        for (index, section) in shown.enumerated() {
            total += sectionHeight(section, width: content)
            if index < shown.count - 1 { total += section == .greeting ? 16 : Self.sectionGap }
        }
        let rounded = ceil(total + 14)
        lastHeight = rounded
        return rounded
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let m = Style.margin
        let w = bounds.width - m * 2
        let shown = sections
        for section in HomeSection.allCases where !shown.contains(section) {
            views(of: section).forEach { $0.isHidden = true }
        }

        var y: CGFloat = 4
        for section in shown {
            let height = sectionHeight(section, width: w)
            views(of: section).forEach { $0.isHidden = false }
            switch section {
            case .greeting: Style.place(pill, CGRect(x: m, y: y, width: w, height: height))
            case .nowPlaying: Style.place(hero, CGRect(x: m, y: y, width: w, height: height))
            case .shortcuts: Style.place(bento, CGRect(x: m, y: y, width: w, height: height))
            case .recents: layoutRow(recentsHeader, recentsScroll, recentCards, y: y, width: w, itemHeight: RecentCard.height, spacing: 12)
            case .pinned: layoutRow(pinnedHeader, pinnedScroll, pinnedChips, y: y, width: w, itemHeight: PinChip.height, spacing: 8)
            case .stats:
                let top = y + ceil(SectionHeader.height) + Self.headerGap
                Style.place(statsHeader, CGRect(x: m, y: y, width: w, height: ceil(SectionHeader.height)))
                Style.place(statsCard, CGRect(x: m, y: top, width: w, height: StatsCard.preferredHeight))
            }
            y += height + (section == .greeting ? 16 : Self.sectionGap)
        }
        // The scene reaches far above the header (pull to refresh shows more sky, never an edge)
        // and fades out a little below it into Spotify's own background.
        sky.frame = CGRect(x: 0, y: -SkyBackdrop.overhang, width: bounds.width, height: bounds.height + SkyBackdrop.overhang + 80)
    }

    private func layoutGreeting(y: CGFloat, width w: CGFloat) {
        let m = Style.margin
        let titleHeight = ceil(greeting.font.lineHeight)
        Style.place(greeting, CGRect(x: m, y: y, width: w, height: titleHeight))
        let lineY = y + titleHeight + 2
        let lineHeight = ceil(subline.font.lineHeight)
        sublineIcon.isHidden = !offline
        let iconWidth: CGFloat = offline ? lineHeight + 2 : 0
        Style.place(sublineIcon, CGRect(x: m, y: lineY, width: lineHeight, height: lineHeight))
        Style.place(subline, CGRect(x: m + iconWidth, y: lineY, width: w - iconWidth, height: lineHeight))
    }

    private func layoutRow(_ header: SectionHeader, _ scroll: UIScrollView, _ items: [UIView],
                           y: CGFloat, width w: CGFloat, itemHeight: CGFloat, spacing: CGFloat) {
        let m = Style.margin
        let headerHeight = ceil(SectionHeader.height)
        Style.place(header, CGRect(x: m, y: y, width: w, height: headerHeight))
        Style.place(scroll, CGRect(x: 0, y: y + headerHeight + Self.headerGap, width: bounds.width, height: itemHeight))
        var x = m
        for item in items {
            let size = item.sizeThatFits(CGSize(width: 240, height: itemHeight))
            Style.place(item, CGRect(x: x, y: 0, width: size.width, height: itemHeight))
            x += size.width + spacing
        }
        scroll.contentSize = CGSize(width: max(bounds.width, x + m - spacing), height: itemHeight)
    }

    // Sections rise into place one after another the first time Home appears.
    private func playEntrance() {
        var delay: TimeInterval = 0
        for section in sections {
            let group = views(of: section)
            for view in group where !view.isHidden {
                view.alpha = 0
                if !Style.reduceMotion { view.transform = CGAffineTransform(translationX: 0, y: 14).scaledBy(x: 0.98, y: 0.98) }
                Style.spring(delay) {
                    view.alpha = 1
                    view.transform = .identity
                }
                if group.count > 3 { delay += 0.025 }
            }
            delay += Style.reduceMotion ? 0 : 0.06
        }
    }

    @objc private func statsTapped() {
        Haptics.tap()
        SpotifyNavigator.open("spotify:recently-played")
    }

    @objc private func greetingHeld(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let presenter = topViewController(from: self) else { return }
        Haptics.firm()
        presenter.present(EeveeSheet.make { ExtrasSettingsView() }, animated: true)
    }

    // MARK: Changes

    @objc private func optionsChanged() {
        let old = options
        options = UserDefaults.extrasOptions
        Haptics.enabled = options.homeHaptics
        hero.actionsEnabled = options.heroActions
        hero.tintsFromArtwork = options.homeArtworkTint
        if old.pinned != options.pinned { rebuildPins() }
        refresh()
        setNeedsLayout()
        heightMayHaveChanged()
    }

    @objc private func connectivityChanged() {
        guard offline != Connectivity.isOffline else { return }
        offline = Connectivity.isOffline
        refresh()
        setNeedsLayout()
        Style.spring { self.layoutIfNeeded() }
    }

    @objc private func listeningChanged() {
        rebuildRecents()
        statsCard.update(ListeningLog.summary)
        setNeedsLayout()
        heightMayHaveChanged()
    }

    @objc private func textSizeChanged() {
        applyFonts()
        bento.applyFonts()
        pill.applyFonts()
        pinnedChips.forEach { $0.applyFonts() }
        recentCards.forEach { $0.applyFonts() }
        [recentsHeader, pinnedHeader, statsHeader].forEach { $0.applyFonts() }
        statsCard.applyFonts()
        hero.applyFonts()
        setNeedsLayout()
        heightMayHaveChanged()
    }

    private func heightMayHaveChanged() {
        let before = lastHeight
        let height = preferredHeight(for: bounds.width)
        guard height != before else { return }
        onHeightChange?()
    }

    private func applyFonts() {
        greeting.font = Style.font(.title1, 26, .bold, max: 34)
        subline.font = Style.font(.footnote, 13, .medium, max: 17)
        sublineIcon.image = Style.symbol("wifi.slash", subline.font.pointSize * 0.85)
    }

    // MARK: Content

    @objc private func refresh() {
        guard window != nil || superview == nil else { return }
        ticks += 1
        if options.homeGreeting {
            let hour = Calendar.current.component(.hour, from: Date())
            let moment = HomeMoment(hour: hour)
            if greeting.text != moment.greeting { greeting.text = moment.greeting }
            let line = offline ? "Offline · your downloads are ready"
                : { () -> String in
                    let summary = ListeningLog.summary
                    return HomeMoment.subline(date: Self.dateFormatter.string(from: Date()), listened: summary.today,
                                              streak: HomeMoment.streak(summary.lastSevenDays))
                }()
            if subline.text != line { subline.text = line }
            pill.set(greeting: moment.greeting, date: Self.shortDate.string(from: Date()), offline: offline, moment: moment)
            if ticks % 60 == 1 { sky.set(moment) }
        }

        if options.homeHero {
            let info = SpotifyPlayback.info
            let pinned = info?.contextURI.map { uri in options.pinned.contains { $0.uri == uri } } ?? false
            hero.update(info, pinned: pinned, timing: info == nil ? nil : SpotifyPlayback.timing)
        }

        // Today's total ticks along while music plays.
        if options.shows(.stats), ticks % 15 == 0 { statsCard.update(ListeningLog.summary) }

        if options.homeTiles { bento.refresh(offline: offline) }
    }

    private func togglePin() {
        guard let info = SpotifyPlayback.info, let uri = info.contextURI, !uri.isEmpty else { return }
        Pins.toggle(uri: uri, title: info.contextTitle ?? info.albumTitle ?? info.title)
    }

    private func rebuildPins() {
        let previous = Set(pinnedChips.map(\.item.uri))
        pinnedChips.forEach { $0.removeFromSuperview() }
        pinnedChips = options.pinned.map { item in
            let chip = PinChip(item)
            pinnedScroll.addSubview(chip)
            // New pins pop in; existing ones just move.
            if appeared, !previous.contains(item.uri) { popIn(chip) }
            return chip
        }
    }

    private func rebuildRecents() {
        let wanted = Array(ListeningLog.recents.prefix(Self.maxRecents))
        guard wanted != recentCards.map(\.entry) else { return }
        let previous = Set(recentCards.map(\.entry.uri))
        let reusable = Dictionary(recentCards.map { ($0.entry.uri, $0) }) { first, _ in first }
        recentCards = wanted.map { entry in
            if let card = reusable[entry.uri], card.entry == entry { return card }
            reusable[entry.uri]?.removeFromSuperview()
            let card = RecentCard(entry)
            recentsScroll.addSubview(card)
            if appeared, !previous.contains(entry.uri) { popIn(card) }
            return card
        }
        let kept = Set(recentCards.map { ObjectIdentifier($0) })
        recentsScroll.subviews.compactMap { $0 as? RecentCard }.filter { !kept.contains(ObjectIdentifier($0)) }.forEach { $0.removeFromSuperview() }
        if appeared { Style.spring { self.layoutIfNeeded() } }
    }

    private func popIn(_ view: UIView) {
        view.alpha = 0
        view.transform = Style.reduceMotion ? .identity : CGAffineTransform(scaleX: 0.7, y: 0.7)
        Style.spring(0.05) {
            view.alpha = 1
            view.transform = .identity
        }
    }
}

// Pin/unpin from anywhere on Home.
private enum Pins {
    static func contains(_ uri: String) -> Bool {
        UserDefaults.extrasOptions.pinned.contains { $0.uri == uri }
    }

    static func toggle(uri: String, title: String) {
        var options = UserDefaults.extrasOptions
        if let index = options.pinned.firstIndex(where: { $0.uri == uri }) {
            options.pinned.remove(at: index)
            Haptics.soft()
        } else {
            options.pinned.insert(PinnedItem(uri: uri, title: title), at: 0)
            Haptics.success()
        }
        UserDefaults.extrasOptions = options
        NotificationCenter.default.post(name: .eeveeExtrasChanged, object: nil)
    }
}

// A section title with an optional trailing link ("See all").
private final class SectionHeader: UIView {
    var onAction: (() -> Void)?
    private let title = UILabel()
    private let button = UIButton(type: .system)

    static var height: CGFloat { titleFont.lineHeight }
    private static var titleFont: UIFont { Style.font(.title3, 20, .bold, rounded: true, max: 26) }

    init(title text: String, action: String?) {
        super.init(frame: .zero)
        title.text = text
        title.textColor = Style.primary
        title.accessibilityTraits = .header
        addSubview(title)
        if let action {
            button.setTitle(action, for: .normal)
            button.tintColor = Style.secondary
            button.addTarget(self, action: #selector(tapped), for: .touchUpInside)
            addSubview(button)
        }
        applyFonts()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        title.font = Self.titleFont
        button.titleLabel?.font = Style.font(.subheadline, 14, .semibold, max: 18)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let buttonWidth = button.superview == nil ? 0 : ceil(button.sizeThatFits(bounds.size).width)
        button.frame = CGRect(x: bounds.width - buttonWidth, y: 0, width: buttonWidth, height: bounds.height)
        title.frame = CGRect(x: 0, y: 0, width: bounds.width - buttonWidth - 8, height: bounds.height)
    }

    @objc private func tapped() { onAction?() }
}

// MARK: - Glass

private func makeGlass(radius: CGFloat) -> UIVisualEffectView {
    let effect: UIVisualEffect
    if #available(iOS 26.0, *) {
        effect = UIGlassEffect(style: .regular)
    } else {
        effect = UIBlurEffect(style: .systemUltraThinMaterialDark)
    }
    let view = UIVisualEffectView(effect: effect)
    view.overrideUserInterfaceStyle = .dark
    view.isUserInteractionEnabled = false
    // Frosted, a touch lighter than Spotify's surfaces, with a fine bright edge.
    view.contentView.backgroundColor = UIColor(white: 1, alpha: 0.06)
    view.layer.borderWidth = 0.75
    view.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
    view.layer.cornerRadius = radius
    view.layer.cornerCurve = .continuous
    // The tint lives in contentView, which glass doesn't round: unrounded, its square corners
    // showed outside every card.
    view.contentView.layer.cornerRadius = radius
    view.contentView.layer.cornerCurve = .continuous
    view.contentView.clipsToBounds = true
    if #available(iOS 26.0, *) {
        view.cornerConfiguration = .uniformCorners(radius: .fixed(radius))
    } else {
        view.layer.cornerRadius = radius
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
    }
    return view
}

private enum ArtworkCache {
    static let cache = NSCache<NSURL, UIImage>()

    static func load(_ url: URL, then done: @escaping (UIImage) -> Void) {
        if let image = cache.object(forKey: url as NSURL) { done(image); return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let image = UIImage(data: data) else { return }
            cache.setObject(image, forKey: url as NSURL)
            DispatchQueue.main.async { done(image) }
        }.resume()
    }
}

private func topViewController(from view: UIView) -> UIViewController? {
    var controller = view.window?.rootViewController
    while let presented = controller?.presentedViewController, !presented.isBeingDismissed { controller = presented }
    return controller
}

// A "go to" menu action that opens a Spotify URI in-app.
private func openAction(_ title: String, subtitle: String?, uri: String, symbol: String) -> UIAction {
    let action = UIAction(title: title, image: UIImage(systemName: symbol)) { _ in
        Haptics.tap()
        SpotifyNavigator.open(uri)
    }
    if #available(iOS 15.0, *), let subtitle, !subtitle.isEmpty { action.subtitle = subtitle }
    return action
}

// MARK: - Small parts

// Three bars that bounce while music plays and settle when it pauses.
private final class EqualizerBars: UIView {
    private let bars = (0..<3).map { _ in CALayer() }
    private var animating: Bool?
    private static let rest: [CGFloat] = [0.45, 0.8, 0.6]

    var color: UIColor = Style.green {
        didSet { bars.forEach { $0.backgroundColor = color.cgColor } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        bars.forEach {
            $0.cornerRadius = 1
            $0.anchorPoint = CGPoint(x: 0.5, y: 1)
            $0.backgroundColor = Style.green.cgColor
            layer.addSublayer($0)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width: CGFloat = 2.5, gap: CGFloat = 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(index) * (width + gap) + width / 2, y: bounds.height)
        }
        CATransaction.commit()
    }

    func set(playing: Bool, force: Bool = false) {
        let animate = playing && !Style.reduceMotion
        guard force || animating != animate else { return }
        animating = animate
        for (index, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            bar.transform = CATransform3DMakeScale(1, Self.rest[index], 1)
            guard animate else { continue }
            let bounce = CABasicAnimation(keyPath: "transform.scale.y")
            bounce.fromValue = 0.25
            bounce.toValue = 1
            bounce.duration = [0.42, 0.55, 0.48][index]
            bounce.autoreverses = true
            bounce.repeatCount = .infinity
            bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bounce.timeOffset = Double(index) * 0.17
            bar.add(bounce, forKey: "bounce")
        }
    }
}

private final class ProgressTrack: UIView {
    private let fill = UIView()
    private(set) var fraction: CGFloat = 0

    var color: UIColor = .white { didSet { fill.backgroundColor = color } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIColor(white: 1, alpha: 0.16)
        fill.backgroundColor = .white
        addSubview(fill)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        fill.layer.cornerRadius = bounds.height / 2
        placeFill()
    }

    private func placeFill() {
        fill.frame = CGRect(x: 0, y: 0, width: max(bounds.height, bounds.width * fraction), height: bounds.height)
        fill.alpha = fraction > 0 ? 1 : 0
    }

    // While playing, each one-second tick glides to the next value so the bar moves continuously.
    func set(_ value: CGFloat, glide: Bool) {
        let value = max(0, min(1, value))
        guard value != fraction else { return }
        let smooth = glide && value > fraction && value - fraction < 0.05
        fraction = value
        if smooth {
            UIView.animate(withDuration: 1, delay: 0, options: [.curveLinear, .beginFromCurrentState, .allowUserInteraction]) {
                self.placeFill()
            }
        } else {
            fill.layer.removeAllAnimations()
            placeFill()
        }
    }
}

private final class PlayButton: UIControl {
    private let disc = UIView()
    private let glyph = UIImageView()
    private var playing: Bool?

    override init(frame: CGRect) {
        super.init(frame: frame)
        disc.backgroundColor = UIColor(white: 1, alpha: 0.24)
        disc.layer.borderWidth = 0.75
        disc.layer.borderColor = UIColor(white: 1, alpha: 0.3).cgColor
        disc.isUserInteractionEnabled = false
        addSubview(disc)
        glyph.tintColor = .white
        glyph.contentMode = .center
        disc.addSubview(glyph)
        isAccessibilityElement = true
        accessibilityTraits = .button
        addTarget(self, action: #selector(down), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(up), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        Style.place(disc, bounds)
        disc.layer.cornerRadius = bounds.height / 2
        Style.place(glyph, CGRect(origin: .zero, size: bounds.size))
    }

    func set(playing: Bool) {
        guard playing != self.playing else { return }
        let first = self.playing == nil
        self.playing = playing
        accessibilityLabel = playing ? "Pause" : "Play"
        let image = Style.symbol(playing ? "pause.fill" : "play.fill", 19, .heavy)
        guard !first, window != nil else {
            glyph.image = image
            return
        }
        // The glyph swaps while shrinking and springs back: a soft morph between play and pause.
        UIView.transition(with: glyph, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.glyph.image = image
        }
        guard !Style.reduceMotion else { return }
        glyph.transform = CGAffineTransform(scaleX: 0.55, y: 0.55)
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 0.6,
                       options: [.allowUserInteraction]) { self.glyph.transform = .identity }
    }

    @objc private func down() {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.disc.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
        }
    }

    @objc private func up() { Style.spring { self.disc.transform = .identity } }
}

private final class CapsuleButton: UIControl {
    private let glass = makeGlass(radius: 22)
    private let icon = UIImageView()
    private let label = UILabel()

    init(title: String, symbol: String, tint: UIColor) {
        super.init(frame: .zero)
        addSubview(glass)
        icon.image = Style.symbol(symbol, 14)
        icon.tintColor = tint
        icon.contentMode = .center
        addSubview(icon)
        label.text = title
        label.textColor = Style.primary
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        addSubview(label)
        applyFonts()
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityTraits = .button
        addTarget(self, action: #selector(down), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(up), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        label.font = Style.font(.subheadline, 14, .semibold, max: 18)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        let text = label.sizeThatFits(CGSize(width: bounds.width - 44, height: bounds.height))
        let total = 18 + 6 + min(ceil(text.width), bounds.width - 44)
        let x = (bounds.width - total) / 2
        icon.frame = CGRect(x: x, y: 0, width: 18, height: bounds.height)
        label.frame = CGRect(x: x + 24, y: 0, width: total - 24, height: bounds.height)
    }

    @objc private func down() {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
        }
    }

    @objc private func up() { Style.spring { self.transform = .identity } }
}

// MARK: - Hero card

private final class HeroContentView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

private final class HeroCard: UIControl {
    var onPin: (() -> Void)?
    var actionsEnabled = true {
        didSet { isContextMenuInteractionEnabled = actionsEnabled }
    }
    var tintsFromArtwork = true {
        didSet { if oldValue != tintsFromArtwork { applyAccent(tintsFromArtwork ? artworkAccent : nil) } }
    }

    private let content = HeroContentView()
    private let surface = UIView()
    private let backdrop = UIImageView()
    private let glass = makeGlass(radius: HeroCard.radius)
    private let wash = CAGradientLayer()
    private let artworkFrame = UIView()
    private let artwork = UIImageView()
    private let emptyGlyph = UIImageView()
    private let bars = EqualizerBars()
    private let overline = UILabel()
    private let title = UILabel()
    private let subtitle = UILabel()
    private let context = UILabel()
    private let pinButton = UIButton(type: .system)
    private let pinGlass = UIView()
    private let progress = ProgressTrack()
    private let elapsed = UILabel()
    private let remaining = UILabel()
    private let playButton = PlayButton()
    private let previousButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let recentsButton = CapsuleButton(title: "Recents", symbol: "clock.arrow.circlepath",
                                              tint: UIColor(red: 0.35, green: 0.62, blue: 1, alpha: 1))
    private let likedButton = CapsuleButton(title: "Liked Songs", symbol: "heart.fill",
                                            tint: UIColor(red: 0.62, green: 0.48, blue: 1, alpha: 1))

    private var current: NowPlayingInfo?
    private var shownPinned: Bool?
    private var shownEmpty: Bool?
    private var shownArtwork: URL?
    private var artworkAccent: UIColor?

    // Cover on the left; title, artist, a waveform scrubber and transport on the right; up next below.
    static let radius: CGFloat = 24
    private static let pad: CGFloat = 14
    private static let transportHeight: CGFloat = 44
    private static let waveHeight: CGFloat = 26
    private static var titleFont: UIFont { Style.font(.headline, 16, .semibold, max: 19) }
    private static var subtitleFont: UIFont { Style.font(.footnote, 13, .regular, max: 16) }
    // Tall enough for a two-line title, the artist, the waveform row and the transport at any text size.
    private static var artSide: CGFloat {
        max(118, ceil(titleFont.lineHeight) * 2 + 2 + ceil(subtitleFont.lineHeight) + 5 + waveHeight + 6 + transportHeight)
    }
    static let upNextHeight: CGFloat = 54

    static func preferredHeight(for width: CGFloat) -> CGFloat {
        pad + artSide + pad + upNextHeight
    }

    private let waveform = WaveformView()
    private let output = OutputPill()
    private let upNext = UpNextStrip()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 6)

        // Keep the background and controls in one rounded coordinate space. Native
        // glass lenses may draw past their frames; the card owns their visible bounds.
        content.layer.cornerRadius = Self.radius
        content.layer.cornerCurve = .continuous
        content.clipsToBounds = true
        addSubview(content)

        surface.isUserInteractionEnabled = false
        surface.layer.cornerRadius = Self.radius
        surface.layer.cornerCurve = .continuous
        surface.layer.borderWidth = 1 / UIScreen.main.scale
        surface.layer.borderColor = Style.hairline.cgColor
        surface.clipsToBounds = true
        surface.backgroundColor = UIColor(white: 0.1, alpha: 1)
        content.addSubview(surface)

        backdrop.contentMode = .scaleAspectFill
        backdrop.clipsToBounds = true
        // Only a hint of the cover's colour: at full strength it turned the card muddy.
        backdrop.alpha = 0.4
        surface.addSubview(backdrop)
        surface.addSubview(glass)
        wash.startPoint = CGPoint(x: 0, y: 0)
        wash.endPoint = CGPoint(x: 1, y: 1)
        surface.layer.addSublayer(wash)

        artworkFrame.isUserInteractionEnabled = false
        artworkFrame.layer.shadowColor = UIColor.black.cgColor
        artworkFrame.layer.shadowOpacity = 0.35
        artworkFrame.layer.shadowRadius = 10
        artworkFrame.layer.shadowOffset = CGSize(width: 0, height: 6)
        content.addSubview(artworkFrame)
        artwork.contentMode = .scaleAspectFill
        artwork.clipsToBounds = true
        artwork.layer.cornerRadius = 14
        artwork.layer.cornerCurve = .continuous
        artwork.backgroundColor = UIColor(white: 1, alpha: 0.08)
        artworkFrame.addSubview(artwork)
        emptyGlyph.contentMode = .center
        emptyGlyph.image = Style.symbol("music.note", 30, .semibold)
        emptyGlyph.tintColor = Style.green
        artwork.addSubview(emptyGlyph)

        content.addSubview(bars)
        overline.textColor = Style.secondary
        title.textColor = Style.primary
        subtitle.textColor = Style.secondary
        context.textColor = Style.tertiary
        elapsed.textColor = Style.tertiary
        remaining.textColor = Style.tertiary
        remaining.textAlignment = .right
        [elapsed, remaining].forEach { $0.adjustsFontSizeToFitWidth = true }
        [overline, title, subtitle, context, elapsed, remaining].forEach {
            $0.isUserInteractionEnabled = false
            content.addSubview($0)
        }
        content.addSubview(progress)
        waveform.seeks = true
        content.addSubview(waveform)
        content.addSubview(output)
        content.addSubview(upNext)

        playButton.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        content.addSubview(playButton)
        configure(previousButton, "backward.end.fill", label: "Previous", action: #selector(previousTapped))
        configure(nextButton, "forward.end.fill", label: "Next", action: #selector(nextTapped))

        pinGlass.isUserInteractionEnabled = false
        pinGlass.backgroundColor = UIColor(white: 1, alpha: 0.1)
        pinGlass.layer.cornerRadius = 16
        content.addSubview(pinGlass)
        pinButton.tintColor = Style.primary
        pinButton.addTarget(self, action: #selector(pinTapped), for: .touchUpInside)
        content.addSubview(pinButton)

        recentsButton.addTarget(self, action: #selector(recentsTapped), for: .touchUpInside)
        likedButton.addTarget(self, action: #selector(likedTapped), for: .touchUpInside)
        content.addSubview(recentsButton)
        content.addSubview(likedButton)

        applyFonts()
        applyAccent(nil)
        isContextMenuInteractionEnabled = actionsEnabled
        addTarget(self, action: #selector(cardTapped), for: .touchUpInside)
        addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(pressUp), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) { fatalError() }

    private func configure(_ button: UIButton, _ symbol: String, label: String, action: Selector) {
        button.setImage(Style.symbol(symbol, 13, .bold), for: .normal)
        button.tintColor = Style.primary
        button.backgroundColor = UIColor(white: 1, alpha: 0.12)
        button.layer.cornerRadius = 17
        button.layer.borderWidth = 0.75
        button.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        button.accessibilityLabel = label
        button.addTarget(self, action: action, for: .touchUpInside)
        content.addSubview(button)
    }

    func applyFonts() {
        overline.font = Style.font(.caption2, 11, .bold, max: 14)
        title.font = Self.titleFont
        title.numberOfLines = 2
        subtitle.font = Self.subtitleFont
        context.font = Style.font(.footnote, 12, .medium, max: 15)
        elapsed.font = Style.font(.caption2, 11, .semibold, monospacedDigits: true, max: 13)
        remaining.font = elapsed.font
        recentsButton.applyFonts()
        likedButton.applyFonts()
        setNeedsLayout()
    }

    func windowDidChange() {
        bars.set(playing: current.map { !$0.isPaused } ?? false, force: true)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let pad = Self.pad
        Style.place(content, bounds)
        let cardBounds = content.bounds
        surface.frame = cardBounds
        // Oversized and blurred behind the glass, so the cover reads as colour, not as a picture.
        backdrop.frame = surface.bounds.insetBy(dx: -bounds.width * 0.3, dy: -bounds.height * 0.3)
        glass.frame = surface.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wash.frame = surface.bounds
        CATransaction.commit()
        layer.shadowPath = UIBezierPath(roundedRect: bounds.insetBy(dx: 12, dy: 14), cornerRadius: Self.radius).cgPath

        let side = Self.artSide
        artworkFrame.frame = CGRect(x: pad, y: pad, width: side, height: side)
        artwork.frame = artworkFrame.bounds
        emptyGlyph.frame = artwork.bounds
        artworkFrame.layer.shadowPath = UIBezierPath(roundedRect: artworkFrame.bounds, cornerRadius: 14).cgPath

        let x = artworkFrame.frame.maxX + 14
        let w = max(0, bounds.width - x - pad)
        // Title (up to two lines, never cut mid-word if it fits), then "artist · from playlist".
        let titleHeight = min(ceil(title.font.lineHeight) * 2, ceil(title.sizeThatFits(CGSize(width: w, height: 100)).height))
        title.frame = CGRect(x: x, y: pad, width: w, height: titleHeight)
        let subtitleHeight = ceil(subtitle.font.lineHeight)
        subtitle.frame = CGRect(x: x, y: title.frame.maxY + 2, width: w, height: subtitleHeight)

        // Bottom of the right column: transport row, with the waveform and times just above it.
        let rowHeight = Self.transportHeight
        let rowY = artworkFrame.frame.maxY - rowHeight
        let round: CGFloat = 34, inset = (rowHeight - round) / 2
        previousButton.frame = CGRect(x: x, y: rowY + inset, width: round, height: round)
        Style.place(playButton, CGRect(x: previousButton.frame.maxX + 8, y: rowY, width: rowHeight, height: rowHeight))
        nextButton.frame = CGRect(x: x + round + 8 + rowHeight + 8, y: rowY + inset, width: round, height: round)
        output.frame = CGRect(x: bounds.width - pad - round, y: rowY + inset, width: round, height: round)
        // Elapsed, waveform and remaining share one line, clear of the artist above.
        let timeWidth = ceil(("-00:00" as NSString).size(withAttributes: [.font: elapsed.font as Any]).width)
        let waveY = rowY - 6 - Self.waveHeight
        elapsed.frame = CGRect(x: x, y: waveY, width: timeWidth, height: Self.waveHeight)
        remaining.frame = CGRect(x: x + w - timeWidth, y: waveY, width: timeWidth, height: Self.waveHeight)
        waveform.frame = CGRect(x: x + timeWidth + 6, y: waveY, width: max(0, w - (timeWidth + 6) * 2), height: Self.waveHeight)

        upNext.frame = CGRect(x: 0, y: bounds.height - Self.upNextHeight, width: bounds.width, height: Self.upNextHeight)

        // Not part of this layout (the long-press menu still pins).
        for view in [overline, context, bars, pinButton, pinGlass, progress, recentsButton, likedButton] as [UIView] { view.isHidden = true }
        let empty = current == nil
        for view in [previousButton, waveform, elapsed, remaining, output] as [UIView] { view.isHidden = empty }
    }

    func update(_ info: NowPlayingInfo?, pinned: Bool, timing: (position: Double, duration: Double)?) {
        updateProgress(info, timing)
        // Without a cover yet, keep checking: the lock screen's one can arrive a moment later.
        if info == current, pinned == shownPinned, shownEmpty == (info == nil), info == nil || shownArtwork != nil { return }
        let wasEmpty = shownEmpty
        let wasPinned = shownPinned
        current = info
        shownPinned = pinned
        shownEmpty = info == nil
        let empty = info == nil

        for view in [playButton, nextButton, progress] as [UIView] { view.isHidden = empty }
        emptyGlyph.isHidden = !empty
        setNeedsLayout()
        pinButton.setImage(Style.symbol(pinned ? "pin.fill" : "pin", 13), for: .normal)
        pinButton.accessibilityLabel = pinned ? "Unpin from Home" : "Pin to Home"
        if let wasPinned, wasPinned != pinned, !Style.reduceMotion {
            pinButton.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
            Style.spring { self.pinButton.transform = .identity }
        }

        guard let info else {
            overline.text = "READY WHEN YOU ARE"
            title.text = "Nothing playing"
            subtitle.text = "Tap to open your recents"
            context.text = nil
            artwork.image = nil
            shownArtwork = nil
            artworkAccent = nil
            if wasEmpty != true {
                UIView.transition(with: backdrop, duration: 0.3, options: .transitionCrossDissolve) { self.backdrop.image = nil }
                applyAccent(nil)
                setNeedsLayout()
            }
            return
        }

        overline.text = info.isPaused ? "PAUSED" : (info.isSpokenWord ? "LISTENING" : "NOW PLAYING")
        title.text = info.title
        subtitle.text = [info.artist, (info.contextTitle ?? info.albumTitle).map { "from \($0)" }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        context.text = nil
        waveform.seed(info.trackURI ?? info.title)
        nextButton.menu = PlaybackRules.blockMenu(for: info)
        playButton.set(playing: !info.isPaused)
        bars.set(playing: !info.isPaused)
        if wasEmpty != false { setNeedsLayout() }

        if let url = info.artworkURL {
            guard url != shownArtwork else { return }
            shownArtwork = url
            ArtworkCache.load(url) { [weak self] image in
                guard let self, self.shownArtwork == url else { return }
                self.show(image, key: url)
            }
        } else if let image = SpotifyPlayback.lockScreenArtwork {
            let key = URL(string: "lockscreen:" + (info.title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))
            guard key != shownArtwork else { return }
            shownArtwork = key
            show(image, key: nil)
        } else if shownArtwork != nil {
            // No cover for this track: don't keep showing the previous one.
            shownArtwork = nil
            artwork.image = nil
            backdrop.image = nil
        }
    }

    private func updateProgress(_ info: NowPlayingInfo?, _ timing: (position: Double, duration: Double)?) {
        upNext.update(info == nil ? nil : SpotifyPlayback.upNext())
        guard let info, let timing, timing.duration > 0 else {
            progress.set(0, glide: false)
            if elapsed.text != nil { elapsed.text = nil; remaining.text = nil }
            return
        }
        progress.set(CGFloat(timing.position / timing.duration), glide: !info.isPaused)
        waveform.set(progress: CGFloat(timing.position / timing.duration))
        waveform.set(song: info.trackURI, duration: timing.duration)
        output.refresh()
        elapsed.text = Style.time(timing.position)
        remaining.text = "-" + Style.time(timing.duration - timing.position)
        elapsed.accessibilityLabel = "\(Style.time(timing.position)) of \(Style.time(timing.duration))"
    }

    private func show(_ image: UIImage, key: URL?) {
        UIView.transition(with: artwork, duration: 0.35, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.artwork.image = image
        }
        UIView.transition(with: backdrop, duration: 0.5, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.backdrop.image = image
        }
        Accent.from(image, key: key) { [weak self] color in
            guard let self else { return }
            self.artworkAccent = color
            if self.tintsFromArtwork { self.applyAccent(color) }
        }
    }

    private func applyAccent(_ color: UIColor?) {
        let color = color ?? Style.green
        let strong = tintsFromArtwork && artworkAccent != nil
        let colors = [color.withAlphaComponent(strong ? 0.22 : 0.10).cgColor,
                      color.withAlphaComponent(0.04).cgColor,
                      UIColor.black.withAlphaComponent(0.45).cgColor]
        let fade = CABasicAnimation(keyPath: "colors")
        fade.fromValue = wash.colors
        fade.toValue = colors
        fade.duration = 0.6
        wash.colors = colors
        wash.add(fade, forKey: "colors")
        bars.color = color
        progress.color = color
    }

    // MARK: Actions

    @objc private func playTapped() {
        Haptics.firm()
        SpotifyPlayback.togglePause()
        guard let info = current else { return }
        // Flip right away; the next tick confirms Spotify's real state.
        playButton.set(playing: info.isPaused)
        bars.set(playing: info.isPaused)
    }

    @objc private func previousTapped() { Haptics.soft(); SpotifyPlayback.previous() }
    @objc private func nextTapped() { Haptics.soft(); SpotifyPlayback.next() }
    @objc private func pinTapped() { onPin?() }
    @objc private func recentsTapped() { Haptics.tap(); SpotifyNavigator.open("spotify:recently-played") }
    @objc private func likedTapped() { Haptics.tap(); SpotifyNavigator.open("spotify:collection:tracks") }

    @objc private func cardTapped() {
        Haptics.tap()
        // Like the mini player: open the full player. The playlist/album is in the long-press menu,
        // and offline it often can't load anyway.
        SpotifyNavigator.open(current == nil ? "spotify:recently-played" : "spotify:now-playing")
    }

    @objc private func pressDown() {
        UIView.animate(withDuration: 0.15, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
        }
    }

    @objc private func pressUp() { Style.spring { self.transform = .identity } }

    // MARK: Quick actions (long press)

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard actionsEnabled, let info = current else { return nil }
        // Holding these does something of their own.
        guard !([waveform, nextButton] as [UIView]).contains(where: { $0.point(inside: convert(location, to: $0), with: nil) }) else { return nil }
        let pinned = shownPinned ?? false
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            var share: [UIMenuElement] = []
            if let uri = info.trackURI, let link = SpotifyNavigator.webLink(uri) {
                share.append(UIAction(title: "Share Song", image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    self?.share(link, text: "\(info.title) · \(info.artist)")
                })
                share.append(UIAction(title: "Copy Song Link", image: UIImage(systemName: "link")) { _ in
                    UIPasteboard.general.url = link
                    Haptics.success()
                })
            }
            share.append(UIAction(title: "Copy Song & Artist", image: UIImage(systemName: "doc.on.doc")) { _ in
                UIPasteboard.general.string = "\(info.title) - \(info.artist)"
                Haptics.success()
            })
            var go: [UIMenuElement] = []
            if let uri = info.artistURI {
                go.append(openAction("Go to Artist", subtitle: info.artist, uri: uri, symbol: "person.crop.circle"))
            }
            if let uri = info.albumURI {
                go.append(openAction("Go to Album", subtitle: info.albumTitle, uri: uri, symbol: "square.stack"))
            }
            if let uri = info.contextURI, !uri.isEmpty, uri != info.albumURI {
                go.append(openAction("Open \(info.contextTitle ?? "Playlist")", subtitle: nil, uri: uri, symbol: "music.note.list"))
            }
            if let uri = info.trackURI, let radio = SpotifyShortcutRoutes.radio(forTrack: uri) {
                go.append(openAction("Song Radio", subtitle: info.title, uri: radio, symbol: "dot.radiowaves.left.and.right"))
            }
            go.append(openAction("Queue", subtitle: nil, uri: "spotify:internal:now-playing-queue", symbol: "list.bullet"))
            var more: [UIMenuElement] = []
            if let uri = info.contextURI, !uri.isEmpty {
                more.append(UIAction(title: pinned ? "Unpin from Home" : "Pin to Home",
                                     image: UIImage(systemName: pinned ? "pin.slash" : "pin")) { _ in self?.onPin?() })
            }
            let sections = [share, go, more].filter { !$0.isEmpty }.map {
                UIMenu(title: "", options: .displayInline, children: $0)
            }
            return UIMenu(title: "", children: sections)
        }
    }

    private func share(_ link: URL, text: String) {
        guard let presenter = topViewController(from: self) else { return }
        let sheet = UIActivityViewController(activityItems: [text, link], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = self
        sheet.popoverPresentationController?.sourceRect = bounds
        presenter.present(sheet, animated: true)
    }
}

// MARK: - Sky

// A soft time-of-day scene behind the top of Home: sky, layered hills and mist, drawn in code
// (no image assets), fading out into Spotify's own dark background below the header.
private final class SkyBackdrop: UIView {
    static let overhang: CGFloat = 900
    private let sky = CAGradientLayer()
    private let sun = CAGradientLayer()
    private let ridges = (0..<5).map { _ in CAShapeLayer() }
    private let mists = (0..<5).map { _ in CAGradientLayer() }
    private let fade = CAGradientLayer()
    private var moment: HomeMoment.Kind?
    private var haze = UIColor.gray
    private var near = UIColor.black

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.addSublayer(sky)
        sun.type = .radial
        sun.startPoint = CGPoint(x: 0.5, y: 0.5)
        sun.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(sun)
        // Far ridges first; a band of mist sits on top of each so the valleys look foggy.
        for (ridge, mist) in zip(ridges, mists) {
            layer.addSublayer(ridge)
            layer.addSublayer(mist)
        }
        // Transparent at the bottom so the feed's own background takes over without a seam.
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        fade.locations = [0, 0.8, 1]
        layer.mask = fade
        set(HomeMoment(hour: Calendar.current.component(.hour, from: Date())))
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }

    private static func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }

    func set(_ now: HomeMoment) {
        guard now.kind != moment else { return }
        moment = now.kind
        // Sky top, sky middle, horizon glow, sun colour, far haze, nearest hills.
        let p: (UIColor, UIColor, UIColor, UIColor, UIColor, UIColor)
        switch now.kind {
        case .morning:
            p = (Self.rgb(0.36, 0.45, 0.62), Self.rgb(0.70, 0.66, 0.70), Self.rgb(0.99, 0.80, 0.58), Self.rgb(1, 0.86, 0.6),
                 Self.rgb(0.55, 0.56, 0.62), Self.rgb(0.10, 0.13, 0.12))
        case .afternoon:
            p = (Self.rgb(0.26, 0.47, 0.74), Self.rgb(0.55, 0.70, 0.86), Self.rgb(0.86, 0.90, 0.92), Self.rgb(1, 0.97, 0.88),
                 Self.rgb(0.50, 0.60, 0.66), Self.rgb(0.09, 0.14, 0.11))
        case .evening:
            p = (Self.rgb(0.22, 0.22, 0.42), Self.rgb(0.62, 0.42, 0.52), Self.rgb(0.98, 0.58, 0.38), Self.rgb(1, 0.66, 0.4),
                 Self.rgb(0.42, 0.34, 0.44), Self.rgb(0.09, 0.08, 0.12))
        case .night:
            p = (Self.rgb(0.03, 0.05, 0.13), Self.rgb(0.08, 0.11, 0.24), Self.rgb(0.20, 0.24, 0.40), Self.rgb(0.85, 0.88, 1),
                 Self.rgb(0.16, 0.19, 0.30), Self.rgb(0.03, 0.04, 0.07))
        }
        sky.colors = [p.0.cgColor, p.1.cgColor, p.2.cgColor]
        let glow: CGFloat = now.kind == .night ? 0.25 : now.kind == .afternoon ? 0.35 : 0.75
        sun.colors = [p.3.withAlphaComponent(glow).cgColor, p.3.withAlphaComponent(glow * 0.35).cgColor, p.3.withAlphaComponent(0).cgColor]
        sun.locations = [0, 0.25, 1]
        haze = p.4
        near = p.5
        for (index, ridge) in ridges.enumerated() {
            // Atmospheric perspective: far ridges fade into the haze, near ones go dark.
            let t = CGFloat(index) / CGFloat(ridges.count - 1)
            ridge.fillColor = Self.mix(Self.mix(p.4, p.2, 0.25), p.5, pow(t, 0.8)).cgColor
        }
        let mistWhite = UIColor(white: now.kind == .night ? 0.6 : 0.95, alpha: 1)
        for (index, mist) in mists.enumerated() {
            let strength: CGFloat = (now.kind == .night ? 0.10 : 0.32) * (1 - CGFloat(index) * 0.14)
            mist.colors = [mistWhite.withAlphaComponent(0).cgColor, mistWhite.withAlphaComponent(strength).cgColor,
                           mistWhite.withAlphaComponent(0).cgColor]
            mist.locations = [0, 0.55, 1]
        }
        setNeedsLayout()
    }

    // A ridge line from a few layered sines; the same index always gives the same mountains.
    private static func height(_ x: CGFloat, _ index: Int, _ w: CGFloat) -> CGFloat {
        let s = CGFloat(index) * 1.7 + 0.4
        let u = x / max(w, 1) * .pi * 2
        return 34 * sin(u * 0.9 + s) + 18 * sin(u * 2.3 + s * 2.1) + 7 * sin(u * 6.1 + s * 3.7) + 4 * sin(u * 13 + s)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let w = bounds.width, h = bounds.height
        // The horizon sits behind the player card: plenty of sky above the header for pull-down.
        let horizon = Self.overhang + 250
        sky.frame = CGRect(x: 0, y: 0, width: w, height: horizon + 60)
        sky.locations = [0, NSNumber(value: Double((horizon - 260) / (horizon + 60))), 1]
        let sunSide: CGFloat = 520
        sun.frame = CGRect(x: w * 0.72 - sunSide / 2, y: horizon - sunSide / 2 - 30, width: sunSide, height: sunSide)

        for (index, ridge) in ridges.enumerated() {
            let base = horizon - 30 + CGFloat(index) * 62
            let scale = 0.7 + CGFloat(index) * 0.22
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 0, y: h))
            var x: CGFloat = 0
            var points: [CGPoint] = []
            while x <= w + 6 {
                points.append(CGPoint(x: x, y: base - Self.height(x, index, w) * scale))
                x += 6
            }
            points.forEach { path.addLine(to: $0) }
            // Pine silhouettes along the two nearest ridges.
            if index >= ridges.count - 2 {
                let step: CGFloat = index == ridges.count - 1 ? 9 : 13
                let tall: CGFloat = index == ridges.count - 1 ? 26 : 16
                var tx: CGFloat = 3
                var i = 0
                while tx < w {
                    let y = base - Self.height(tx, index, w) * scale + 2
                    let jitter = CGFloat((i * 37 + index * 11) % 9) / 9
                    let th = tall * (0.55 + jitter * 0.6)
                    let tw = th * 0.32
                    path.move(to: CGPoint(x: tx - tw, y: y))
                    path.addLine(to: CGPoint(x: tx, y: y - th))
                    path.addLine(to: CGPoint(x: tx + tw, y: y))
                    path.close()
                    tx += step * (0.7 + jitter)
                    i += 1
                }
                path.move(to: CGPoint(x: w, y: h))
            }
            path.addLine(to: CGPoint(x: w, y: h))
            path.addLine(to: CGPoint(x: 0, y: h))
            path.close()
            ridge.frame = bounds
            ridge.path = path.cgPath
            ridge.fillRule = .nonZero
            mists[index].frame = CGRect(x: 0, y: base - 40, width: w, height: 70)
        }
        fade.frame = bounds
        CATransaction.commit()
    }
}

// MARK: - Greeting pill

private final class GreetingPill: UIView {
    static let height: CGFloat = 44
    private let glass = makeGlass(radius: 22)
    private let symbol = UIImageView()
    private let label = UILabel()
    private let search = UIButton(type: .system)
    private let settings = UIButton(type: .system)
    private let bell = UIButton(type: .system)
    private let bellGlass = makeGlass(radius: 22)
    private let searchGlass = makeGlass(radius: 22)
    private let settingsGlass = makeGlass(radius: 22)

    override init(frame: CGRect) {
        super.init(frame: frame)
        [glass, searchGlass, bellGlass, settingsGlass].forEach(addSubview)
        symbol.contentMode = .center
        addSubview(symbol)
        label.textColor = Style.primary
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        addSubview(label)
        for (button, name, title) in [(search, "magnifyingglass", "Search"), (bell, "bell", "What's new"), (settings, "gearshape", "Eevee Home settings")] {
            button.setImage(Style.symbol(name, 16, .semibold), for: .normal)
            button.tintColor = Style.primary
            button.accessibilityLabel = title
            addSubview(button)
        }
        search.addTarget(self, action: #selector(searchTapped), for: .touchUpInside)
        settings.addTarget(self, action: #selector(settingsTapped), for: .touchUpInside)
        bell.addTarget(self, action: #selector(bellTapped), for: .touchUpInside)
        applyFonts()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        label.font = Style.font(.subheadline, 15, .semibold, max: 18)
        setNeedsLayout()
    }

    private var greeting = ""
    private var detail = ""
    private var shownText: NSAttributedString?

    func set(greeting: String, date: String, offline: Bool, moment: HomeMoment) {
        if self.greeting != greeting || detail != (offline ? "Offline" : date) {
            self.greeting = greeting
            detail = offline ? "Offline" : date
            setNeedsLayout()
        }
        accessibilityLabel = "\(greeting) · \(detail)"
        let name = offline ? "wifi.slash" : moment.symbol
        symbol.image = Style.symbol(name, 13, .semibold)?.withRenderingMode(.alwaysOriginal)
            .withTintColor(offline ? Style.secondary : UIColor(red: 1, green: 0.8, blue: 0.4, alpha: 1))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Self.height
        settingsGlass.frame = CGRect(x: bounds.width - side, y: 0, width: side, height: side)
        bellGlass.frame = settingsGlass.frame.offsetBy(dx: -side - 8, dy: 0)
        searchGlass.frame = bellGlass.frame.offsetBy(dx: -side - 8, dy: 0)
        settings.frame = settingsGlass.frame
        bell.frame = bellGlass.frame
        search.frame = searchGlass.frame
        let room = bounds.width - side * 3 - 32
        let text = NSMutableAttributedString(string: greeting, attributes: [.foregroundColor: Style.primary, .font: label.font as Any])
        let full = NSMutableAttributedString(attributedString: text)
        full.append(NSAttributedString(string: " · " + detail, attributes: [.foregroundColor: Style.secondary, .font: label.font as Any]))
        // The date is left out rather than cut to "Su…" when it doesn't fit.
        let shown = ceil(full.size().width) + 53 <= room ? full : text
        if shownText != shown {
            shownText = shown
            label.attributedText = shown
        }
        let pillWidth = min(room, ceil(shown.size().width) + 53)
        glass.frame = CGRect(x: 0, y: 0, width: max(120, pillWidth), height: side)
        symbol.frame = CGRect(x: 14, y: 0, width: 18, height: side)
        label.frame = CGRect(x: 38, y: 0, width: glass.frame.width - 52, height: side)
    }

    @objc private func searchTapped() { Haptics.tap(); SpotifyNavigator.open("spotify:search") }
    @objc private func bellTapped() { Haptics.tap(); SpotifyNavigator.open("spotify:notification-center") }
    @objc private func settingsTapped() {
        Haptics.tap()
        presentEevee(from: self) { ExtrasSettingsView() }
    }
}

private func presentEevee<Content: View>(from view: UIView, @ViewBuilder _ content: () -> Content) {
    guard let presenter = topViewController(from: view) else { return }
    presenter.present(EeveeSheet.make(content), animated: true)
}

// MARK: - Bento hub

// A glass card: title, subtitle, an optional drawing on top, tap and long-press actions.
private final class BentoCard: UIControl {
    let glass = makeGlass(radius: 22)
    private let wash = CAGradientLayer()
    // Title and subtitle at the top (beside a round glyph), the drawing below; `footer` is kept free under it.
    var titleFirst = false
    var footer: CGFloat = 0
    var tint: UIColor? {
        didSet { wash.colors = tint.map { [$0.withAlphaComponent(0.34).cgColor, $0.withAlphaComponent(0.08).cgColor] } }
    }
    let title = UILabel()
    let subtitle = UILabel()
    var accessory: UIView? {
        didSet { oldValue?.removeFromSuperview(); if let accessory { accessory.isUserInteractionEnabled = false; insertSubview(accessory, aboveSubview: glass) } }
    }
    var onTap: (() -> Void)?
    var menu: (() -> UIMenu?)? {
        didSet { isContextMenuInteractionEnabled = menu != nil }
    }
    var menuOnTap = false {
        didSet { showsMenuAsPrimaryAction = menuOnTap }
    }

    init(title text: String) {
        super.init(frame: .zero)
        addSubview(glass)
        wash.startPoint = CGPoint(x: 0, y: 0)
        wash.endPoint = CGPoint(x: 1, y: 1)
        glass.contentView.layer.insertSublayer(wash, at: 0)
        title.text = text
        title.textColor = Style.primary
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.8
        subtitle.textColor = Style.secondary
        subtitle.numberOfLines = 2
        [title, subtitle].forEach { $0.isUserInteractionEnabled = false; addSubview($0) }
        isAccessibilityElement = true
        accessibilityTraits = .button
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(pressUp), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        applyFonts()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        title.font = Style.font(.subheadline, 15, .semibold, max: 18)
        subtitle.font = Style.font(.caption1, 12, .regular, max: 14)
        setNeedsLayout()
    }

    func setSubtitle(_ text: String?) {
        guard subtitle.text != text else { return }
        subtitle.text = text
        accessibilityLabel = [title.text, text].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }

    // Text sits at the bottom; the accessory fills what's above it.
    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wash.frame = bounds
        CATransaction.commit()
        let pad: CGFloat = 12
        if titleFirst { return layoutTitleFirst(pad: pad) }
        // A round glyph that doesn't fit above the title (short cards) sits beside it instead of on it.
        let glyphSide: CGFloat = 34
        let textTop = bounds.height - pad - ceil(title.font.lineHeight) - (subtitle.text == nil ? 0 : ceil(subtitle.font.lineHeight) + 1)
        let inline = accessory is GlyphHolder && textTop - pad - 6 < glyphSide
        let textX = inline ? pad + glyphSide + 10 : pad
        let textWidth = bounds.width - textX - pad
        let subtitleHeight = subtitle.text == nil ? 0 : ceil(subtitle.sizeThatFits(CGSize(width: textWidth, height: 40)).height)
        let titleHeight = ceil(title.font.lineHeight)
        subtitle.frame = CGRect(x: textX, y: bounds.height - pad - subtitleHeight, width: textWidth, height: subtitleHeight)
        title.frame = CGRect(x: textX, y: subtitle.frame.minY - titleHeight - (subtitleHeight > 0 ? 1 : 0), width: textWidth, height: titleHeight)
        if inline {
            let textMid = (title.frame.minY + subtitle.frame.maxY) / 2
            accessory?.frame = CGRect(x: pad, y: textMid - glyphSide / 2, width: glyphSide, height: glyphSide)
        } else {
            accessory?.frame = CGRect(x: pad, y: pad, width: bounds.width - pad * 2, height: max(0, title.frame.minY - pad - 6))
        }
    }

    private func layoutTitleFirst(pad: CGFloat) {
        let glyph = accessory is GlyphHolder
        let textX = glyph ? pad + 34 + 10 : pad
        let textWidth = bounds.width - textX - pad
        let titleHeight = ceil(title.font.lineHeight)
        let subtitleHeight = subtitle.text == nil ? 0 : ceil(subtitle.sizeThatFits(CGSize(width: textWidth, height: 40)).height)
        let y = glyph ? max(pad, pad + (34 - titleHeight - subtitleHeight - 1) / 2) : pad
        title.frame = CGRect(x: textX, y: y, width: textWidth, height: titleHeight)
        subtitle.frame = CGRect(x: textX, y: title.frame.maxY + 1, width: textWidth, height: subtitleHeight)
        if glyph {
            accessory?.frame = CGRect(x: pad, y: pad, width: 34, height: 34)
        } else {
            let top = (subtitleHeight > 0 ? subtitle.frame.maxY : title.frame.maxY) + 8
            accessory?.frame = CGRect(x: pad, y: top, width: bounds.width - pad * 2, height: max(0, bounds.height - pad - footer - top))
        }
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let menu else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in menu() }
    }

    @objc private func tapped() { guard !menuOnTap else { return }; Haptics.tap(); onTap?() }
    @objc private func pressDown() {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        }
    }
    @objc private func pressUp() { Style.spring { self.transform = .identity } }
}

// The equalizer's real curve (flat line when it's off).
private final class EQCurveView: UIView {
    private let line = CAShapeLayer()
    private let columns = CAShapeLayer()
    private var gains: [Double] = []
    override init(frame: CGRect) {
        super.init(frame: frame)
        line.fillColor = nil
        line.lineWidth = 2.5
        line.lineCap = .round
        line.strokeColor = UIColor(red: 1, green: 0.42, blue: 0.62, alpha: 1).cgColor
        columns.fillColor = UIColor(red: 1, green: 0.42, blue: 0.62, alpha: 0.28).cgColor
        layer.addSublayer(columns)
        layer.addSublayer(line)
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ values: [Double], on: Bool) {
        guard values != gains || line.opacity != (on ? 1 : 0.4) else { return }
        gains = values
        line.opacity = on ? 1 : 0.4
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        line.frame = bounds
        guard gains.count > 1, bounds.width > 0 else { return }
        let range = Equalizer.gainRange
        let points = gains.enumerated().map { index, gain in
            CGPoint(x: bounds.width * CGFloat(index) / CGFloat(gains.count - 1),
                    y: bounds.height * CGFloat(1 - (gain - range.lowerBound) / (range.upperBound - range.lowerBound)))
        }
        let path = UIBezierPath()
        path.move(to: points[0])
        for (a, b) in zip(points, points.dropFirst()) {
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            path.addQuadCurve(to: mid, controlPoint: a)
        }
        path.addLine(to: points[points.count - 1])
        line.path = path.cgPath
        columns.frame = bounds
        let filled = UIBezierPath()
        for point in points {
            let x = min(max(0, point.x - 2.5), bounds.width - 5)
            filled.append(UIBezierPath(roundedRect: CGRect(x: x, y: point.y + 5, width: 5, height: max(0, bounds.height - point.y - 5)), cornerRadius: 2))
        }
        columns.path = filled.cgPath
    }
}

// A countdown ring with the time left in the middle.
private final class RingView: UIView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let label = UILabel()
    private let moon = UIImageView(image: Style.symbol("moon.fill", 13, .semibold))
    override init(frame: CGRect) {
        super.init(frame: frame)
        for ring in [track, arc] {
            ring.fillColor = nil
            ring.lineWidth = 4
            ring.lineCap = .round
            layer.addSublayer(ring)
        }
        track.strokeColor = UIColor(white: 1, alpha: 0.14).cgColor
        arc.strokeColor = UIColor(red: 0.55, green: 0.55, blue: 1, alpha: 1).cgColor
        label.textColor = Style.primary
        label.textAlignment = .center
        label.font = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        label.adjustsFontSizeToFitWidth = true
        addSubview(label)
        moon.tintColor = UIColor(red: 0.72, green: 0.7, blue: 1, alpha: 1)
        moon.contentMode = .center
        addSubview(moon)
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(fraction: CGFloat, text: String?) {
        arc.strokeEnd = max(0, min(1, fraction))
        label.text = text
        label.isHidden = text == nil
        moon.isHidden = text != nil
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        let rect = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 2, dy: 2)
        let path = UIBezierPath(arcCenter: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2,
                                startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
        track.path = path
        arc.path = path
        label.frame = rect.insetBy(dx: 6, dy: 6)
        moon.frame = rect
    }
}

// Up to four recent covers in a 2×2 grid.
private final class MosaicView: UIView {
    private let cells = (0..<4).map { _ in UIImageView() }
    private var urls: [URL] = []
    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(glyphView("clock", tint: UIColor(red: 0.62, green: 0.74, blue: 1, alpha: 1)))
        cells.forEach {
            $0.contentMode = .scaleAspectFill
            $0.clipsToBounds = true
            $0.layer.cornerRadius = 4
            $0.backgroundColor = UIColor(white: 1, alpha: 0.08)
            addSubview($0)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ next: [URL]) {
        guard next != urls else { return }
        urls = next
        for (index, cell) in cells.enumerated() {
            cell.image = nil
            guard index < next.count else { continue }
            let url = next[index]
            ArtworkCache.load(url) { [weak self, weak cell] image in
                guard let self, self.urls.count > index, self.urls[index] == url else { return }
                cell?.image = image
            }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.height, bounds.width / 2 + 10)
        let cell = (side - 3) / 2
        let x0 = bounds.width - side
        for (index, view) in cells.enumerated() {
            view.frame = CGRect(x: x0 + CGFloat(index % 2) * (cell + 3), y: CGFloat(index / 2) * (cell + 3), width: cell, height: cell)
        }
    }
}

// A glyph in a soft circle, top-left.
private final class GlyphHolder: UIView {}

private func glyphView(_ name: String, tint: UIColor) -> UIView {
    let holder = GlyphHolder()
    let circle = UIImageView(image: Style.symbol(name, 15, .semibold))
    circle.tintColor = tint
    circle.contentMode = .center
    circle.backgroundColor = tint.withAlphaComponent(0.18)
    circle.layer.cornerRadius = 17
    circle.frame = CGRect(x: 0, y: 0, width: 34, height: 34)
    holder.addSubview(circle)
    return holder
}

// TikTok sound finder visual: still bars around a note, in TikTok-ish cyan.
private final class SoundBarsView: UIView {
    private let bars = (0..<13).map { _ in UIView() }
    private let note = UIImageView(image: Style.symbol("music.note", 18, .bold))
    override init(frame: CGRect) {
        super.init(frame: frame)
        bars.forEach { $0.backgroundColor = UIColor(red: 0.35, green: 0.9, blue: 0.95, alpha: 0.85); $0.layer.cornerRadius = 1.5; addSubview($0) }
        note.tintColor = .white
        note.contentMode = .center
        note.backgroundColor = UIColor(white: 1, alpha: 0.16)
        note.layer.cornerRadius = 22
        addSubview(note)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        let heights: [CGFloat] = [0.2, 0.35, 0.55, 0.8, 0.5, 0.3, 0, 0.3, 0.5, 0.8, 0.55, 0.35, 0.2]
        let gap = bounds.width / CGFloat(bars.count)
        for (index, bar) in bars.enumerated() {
            let h = max(4, bounds.height * 0.7 * heights[index])
            bar.frame = CGRect(x: gap * CGFloat(index) + gap / 2 - 1.5, y: bounds.midY - h / 2, width: 3, height: h)
            bar.isHidden = heights[index] == 0
        }
        note.frame = CGRect(x: bounds.midX - 22, y: bounds.midY - 22, width: 44, height: 44)
    }
}

// Vibe Tuner: Chill / Discovery / Hype. Each stop sets the real speed and equalizer engines
// (slowed + warm, untouched, sped up + punchy); Discovery puts your own equalizer back.
private final class VibeTuner: UIView {
    // Slider stops 0/1/2 are SoundMode slowed/normal/spedUp (same raw values).

    private let slider = UISlider()
    private let labels = ["Chill", "Steady", "Hype"].map { text -> UILabel in
        let label = UILabel()
        label.text = text
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        return label
    }
    private let caption = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        slider.minimumValue = 0
        slider.maximumValue = 2
        slider.maximumTrackTintColor = UIColor(white: 1, alpha: 0.18)
        slider.addTarget(self, action: #selector(moved), for: .valueChanged)
        slider.addTarget(self, action: #selector(released), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        addSubview(slider)
        labels.forEach { addSubview($0) }
        labels[1].textAlignment = .center
        labels[2].textAlignment = .right
        caption.textColor = Style.secondary
        addSubview(caption)
        applyFonts()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        labels.forEach { $0.font = Style.font(.caption2, 11, .medium, max: 13) }
        caption.font = Style.font(.caption2, 11, .regular, max: 13)
    }

    func refresh() {
        let mode = SoundMode.current
        let stop = mode == .bass ? nil : mode.rawValue
        if !slider.isTracking, let stop { slider.value = Float(stop) }
        for (index, label) in labels.enumerated() {
            label.textColor = index == stop ? Style.primary : Style.tertiary
        }
        // Cool to warm, like the sound.
        slider.minimumTrackTintColor = [UIColor(red: 0.42, green: 0.66, blue: 1, alpha: 1),
                                        UIColor(red: 0.68, green: 0.6, blue: 1, alpha: 1),
                                        UIColor(red: 1, green: 0.68, blue: 0.36, alpha: 1)][stop ?? 1]
        caption.text = mode == .bass ? "Bass boost is on" : SpeedPitch.speedAvailable ? "Tunes speed and EQ" : "Tunes the equalizer"
        accessibilityValue = stop.map { labels[$0].text } ?? "Bass boost"
    }

    @objc private func moved() {
        let stop = Int(slider.value.rounded())
        if stop != SoundMode.current.rawValue, let mode = SoundMode(rawValue: stop) { Haptics.tap(); SoundMode.apply(mode) }
        refresh()
    }

    @objc private func released() {
        let stop = SoundMode.current == .bass ? 1 : SoundMode.current.rawValue
        Style.spring { self.slider.setValue(Float(stop), animated: true) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        slider.frame = CGRect(x: 0, y: -4, width: bounds.width, height: 28)
        let third = bounds.width / 3
        for (index, label) in labels.enumerated() {
            label.frame = CGRect(x: CGFloat(index) * third, y: 22, width: third, height: 14)
        }
        caption.frame = CGRect(x: 0, y: 38, width: bounds.width, height: 14)
        caption.isHidden = bounds.height < 52
    }
}

private final class BentoHub: UIView {
    private let tiktok = BentoCard(title: "TikTok Sound")
    private let speed = BentoCard(title: "Vibe Tuner")
    private let liked = BentoCard(title: "Liked Songs")
    private let equalizer = BentoCard(title: "Equalizer")
    private let sleep = BentoCard(title: "Sleep Timer")
    private let offline = BentoCard(title: "Downloads")
    private let recents = BentoCard(title: "Recents")
    private let curve = EQCurveView()
    private let ring = RingView()
    private let mosaic = MosaicView()
    private let tuner = VibeTuner()
    private let shuffle = UIButton(type: .system)
    private let paste = UILabel()

    private static let tallHeight: CGFloat = 234
    private static let rowHeight: CGFloat = 112
    private static let gap: CGFloat = 10

    // Four across when each card has room for its title; otherwise two by two (large text, small phones).
    private static func utilityColumns(_ width: CGFloat) -> Int {
        let cell = (width - gap * 3) / 4
        let titleWidth = ceil(("Sleep Timer" as NSString).size(withAttributes: [.font: Style.font(.subheadline, 15, .semibold, max: 18)]).width)
        return cell - 24 >= titleWidth ? 4 : 2
    }

    static func preferredHeight(for width: CGFloat) -> CGFloat {
        let rows: CGFloat = utilityColumns(width) == 4 ? 1 : 2
        return tallHeight + gap + rows * rowHeight + (rows - 1) * gap
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        [tiktok, speed, liked, equalizer, sleep, offline, recents].forEach(addSubview)

        tiktok.titleFirst = true
        tiktok.footer = 34 + 8
        tiktok.tint = UIColor(red: 0.2, green: 0.75, blue: 0.8, alpha: 1)
        // Looks like a button; the whole card takes the tap.
        paste.text = "Paste link"
        paste.textAlignment = .center
        paste.textColor = Style.primary
        paste.backgroundColor = UIColor(white: 1, alpha: 0.14)
        paste.layer.borderWidth = 0.75
        paste.layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
        paste.layer.cornerRadius = 17
        paste.clipsToBounds = true
        tiktok.addSubview(paste)
        tiktok.accessory = SoundBarsView()
        tiktok.setSubtitle("Copy a TikTok or Spotify link, then tap")
        tiktok.onTap = {
            if let text = UIPasteboard.general.string, let uri = SpotifyShortcutRoutes.uri(fromWebLink: text) {
                return SpotifyNavigator.open(uri)
            }
            TikTokSound.findFromClipboard()
        }

        speed.titleFirst = true
        speed.tint = UIColor(red: 0.95, green: 0.65, blue: 0.4, alpha: 1)
        speed.accessory = tuner
        tuner.isUserInteractionEnabled = true  // the slider takes its own touches
        speed.isAccessibilityElement = false
        speed.title.textAlignment = .left

        liked.titleFirst = true
        liked.tint = UIColor(red: 0.6, green: 0.35, blue: 0.95, alpha: 1)
        liked.accessory = glyphView("heart.fill", tint: UIColor(red: 0.7, green: 0.55, blue: 1, alpha: 1))
        liked.setSubtitle("Your saved songs")
        liked.onTap = { SpotifyNavigator.open("spotify:collection:tracks") }
        shuffle.setImage(UIImage(systemName: "shuffle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)), for: .normal)
        shuffle.setTitle(" Shuffle Mood", for: .normal)
        shuffle.setTitleColor(Style.primary, for: .normal)
        shuffle.tintColor = Style.primary
        shuffle.accessibilityLabel = "Shuffle Mood"
        shuffle.backgroundColor = UIColor(white: 1, alpha: 0.14)
        shuffle.layer.borderWidth = 0.75
        shuffle.layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
        shuffle.addTarget(self, action: #selector(shuffleTapped), for: .touchUpInside)
        liked.addSubview(shuffle)

        equalizer.tint = UIColor(red: 0.95, green: 0.3, blue: 0.5, alpha: 1)
        sleep.tint = UIColor(red: 0.35, green: 0.32, blue: 0.95, alpha: 1)
        offline.tint = UIColor(red: 0.55, green: 0.3, blue: 0.85, alpha: 1)
        recents.tint = UIColor(red: 0.3, green: 0.45, blue: 0.85, alpha: 1)
        equalizer.accessory = curve
        equalizer.onTap = { [weak self] in
            guard let self else { return }
            presentEevee(from: self) { EqualizerSettingsView() }
        }

        sleep.accessory = ring
        sleep.menu = { HomeTile.sleepMenu() }
        sleep.menuOnTap = true

        offline.accessory = glyphView("arrow.down.circle.fill", tint: UIColor(red: 0.75, green: 0.45, blue: 1, alpha: 1))
        offline.onTap = { SpotifyNavigator.open("spotify:collection:downloads") }

        recents.accessory = mosaic
        recents.onTap = { SpotifyNavigator.open("spotify:recently-played") }
        applyFonts()
        refresh(offline: Connectivity.isOffline)
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        paste.font = Style.font(.caption1, 12, .semibold, max: 14)
        [tiktok, speed, liked, equalizer, sleep, offline, recents].forEach { $0.applyFonts() }
        tuner.applyFonts()
        shuffle.titleLabel?.font = Style.font(.caption1, 12, .semibold, max: 14)
    }

    // Opens Liked Songs and presses Spotify's own Shuffle and Play there (the page stays open if
    // those buttons can't be found).
    @objc private func shuffleTapped() {
        Haptics.tap()
        SpotifyNavigator.open("spotify:collection:tracks")
        pressShuffleAndPlay(attempt: 0)
    }

    private func pressShuffleAndPlay(attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            let retry: () -> Void = { if attempt < 8 { self.pressShuffleAndPlay(attempt: attempt + 1) } }
            // Home still on screen: Liked Songs hasn't opened yet, and these buttons are Home's own.
            guard self.window == nil else { return retry() }
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            var shuffleButton: UIControl?
            var playButton: UIControl?
            func visit(_ view: UIView) {
                guard !view.isHidden, view.alpha > 0.01, let window = view.window else { return }
                // The bottom of the screen is the mini player and tab bar, not the page.
                if let control = view as? UIControl, control.isEnabled,
                   control.convert(control.bounds, to: nil).midY < window.bounds.height * 0.8 {
                    let label = (control.accessibilityLabel ?? "").lowercased()
                    if shuffleButton == nil, label.hasPrefix("shuffle") { shuffleButton = control }
                    if playButton == nil, label == "play" || label.hasPrefix("play ") { playButton = control }
                }
                view.subviews.forEach(visit)
            }
            windows.forEach(visit)
            guard let playButton else { return retry() }
            if let shuffleButton, !shuffleButton.isSelected, !shuffleButton.accessibilityTraits.contains(.selected) {
                _ = EeveeFireTap(shuffleButton)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { _ = EeveeFireTap(playButton) }
        }
    }

    func refresh(offline isOffline: Bool) {
        let eq = UserDefaults.equalizerOptions
        curve.set(eq.gains, on: eq.enabled)
        let preset = Equalizer.presets.first { $0.gains == eq.gains }?.name ?? "Custom"
        equalizer.setSubtitle(eq.enabled ? preset : "Off")

        switch SleepFade.state {
        case .off:
            ring.set(fraction: 0, text: nil)
            sleep.setSubtitle("15m · 30m · Songs")
        case .endOfTrack:
            ring.set(fraction: 1, text: "End")
            sleep.setSubtitle("After this song")
        case .songs(let left):
            ring.set(fraction: 1, text: "\(left)")
            sleep.setSubtitle("After \(left) songs")
        case .at(let date):
            let left = max(0, date.timeIntervalSinceNow)
            let minutes = Int(ceil(left / 60))
            ring.set(fraction: CGFloat(min(1, left / 3600)), text: minutes >= 60 ? "\(minutes / 60)h" : "\(minutes)m")
            sleep.setSubtitle("\(minutes) min left")
        }

        let saved = ScreenFacts.downloadsSize.map { "\($0) saved" }
        offline.setSubtitle(isOffline ? "Offline · " + (saved ?? "play these") : (saved ?? "Saved for offline"))
        liked.setSubtitle(ScreenFacts.likedCount.map { $0 == 1 ? "1 song" : "\(NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal)) songs" } ?? "Your saved songs")
        offline.layer.borderWidth = 0

        let recent = ListeningLog.recents
        var covers: [URL] = []
        for url in recent.compactMap({ $0.artwork.flatMap(SpotifyPlayback.imageURL) }) where !covers.contains(url) { covers.append(url) }
        mosaic.set(Array(covers.prefix(4)))
        recents.setSubtitle(recent.first.map { "Last played " + HomeMoment.ago($0.lastPlayed).lowercased() } ?? "Nothing yet")

        tuner.refresh()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, gap = Self.gap
        // Same column edges as the cards below, so every gap lines up.
        let left = floor((w - gap) / 2)
        let right = w - left - gap
        let half = (Self.tallHeight - gap) / 2
        Style.place(tiktok, CGRect(x: 0, y: 0, width: left, height: Self.tallHeight))
        Style.place(speed, CGRect(x: left + gap, y: 0, width: right, height: half))
        Style.place(liked, CGRect(x: left + gap, y: half + gap, width: right, height: half))
        shuffle.frame = CGRect(x: 12, y: half - 12 - 34, width: right - 24, height: 34)
        shuffle.layer.cornerRadius = 17
        paste.frame = CGRect(x: 12, y: Self.tallHeight - 12 - 34, width: left - 24, height: 34)
        let y = Self.tallHeight + gap
        let columns = Self.utilityColumns(w)
        let cell = (w - gap * CGFloat(columns - 1)) / CGFloat(columns)
        for (index, card) in [equalizer, sleep, offline, recents].enumerated() {
            let column = index % columns, row = index / columns
            Style.place(card, CGRect(x: CGFloat(column) * (cell + gap), y: y + CGFloat(row) * (Self.rowHeight + gap),
                                     width: cell, height: Self.rowHeight))
        }
    }
}

// MARK: - Player parts

// A waveform-style progress bar. Spotify gives no real waveform, so the bar heights are a fixed
// pattern seeded by the track (the same song always looks the same); played bars run from cyan to amber.
private final class WaveformView: UIView {
    private let played = CAGradientLayer()
    private let playedMask = CAShapeLayer()
    private let rest = CAShapeLayer()
    private var heights: [CGFloat] = []
    private var seedKey = ""
    private var fraction: CGFloat = 0
    // Tap to jump there in the song. Off for waveforms that are only decoration.
    var seeks = false {
        didSet {
            guard seeks, !oldValue else { return }
            isUserInteractionEnabled = true
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(seekTapped(_:))))
            addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(held(_:))))
            isAccessibilityElement = true
            accessibilityLabel = "Song position"
            accessibilityHint = "Bookmarks are in the actions"
        }
    }

    // Saved moments of the song, drawn as dots above the bars.
    private let dots = CAShapeLayer()
    private var song: String?
    private var duration: Double = 0
    private var marks: [Double] = []

    func set(song: String?, duration: Double) {
        let marks = song.map(PlaybackRules.bookmarks.of) ?? []
        guard song != self.song || duration != self.duration || marks != self.marks else { return }
        self.song = song
        self.duration = duration
        self.marks = marks
        setNeedsLayout()
    }

    private func mark(near point: CGPoint) -> Double? {
        guard duration > 0 else { return nil }
        func distance(_ mark: Double) -> CGFloat { abs(CGFloat(mark / duration) * bounds.width - point.x) }
        return marks.filter { distance($0) < 14 }.min { distance($0) < distance($1) }
    }

    private func jump(to target: Double) {
        Haptics.tap()
        SpotifyPlayback.seek(to: target)
        set(progress: CGFloat(target))
    }

    @objc private func seekTapped(_ tap: UITapGestureRecognizer) {
        guard bounds.width > 0 else { return }
        let point = tap.location(in: self)
        jump(to: mark(near: point).map { $0 / duration } ?? Double(point.x / bounds.width))
    }

    // Hold a dot to delete it; hold anywhere else to save the moment that's playing now.
    @objc private func held(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began else { return }
        if let held = self.mark(near: press.location(in: self)) { delete(held) } else { saveMoment() }
    }

    private func delete(_ mark: Double) {
        guard let song else { return }
        PlaybackRules.bookmarks.remove(mark, from: song)
        set(song: song, duration: duration)
        Haptics.firm()
        SponsorBlockToast.shared.show(message: "Bookmark at \(Style.time(mark)) deleted", actions: [], duration: 2)
    }

    private func saveMoment() {
        guard let song, let timing = SpotifyPlayback.timing, SpotifyPlayback.info?.trackURI == song else { return }
        let added = PlaybackRules.bookmarks.add(timing.position, to: song)
        set(song: song, duration: timing.duration)
        if added { Haptics.success() } else { Haptics.soft() }
        let time = Style.time(timing.position)
        SponsorBlockToast.shared.show(message: added ? "Saved \(time)" : "\(time) is already saved", actions: [], duration: 2)
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            guard seeks, song != nil, duration > 0 else { return nil }
            var actions = [UIAccessibilityCustomAction(name: "Save this moment") { [weak self] _ in
                self?.saveMoment()
                return true
            }]
            for mark in marks {
                let time = Style.time(mark), target = mark / duration
                actions.append(UIAccessibilityCustomAction(name: "Jump to \(time)") { [weak self] _ in
                    self?.jump(to: target)
                    return true
                })
                actions.append(UIAccessibilityCustomAction(name: "Delete bookmark at \(time)") { [weak self] _ in
                    self?.delete(mark)
                    return true
                })
            }
            return actions
        }
        set { super.accessibilityCustomActions = newValue }
    }

    // The bars are thin; accept taps a little above and below them.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 0, dy: -8).contains(point)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        rest.fillColor = UIColor(white: 1, alpha: 0.22).cgColor
        layer.addSublayer(rest)
        played.startPoint = CGPoint(x: 0, y: 0.5)
        played.endPoint = CGPoint(x: 1, y: 0.5)
        played.mask = playedMask
        played.colors = [UIColor(red: 0.36, green: 0.88, blue: 0.92, alpha: 1), UIColor(red: 0.55, green: 0.6, blue: 1, alpha: 1),
                         UIColor(red: 0.85, green: 0.52, blue: 0.95, alpha: 1), UIColor(red: 1, green: 0.72, blue: 0.45, alpha: 1)].map(\.cgColor)
        layer.addSublayer(played)
        dots.fillColor = UIColor.white.cgColor
        dots.strokeColor = UIColor(white: 0, alpha: 0.6).cgColor
        dots.lineWidth = 1.5
        layer.addSublayer(dots)
    }

    required init?(coder: NSCoder) { fatalError() }

    func seed(_ key: String) {
        guard key != seedKey else { return }
        seedKey = key
        var state = UInt64(truncatingIfNeeded: key.utf8.reduce(5381) { ($0 << 5) &+ $0 &+ Int($1) })
        heights = (0..<44).map { index in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let noise = CGFloat((state >> 33) % 1000) / 1000
            let envelope = 0.55 + 0.45 * sin(CGFloat(index) / 44 * .pi)
            return max(0.15, min(1, noise * envelope + 0.12))
        }
        setNeedsLayout()
    }

    func set(progress: CGFloat) {
        let clamped = max(0, min(1, progress))
        guard abs(clamped - fraction) > 0.002 else { return }
        fraction = clamped
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !heights.isEmpty, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let slot = bounds.width / CGFloat(heights.count)
        let bar = max(1.5, slot * 0.55)
        let split = bounds.width * fraction
        let playedPath = UIBezierPath(), restPath = UIBezierPath()
        for (index, height) in heights.enumerated() {
            let h = bounds.height * height
            let rect = CGRect(x: slot * CGFloat(index) + (slot - bar) / 2, y: (bounds.height - h) / 2, width: bar, height: h)
            (rect.midX <= split ? playedPath : restPath).append(UIBezierPath(roundedRect: rect, cornerRadius: bar / 2))
        }
        played.frame = bounds
        playedMask.path = playedPath.cgPath
        rest.frame = bounds
        rest.path = restPath.cgPath
        let dotPath = UIBezierPath()
        for mark in marks where duration > 0 {
            let x = CGFloat(mark / duration) * bounds.width
            dotPath.append(UIBezierPath(ovalIn: CGRect(x: x - 3.5, y: -3.5, width: 7, height: 7)))
        }
        dots.path = dotPath.cgPath
        CATransaction.commit()
    }
}

// The system output picker (AirPlay / Bluetooth) as a pill showing where audio is going.
// Round AirPlay button; the device name goes to VoiceOver (the mini player already shows it).
private final class OutputPill: UIView {
    private let glass = UIView()
    private let picker = AVRoutePickerView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.backgroundColor = UIColor(white: 1, alpha: 0.12)
        glass.layer.borderWidth = 0.75
        glass.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        glass.isUserInteractionEnabled = false
        addSubview(glass)
        picker.tintColor = Style.primary
        picker.activeTintColor = Style.green
        picker.prioritizesVideoDevices = false
        addSubview(picker)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        let name = AVAudioSession.sharedInstance().currentRoute.outputs.first.map { output -> String in
            output.portType == .builtInSpeaker || output.portType == .builtInReceiver ? "iPhone" : output.portName
        } ?? "iPhone"
        picker.accessibilityLabel = "Output: \(name)"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        glass.layer.cornerRadius = bounds.height / 2
        picker.frame = bounds
    }
}

// The next queued tracks under the player; taps open the queue.
private final class UpNextStrip: UIControl {
    private let divider = UIView()
    private let caption = UILabel()
    private let items = (0..<2).map { _ in (art: UIImageView(), title: UILabel(), artist: UILabel()) }
    private let arrow = UIImageView(image: Style.symbol("chevron.right", 13, .semibold))
    private let empty = UILabel()
    private var shownURLs: [URL?] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.18)
        divider.backgroundColor = Style.hairline
        divider.isUserInteractionEnabled = false
        addSubview(divider)
        caption.text = "UP NEXT"
        caption.font = Style.font(.caption2, 11, .bold, max: 13)
        caption.textColor = Style.tertiary
        addSubview(caption)
        for item in items {
            item.art.contentMode = .scaleAspectFill
            item.art.clipsToBounds = true
            item.art.layer.cornerRadius = 5
            item.art.backgroundColor = UIColor(white: 1, alpha: 0.08)
            item.title.font = Style.font(.footnote, 13, .semibold, max: 15)
            item.title.textColor = Style.primary
            item.artist.font = Style.font(.caption2, 11, .regular, max: 13)
            item.artist.textColor = Style.secondary
            [item.art, item.title, item.artist].forEach { $0.isUserInteractionEnabled = false; addSubview($0) }
        }
        empty.text = "Open the queue"
        empty.font = Style.font(.footnote, 13, .medium, max: 15)
        empty.textColor = Style.secondary
        addSubview(empty)
        arrow.tintColor = Style.tertiary
        addSubview(arrow)
        [caption, empty, arrow].forEach { $0.isUserInteractionEnabled = false }
        isAccessibilityElement = true
        accessibilityTraits = .button
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        update(nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ tracks: [(title: String, artist: String, artwork: URL?)]?) {
        let list = tracks ?? []
        empty.isHidden = !list.isEmpty
        for (index, item) in items.enumerated() {
            let hidden = index >= list.count
            [item.art, item.title, item.artist].forEach { $0.isHidden = hidden }
            guard !hidden else { continue }
            item.title.text = list[index].title
            item.artist.text = list[index].artist
        }
        let urls = list.map(\.artwork)
        if urls != shownURLs {
            shownURLs = urls
            for (index, item) in items.enumerated() {
                item.art.image = nil
                guard index < urls.count, let url = urls[index] else { continue }
                ArtworkCache.load(url) { [weak self, weak art = item.art] image in
                    guard let self, self.shownURLs.count > index, self.shownURLs[index] == url else { return }
                    art?.image = image
                }
            }
        }
        accessibilityLabel = list.isEmpty ? "Open the queue" : "Up next: " + list.map { "\($0.title) by \($0.artist)" }.joined(separator: ", ")
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let pad: CGFloat = 14
        divider.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1 / UIScreen.main.scale)
        caption.sizeToFit()
        caption.frame.origin = CGPoint(x: pad, y: (bounds.height - caption.frame.height) / 2)
        arrow.frame = CGRect(x: bounds.width - pad - 12, y: (bounds.height - 16) / 2, width: 12, height: 16)
        let start = caption.frame.maxX + 12
        empty.frame = CGRect(x: start, y: 0, width: arrow.frame.minX - start - 8, height: bounds.height)
        // On phones two songs leave room for about eight letters each, so only the next one shows.
        let room = arrow.frame.minX - 8 - start
        let both = shownURLs.count > 1 && room / 2 >= 150
        [items[1].art, items[1].title, items[1].artist].forEach { $0.isHidden = !both }
        let slot = both ? room / 2 : room
        for (index, item) in items.enumerated() {
            let x = start + CGFloat(index) * slot
            item.art.frame = CGRect(x: x, y: (bounds.height - 34) / 2, width: 34, height: 34)
            let textX = item.art.frame.maxX + 8
            let textW = max(0, x + slot - textX - 8)
            item.title.frame = CGRect(x: textX, y: bounds.height / 2 - 16, width: textW, height: 17)
            item.artist.frame = CGRect(x: textX, y: bounds.height / 2 + 1, width: textW, height: 15)
        }
    }

    @objc private func tapped() { Haptics.tap(); SpotifyNavigator.open("spotify:internal:now-playing-queue") }
}

// MARK: - Tiles

private final class HomeTile: UIControl {
    enum Kind: CaseIterable {
        case liked, downloads, recents, queue, sleep, equalizer, tiktok, search, library

        var order: Int { Kind.allCases.firstIndex(of: self) ?? 0 }

        var title: String {
            switch self {
            case .liked: return "Liked Songs"
            case .downloads: return "Downloads"
            case .recents: return "Recents"
            case .queue: return "Queue"
            case .sleep: return "Sleep timer"
            case .equalizer: return "Equalizer"
            case .tiktok: return "TikTok sound"
            case .search: return "Search"
            case .library: return "Your Library"
            }
        }

        // Under the round buttons: one short word each, so nothing truncates.
        var shortTitle: String {
            switch self {
            case .liked: return "Liked"
            case .sleep: return "Sleep"
            case .tiktok: return "TikTok"
            case .library: return "Library"
            default: return title
            }
        }

        var symbol: String {
            switch self {
            case .liked: return "heart.fill"
            case .downloads: return "arrow.down.circle.fill"
            case .recents: return "clock.arrow.circlepath"
            case .queue: return "list.bullet"
            case .sleep: return "moon.zzz.fill"
            case .equalizer: return "slider.vertical.3"
            case .tiktok: return "music.note.tv"
            case .search: return "magnifyingglass"
            case .library: return "books.vertical.fill"
            }
        }

        var tint: UIColor {
            switch self {
            case .liked: return UIColor(red: 0.55, green: 0.42, blue: 1, alpha: 1)
            case .downloads: return Style.green
            case .recents: return UIColor(red: 0.27, green: 0.56, blue: 1, alpha: 1)
            case .queue: return UIColor(red: 1, green: 0.58, blue: 0.2, alpha: 1)
            case .sleep: return UIColor(red: 0.45, green: 0.45, blue: 0.98, alpha: 1)
            case .equalizer: return UIColor(red: 1, green: 0.36, blue: 0.56, alpha: 1)
            case .tiktok: return UIColor(red: 0.16, green: 0.82, blue: 0.85, alpha: 1)
            case .search: return UIColor(red: 0.6, green: 0.6, blue: 0.65, alpha: 1)
            case .library: return UIColor(red: 0.95, green: 0.75, blue: 0.2, alpha: 1)
            }
        }

        var uri: String {
            switch self {
            case .liked: return "spotify:collection:tracks"
            case .downloads: return "spotify:collection:downloads"
            case .recents: return "spotify:recently-played"
            case .queue: return "spotify:internal:now-playing-queue"
            case .sleep: return "spotify:internal:sleepTimer"
            case .equalizer: return "spotify:internal:equalizer"
            case .tiktok: return ""
            case .search: return "spotify:search"
            case .library: return "spotify:collection"
            }
        }
    }

    // A round glass button with its name underneath, like a Control Center toggle.
    static let circle: CGFloat = 58
    static let width: CGFloat = 74
    static var preferredHeight: CGFloat {
        circle + 7 + ceil(Style.font(.caption1, 12, .medium, max: 14).lineHeight)
    }

    let kind: Kind
    private let glass = makeGlass(radius: HomeTile.circle / 2)
    private let highlight = UIView()
    private let iconWell = UIView()
    private let icon = UIImageView()
    private let label = UILabel()
    private let detail = UILabel()
    private var emphasised = false

    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        addSubview(glass)
        highlight.isUserInteractionEnabled = false
        highlight.layer.cornerRadius = Self.circle / 2
        highlight.layer.borderColor = kind.tint.cgColor
        highlight.backgroundColor = kind.tint.withAlphaComponent(0.14)
        highlight.alpha = 0
        addSubview(highlight)

        // The glyph alone, in its colour, on plain glass: no coloured squircles.
        glass.layer.borderWidth = 0.5
        glass.layer.borderColor = UIColor(white: 1, alpha: 0.10).cgColor
        iconWell.isUserInteractionEnabled = false
        addSubview(iconWell)
        icon.image = Style.symbol(kind.symbol, 20, .semibold)
        icon.tintColor = kind.tint
        icon.contentMode = .center
        iconWell.addSubview(icon)

        label.text = kind.shortTitle
        label.textColor = Style.secondary
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        addSubview(label)
        // Live detail ("2 next", "12 min", "1.25×") as a small badge on the circle's corner.
        detail.textColor = .black
        detail.backgroundColor = kind.tint
        detail.textAlignment = .center
        detail.layer.cornerRadius = 9
        detail.layer.masksToBounds = true
        detail.isHidden = true
        addSubview(detail)
        applyFonts()

        accessibilityLabel = kind.title
        isAccessibilityElement = true
        accessibilityTraits = .button

        if kind == .sleep {
            // Spotify's sleep timer has no route to open, so the tile sets Eevee's own timer.
            isContextMenuInteractionEnabled = true
            showsMenuAsPrimaryAction = true
        } else {
            addTarget(self, action: #selector(tapped), for: .touchUpInside)
            // Long-press extras on some tiles (speed, clipboard search).
            isContextMenuInteractionEnabled = [.equalizer, .search].contains(kind)
        }
        addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(pressUp), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        label.font = Style.font(.caption1, 12, .medium, max: 14)
        detail.font = UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold)
        setNeedsLayout()
    }

    func setDetail(_ text: String?) {
        guard detail.text != text else { return }
        let appearing = detail.isHidden && text != nil
        detail.text = text
        detail.isHidden = text == nil
        accessibilityValue = text
        if appearing, window != nil {
            detail.alpha = 0
            UIView.animate(withDuration: 0.25) { self.detail.alpha = 1 }
        }
        setNeedsLayout()
    }

    func setEmphasised(_ on: Bool) {
        guard on != emphasised else { return }
        emphasised = on
        highlight.layer.borderWidth = on ? 1.5 : 0
        UIView.animate(withDuration: 0.3) { self.highlight.alpha = on ? 1 : 0 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Self.circle
        let circle = CGRect(x: (bounds.width - side) / 2, y: 0, width: side, height: side)
        glass.frame = circle
        highlight.frame = circle
        iconWell.frame = circle
        icon.frame = iconWell.bounds
        if let text = detail.text, !text.isEmpty {
            let width = min(bounds.width, max(18, ceil((text as NSString).size(withAttributes: [.font: detail.font as Any]).width) + 10))
            detail.frame = CGRect(x: min(bounds.width - width, circle.maxX - width + 8), y: -4, width: width, height: 18)
        }
        let labelHeight = ceil(label.font.lineHeight)
        label.frame = CGRect(x: 0, y: side + 7, width: bounds.width, height: labelHeight)
    }

    @objc private func tapped() {
        Haptics.tap()
        switch kind {
        case .tiktok:
            // A copied Spotify link opens straight away; anything else is treated as a TikTok link.
            if let text = UIPasteboard.general.string, let uri = SpotifyShortcutRoutes.uri(fromWebLink: text) {
                return SpotifyNavigator.open(uri)
            }
            TikTokSound.findFromClipboard()
        case .equalizer:
            // Always Eevee's page (it says so itself if the engine isn't in): Spotify's own
            // equalizer route answers with a "Couldn't Open Link" alert on 9.1.94.
            presentEqualizer()
        default:
            SpotifyNavigator.open(kind.uri)
        }
    }

    private func presentEqualizer() {
        guard let presenter = topViewController(from: self) else { return }
        presenter.present(EeveeSheet.make { EqualizerSettingsView() }, animated: true)
    }

    private static func toast(_ text: String) {
        SponsorBlockToast.shared.show(message: text, actions: [], duration: 2)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        switch kind {
        case .sleep: return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in Self.sleepMenu() }
        case .equalizer:
            guard SpeedPitch.speedAvailable else { return nil }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.speedMenu() }
        case .search:
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in Self.searchMenu() }
        default: return nil
        }
    }

    fileprivate static func sleepMenu() -> UIMenu {
        let set: (String, Int) -> UIAction = { title, minutes in
            UIAction(title: title) { _ in
                Haptics.success(); SleepFade.setTimer(minutes: minutes)
                toast("Music stops in \(title)")
            }
        }
        var items: [UIMenuElement] = [
            set("15 minutes", 15), set("30 minutes", 30), set("45 minutes", 45), set("1 hour", 60),
            UIAction(title: "After this song", image: UIImage(systemName: "music.note")) { _ in
                Haptics.success(); SleepFade.setSongs(1)
                toast("Music stops after this song")
            },
            UIAction(title: "After 3 songs", image: UIImage(systemName: "music.note.list")) { _ in
                Haptics.success(); SleepFade.setSongs(3)
                toast("Music stops after 3 songs")
            },
        ]
        if SleepFade.isSet {
            items.insert(UIAction(title: "Add 10 minutes", image: UIImage(systemName: "plus")) { _ in
                Haptics.tap(); SleepFade.extend(minutes: 10)
                toast("10 more minutes")
            }, at: 0)
            items.append(UIAction(title: "Turn off timer", image: UIImage(systemName: "xmark"),
                                  attributes: .destructive) { _ in
                Haptics.tap(); SleepFade.cancelTimer()
                toast("Sleep timer off")
            })
        }
        return UIMenu(title: "Stop playing in", children: items)
    }

    private func speedMenu() -> UIMenu {
        let current = SpeedPitch.speed
        let speeds: [UIMenuElement] = [0.75, 1, 1.25, 1.5, 2].map { speed in
            UIAction(title: SpotifyShortcutRoutes.speedBadge(speed) ?? "Normal",
                     state: abs(current - speed) < 0.005 ? .on : .off) { _ in
                Haptics.tap(); SpeedPitch.speed = speed
            }
        }
        let open = UIAction(title: "Equalizer…", image: UIImage(systemName: "slider.vertical.3")) { [weak self] _ in
            self?.presentEqualizer()
        }
        return UIMenu(title: "", children: [UIMenu(title: "Speed", options: .displayInline, children: speeds), open])
    }

    fileprivate static func searchMenu() -> UIMenu {
        var items: [UIMenuElement] = []
        if let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
           !text.contains("://"), text.count <= 120 {
            items.append(UIAction(title: "Search “\(text.prefix(30))”", image: UIImage(systemName: "doc.on.clipboard")) { _ in
                search(text)
            })
        }
        if let info = SpotifyPlayback.info, !info.title.isEmpty {
            items.append(UIAction(title: "Other versions of “\(info.title.prefix(24))”", image: UIImage(systemName: "music.note.list")) { _ in
                search(info.title)
            })
        }
        if let artist = SpotifyPlayback.info?.artist, !artist.isEmpty {
            items.append(UIAction(title: "More by \(artist)", image: UIImage(systemName: "person.crop.circle")) { _ in
                search(artist)
            })
        }
        items.append(UIAction(title: "Search", image: UIImage(systemName: "magnifyingglass")) { _ in
            SpotifyNavigator.open("spotify:search")
        })
        return UIMenu(title: "", children: items)
    }

    private static func search(_ text: String) {
        Haptics.tap()
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        SpotifyNavigator.open("spotify:search:\(encoded)")
    }

    @objc private func pressDown() {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        }
    }

    @objc private func pressUp() { Style.spring { self.transform = .identity } }
}

// MARK: - Pinned chips

private final class PinChip: UIControl {
    static let height: CGFloat = 42

    let item: PinnedItem
    private let glass = makeGlass(radius: PinChip.height / 2)
    private let well = UIView()
    private let icon = UIImageView()
    private let label = UILabel()

    init(_ item: PinnedItem) {
        self.item = item
        super.init(frame: .zero)
        addSubview(glass)
        let tint = Self.tint(for: item.uri)
        well.backgroundColor = tint.withAlphaComponent(0.22)
        well.isUserInteractionEnabled = false
        addSubview(well)
        icon.image = Style.symbol(Self.symbol(for: item.uri), 12)
        icon.tintColor = tint
        icon.contentMode = .center
        well.addSubview(icon)
        label.text = item.title
        label.textColor = Style.primary
        addSubview(label)
        applyFonts()
        accessibilityLabel = item.title
        accessibilityHint = "Long-press for options"
        isAccessibilityElement = true
        accessibilityTraits = .button
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        addTarget(self, action: #selector(down), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(up), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        isContextMenuInteractionEnabled = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        label.font = Style.font(.subheadline, 14, .semibold, max: 17)
        setNeedsLayout()
    }

    private static func symbol(for uri: String) -> String {
        if uri.contains(":collection") { return "heart.fill" }
        if uri.contains(":album:") { return "square.stack.fill" }
        if uri.contains(":artist:") { return "person.fill" }
        if uri.contains(":show:") || uri.contains(":episode:") { return "mic.fill" }
        return "music.note.list"
    }

    private static func tint(for uri: String) -> UIColor {
        if uri.contains(":collection") { return UIColor(red: 0.62, green: 0.5, blue: 1, alpha: 1) }
        if uri.contains(":album:") { return UIColor(red: 1, green: 0.62, blue: 0.3, alpha: 1) }
        if uri.contains(":artist:") { return UIColor(red: 0.35, green: 0.65, blue: 1, alpha: 1) }
        if uri.contains(":show:") || uri.contains(":episode:") { return UIColor(red: 0.2, green: 0.8, blue: 0.75, alpha: 1) }
        return Style.green
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let text = label.sizeThatFits(CGSize(width: size.width - 56, height: Self.height))
        return CGSize(width: min(size.width, ceil(text.width) + 56), height: Self.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        well.frame = CGRect(x: 6, y: 6, width: bounds.height - 12, height: bounds.height - 12)
        well.layer.cornerRadius = well.bounds.height / 2
        icon.frame = well.bounds
        label.frame = CGRect(x: well.frame.maxX + 8, y: 0, width: max(0, bounds.width - well.frame.maxX - 22), height: bounds.height)
    }

    @objc private func tapped() {
        Haptics.tap()
        SpotifyNavigator.open(item.uri)
    }

    @objc private func down() {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
        }
    }

    @objc private func up() { Style.spring { self.transform = .identity } }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        let uri = item.uri
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            func edit(_ change: @escaping (inout [PinnedItem]) -> Void) {
                var options = UserDefaults.extrasOptions
                change(&options.pinned)
                UserDefaults.extrasOptions = options
                NotificationCenter.default.post(name: .eeveeExtrasChanged, object: nil)
            }
            var actions: [UIMenuElement] = [
                UIAction(title: "Open", image: UIImage(systemName: "arrow.up.right")) { _ in SpotifyNavigator.open(uri) },
            ]
            if let link = SpotifyNavigator.webLink(uri) {
                actions.append(UIAction(title: "Copy Link", image: UIImage(systemName: "link")) { _ in
                    UIPasteboard.general.url = link
                    Haptics.success()
                })
            }
            if UserDefaults.extrasOptions.pinned.first?.uri != uri {
                actions.append(UIAction(title: "Move to Front", image: UIImage(systemName: "arrow.left.to.line")) { _ in
                    edit { pins in
                        guard let index = pins.firstIndex(where: { $0.uri == uri }) else { return }
                        pins.insert(pins.remove(at: index), at: 0)
                    }
                })
            }
            actions.append(UIAction(title: "Unpin", image: UIImage(systemName: "pin.slash"), attributes: .destructive) { _ in
                edit { $0.removeAll { $0.uri == uri } }
            })
            return UIMenu(children: actions)
        }
    }
}

// MARK: - Jump back in

// A cover card for a playlist/album/artist from the on-device listening log.
private final class RecentCard: UIControl {
    static let side: CGFloat = 128
    static var height: CGFloat {
        side + 8 + ceil(titleFont.lineHeight) + 1 + ceil(kindFont.lineHeight)
    }
    private static var titleFont: UIFont { Style.font(.footnote, 13, .semibold, max: 16) }
    private static var kindFont: UIFont { Style.font(.caption1, 12, .medium, max: 14) }

    let entry: RecentContext
    private let cover = UIImageView()
    private let placeholder = UIImageView()
    private let title = UILabel()
    private let kind = UILabel()
    private var loaded: URL?

    init(_ entry: RecentContext) {
        self.entry = entry
        super.init(frame: .zero)
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 14
        cover.layer.cornerCurve = .continuous
        cover.layer.borderWidth = 1 / UIScreen.main.scale
        cover.layer.borderColor = Style.hairline.cgColor
        cover.backgroundColor = UIColor(white: 1, alpha: 0.07)
        cover.isUserInteractionEnabled = false
        addSubview(cover)
        placeholder.contentMode = .center
        placeholder.tintColor = Style.tertiary
        placeholder.image = Style.symbol(Self.symbol(for: entry.kind), 30, .semibold)
        cover.addSubview(placeholder)

        title.text = entry.title.trimmingCharacters(in: .whitespaces).isEmpty ? entry.kind : entry.title
        title.textColor = Style.primary
        kind.text = "\(entry.kind) · \(HomeMoment.ago(entry.lastPlayed))"
        kind.textColor = Style.tertiary
        kind.adjustsFontSizeToFitWidth = true
        kind.minimumScaleFactor = 0.75
        [title, kind].forEach {
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }
        applyFonts()

        isAccessibilityElement = true
        accessibilityLabel = "\(entry.title), \(entry.kind), \(HomeMoment.ago(entry.lastPlayed))"
        accessibilityHint = "Long-press for options"
        accessibilityTraits = .button
        isContextMenuInteractionEnabled = true
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        addTarget(self, action: #selector(down), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(up), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        loadCover()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        title.font = Self.titleFont
        kind.font = Self.kindFont
        setNeedsLayout()
    }

    private static func symbol(for kind: String) -> String {
        switch kind {
        case "Liked Songs": return "heart.fill"
        case "Album": return "square.stack.fill"
        case "Artist": return "person.fill"
        case "Podcast", "Episode", "Your Episodes": return "mic.fill"
        case "Radio": return "dot.radiowaves.left.and.right"
        default: return "music.note.list"
        }
    }

    private func loadCover() {
        guard let raw = entry.artwork, let url = URL(string: raw), loaded != url else { return }
        loaded = url
        ArtworkCache.load(url) { [weak self] image in
            guard let self, self.loaded == url else { return }
            UIView.transition(with: self.cover, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.cover.image = image
                self.placeholder.isHidden = true
            }
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: Self.side, height: Self.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cover.frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        placeholder.frame = cover.bounds
        let titleHeight = ceil(title.font.lineHeight)
        title.frame = CGRect(x: 2, y: Self.side + 8, width: bounds.width - 4, height: titleHeight)
        kind.frame = CGRect(x: 2, y: title.frame.maxY + 1, width: bounds.width - 4, height: ceil(kind.font.lineHeight))
    }

    @objc private func tapped() {
        Haptics.tap()
        SpotifyNavigator.open(entry.uri)
    }

    @objc private func down() {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
        }
    }

    @objc private func up() { Style.spring { self.transform = .identity } }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                         configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        let entry = entry
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            let pinned = Pins.contains(entry.uri)
            var actions: [UIMenuElement] = [
                UIAction(title: "Open", image: UIImage(systemName: "arrow.up.right")) { _ in SpotifyNavigator.open(entry.uri) },
                UIAction(title: pinned ? "Unpin from Home" : "Pin to Home", image: UIImage(systemName: pinned ? "pin.slash" : "pin")) { _ in
                    Pins.toggle(uri: entry.uri, title: entry.title)
                },
            ]
            if let link = SpotifyNavigator.webLink(entry.uri) {
                actions.append(UIAction(title: "Copy Link", image: UIImage(systemName: "link")) { _ in
                    UIPasteboard.general.url = link
                    Haptics.success()
                })
            }
            actions.append(UIAction(title: "Remove from Jump back in", image: UIImage(systemName: "xmark.circle"), attributes: .destructive) { _ in
                ListeningLog.remove(entry.uri)
            })
            return UIMenu(title: entry.title, children: actions)
        }
    }
}

// MARK: - Your listening

// Today, this week and the week's top artist, from the on-device listening log.
private final class StatsCard: UIView {
    static var preferredHeight: CGFloat {
        16 + ceil(captionFont.lineHeight) + 4 + ceil(valueFont.lineHeight) + 14 + WeekBars.height + 16
    }
    private static var captionFont: UIFont { Style.font(.caption2, 11, .bold, max: 13) }
    private static var valueFont: UIFont { Style.font(.title3, 20, .bold, rounded: true, monospacedDigits: true, max: 25) }

    private let glass = makeGlass(radius: 22)
    private let columns = (0..<3).map { _ in (icon: UIImageView(), caption: UILabel(), value: UILabel()) }
    private let dividers = (0..<2).map { _ in UIView() }
    private let empty = UILabel()
    private let week = WeekBars()
    private var shown: ListeningSummary?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(glass)
        addSubview(week)
        let specs: [(String, String, UIColor)] = [
            ("clock.fill", "TODAY", Style.green),
            ("calendar", "7 DAYS", UIColor(red: 0.35, green: 0.62, blue: 1, alpha: 1)),
            ("star.fill", "TOP ARTIST", UIColor(red: 1, green: 0.72, blue: 0.25, alpha: 1)),
        ]
        for (column, spec) in zip(columns, specs) {
            column.icon.image = Style.symbol(spec.0, 10)
            column.icon.tintColor = spec.2
            column.icon.contentMode = .center
            column.caption.text = spec.1
            column.caption.textColor = Style.secondary
            column.value.textColor = Style.primary
            column.value.adjustsFontSizeToFitWidth = true
            column.value.minimumScaleFactor = 0.6
            [column.icon, column.caption, column.value].forEach(addSubview)
        }
        dividers.forEach {
            $0.backgroundColor = Style.hairline
            addSubview($0)
        }
        empty.text = "Play something and your listening time shows up here."
        empty.textColor = Style.secondary
        empty.numberOfLines = 2
        empty.textAlignment = .center
        empty.adjustsFontSizeToFitWidth = true
        empty.minimumScaleFactor = 0.8
        addSubview(empty)
        applyFonts()
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyFonts() {
        columns.forEach {
            $0.caption.font = Self.captionFont
            $0.value.font = Self.valueFont
        }
        empty.font = Style.font(.subheadline, 14, .medium, max: 18)
        setNeedsLayout()
    }

    private static func duration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    func update(_ summary: ListeningSummary) {
        guard summary != shown else { return }
        shown = summary
        let hasData = summary.week >= 60
        empty.isHidden = hasData
        columns.forEach { [$0.icon, $0.caption, $0.value].forEach { $0.isHidden = !hasData } }
        dividers.forEach { $0.isHidden = !hasData }
        week.isHidden = !hasData
        week.update(summary.lastSevenDays)
        columns[0].value.text = Self.duration(summary.today)
        columns[1].value.text = Self.duration(summary.week)
        columns[2].value.text = summary.topArtist ?? "–"
        accessibilityLabel = hasData
            ? "Today \(Self.duration(summary.today)), this week \(Self.duration(summary.week)), top artist \(summary.topArtist ?? "none"), music on \(summary.activeDays) of the last 7 days"
            : empty.text
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        empty.frame = bounds.insetBy(dx: 20, dy: 10)
        let inset: CGFloat = 16
        // The artist column gets more room: names run longer than durations.
        let shares: [CGFloat] = [0.28, 0.3, 0.42]
        let usable = bounds.width - inset * 2
        var x = inset
        let captionHeight = ceil(Self.captionFont.lineHeight)
        for (index, column) in columns.enumerated() {
            let width = usable * shares[index]
            let pad: CGFloat = index == 0 ? 0 : 12
            column.icon.frame = CGRect(x: x + pad, y: 16, width: 12, height: captionHeight)
            column.caption.frame = CGRect(x: x + pad + 16, y: 16, width: width - pad - 16, height: captionHeight)
            column.value.frame = CGRect(x: x + pad, y: 16 + captionHeight + 4, width: width - pad - 4, height: ceil(Self.valueFont.lineHeight))
            if index < dividers.count {
                let top = 16 + captionHeight + 4 + ceil(Self.valueFont.lineHeight)
                dividers[index].frame = CGRect(x: x + width, y: 14, width: 1 / UIScreen.main.scale, height: top - 12)
            }
            x += width
        }
        week.frame = CGRect(x: inset, y: bounds.height - 16 - WeekBars.height, width: usable, height: WeekBars.height)
    }
}

// The last seven days as small bars with weekday initials; today in green.
private final class WeekBars: UIView {
    static let height: CGFloat = 44
    private let bars = (0..<7).map { _ in UIView() }
    private let labels = (0..<7).map { _ in UILabel() }
    private var values: [Double] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false
        for (bar, label) in zip(bars, labels) {
            bar.layer.cornerRadius = 3
            bar.layer.cornerCurve = .continuous
            label.font = Style.font(.caption2, 10, .semibold, max: 12)
            label.textColor = Style.tertiary
            label.textAlignment = .center
            addSubview(bar)
            addSubview(label)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ seconds: [Double]) {
        guard seconds != values else { return }
        values = seconds
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        let today = Calendar.current.component(.weekday, from: Date()) - 1
        for (index, label) in labels.enumerated() {
            label.text = symbols[(today - (6 - index) + 70) % 7]
            label.textColor = index == 6 ? Style.primary : Style.tertiary
        }
        setNeedsLayout()
        if window != nil { Style.spring { self.layoutIfNeeded() } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let labelHeight: CGFloat = 13
        let maxBar = bounds.height - labelHeight - 4
        let peak = max(values.max() ?? 0, 600)
        let slot = bounds.width / 7
        let width = min(18, slot * 0.5)
        for index in 0..<7 {
            let value = index < values.count ? values[index] : 0
            let height = value <= 0 ? 3 : max(4, maxBar * CGFloat(value / peak))
            let x = slot * CGFloat(index) + (slot - width) / 2
            bars[index].frame = CGRect(x: x, y: maxBar - height, width: width, height: height)
            bars[index].backgroundColor = index == 6 ? Style.green : UIColor(white: 1, alpha: value > 0 ? 0.32 : 0.12)
            labels[index].frame = CGRect(x: slot * CGFloat(index), y: bounds.height - labelHeight, width: slot, height: labelHeight)
        }
    }
}

// MARK: - Sound modes (shared by Vibe Tuner and the playlist Sonic Crate)

// Each mode sets the real speed and equalizer engines. Normal puts the user's own equalizer back.
enum SoundMode: Int, CaseIterable {
    case slowed = 0, normal = 1, spedUp = 2, bass = 3

    @UserDefault(key: "eeveeVibe", defaultValue: 1) private static var stored: Int
    @UserDefault(key: "eeveeVibeSavedEqualizer", defaultValue: Data()) private static var savedEqualizer: Data

    static var current: SoundMode { SoundMode(rawValue: stored) ?? .normal }

    var title: String {
        switch self {
        case .slowed: return "Slowed"
        case .normal: return "Normal"
        case .spedUp: return "Sped up"
        case .bass: return "Bass boost"
        }
    }

    static func apply(_ mode: SoundMode) {
        let previous = current
        guard mode != previous else { return }
        stored = mode.rawValue
        // Keep the user's own equalizer while a mode is on, and give it back on Normal.
        if previous == .normal {
            savedEqualizer = (try? JSONEncoder().encode(UserDefaults.equalizerOptions)) ?? Data()
        }
        var eq = UserDefaults.equalizerOptions
        func preset(_ key: String) -> [Double] { Equalizer.presets.first { $0.key == key }?.gains ?? eq.gains }
        let speed: Double
        switch mode {
        case .slowed: eq.enabled = true; eq.gains = preset("warm"); speed = 0.9
        case .spedUp: eq.enabled = true; eq.gains = preset("electronic"); speed = 1.1
        case .bass: eq.enabled = true; eq.gains = preset("bass"); speed = 1
        case .normal:
            if let saved = try? JSONDecoder().decode(EqualizerOptions.self, from: savedEqualizer) { eq = saved }
            speed = 1
        }
        if SpeedPitch.speedAvailable { SpeedPitch.speed = SpeedPitch.snapped(speed) }
        UserDefaults.equalizerOptions = eq
        Equalizer.apply(eq)
    }
}

// MARK: - Sonic Crate (sheet behind the Sound button on playlists)

struct CratePlaylist {
    var title: String
    var detail: String
    var cover: UIImage?
}

// The playlist, the sound modes, the current song with its controls, and what plays next. It's a sheet
// rather than part of the page: anything added to Spotify's playlist header ended up under its buttons.
@available(iOS 15.0, *)
final class SonicCrateController: UIViewController {
    private let playlist: CratePlaylist
    private let onChange: () -> Void
    private let stack = UIStackView()
    private let modeLabel = UILabel()
    private let energy = WaveformView()
    private var chips: [UIButton] = []
    private let art = UIImageView()
    private let song = UILabel()
    private let artist = UILabel()
    private let wave = WaveformView()
    private let elapsed = UILabel()
    private let remaining = UILabel()
    private let play = PlayButton()
    private lazy var nextButton: UIButton = self.round("forward.end.fill", "Next") { SpotifyPlayback.next() }
    private var menuSong: String?
    private let rememberTitle = UILabel()
    private let rememberDetail = UILabel()
    private let remember = UISwitch()
    private var pageURI: String?
    private let replayedTitle = sectionLabel("Most replayed")
    private let replayedRows = (0..<5).map { _ in CrateSongRow() }
    private let nextTitle = sectionLabel("Up next")
    private let nextRows = (0..<4).map { _ in CrateSongRow() }
    private var shownArt: URL?
    private var timer: Timer?

    static func present(_ playlist: CratePlaylist, from view: UIView, onChange: @escaping () -> Void) {
        guard let presenter = topViewController(from: view) else { return }
        let page = SonicCrateController(playlist, onChange: onChange)
        page.overrideUserInterfaceStyle = .dark
        if let sheet = page.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.selectedDetentIdentifier = .large
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 32
        }
        presenter.present(page, animated: true)
    }

    private init(_ playlist: CratePlaylist, onChange: @escaping () -> Void) {
        self.playlist = playlist
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.07, green: 0.09, blue: 0.1, alpha: 1)
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 34),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -16),
        ])
        [header(), soundCard(), playerCard(), replayedTitle].forEach(stack.addArrangedSubview)
        replayedRows.forEach(stack.addArrangedSubview)
        stack.addArrangedSubview(nextTitle)
        nextRows.forEach(stack.addArrangedSubview)
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    // MARK: Parts

    private func label(_ label: UILabel, _ style: UIFont.TextStyle, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor, lines: Int = 1) -> UILabel {
        label.font = Style.font(style, size, weight, max: size + 5)
        label.textColor = color
        label.numberOfLines = lines
        return label
    }

    private func row(_ views: [UIView], spacing: CGFloat) -> UIStackView {
        let row = UIStackView(arrangedSubviews: views)
        row.alignment = .center
        row.spacing = spacing
        return row
    }

    private func column(_ views: [UIView], spacing: CGFloat) -> UIStackView {
        let column = UIStackView(arrangedSubviews: views)
        column.axis = .vertical
        column.spacing = spacing
        return column
    }

    private func card(_ content: UIView) -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor(white: 1, alpha: 0.06)
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 0.75
        card.layer.borderColor = Style.hairline.cgColor
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
        ])
        return card
    }

    private func size(_ view: UIView, _ width: CGFloat?, _ height: CGFloat) {
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        if let width { view.widthAnchor.constraint(equalToConstant: width).isActive = true }
    }

    private func picture(_ view: UIImageView, side: CGFloat, radius: CGFloat) {
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.backgroundColor = UIColor(white: 1, alpha: 0.08)
        view.layer.cornerRadius = radius
        view.layer.cornerCurve = .continuous
        size(view, side, side)
    }

    private func header() -> UIView {
        let cover = UIImageView(image: playlist.cover)
        picture(cover, side: 92, radius: 14)
        let title = label(UILabel(), .title2, 24, .bold, Style.primary, lines: 2)
        title.text = playlist.title
        let detail = label(UILabel(), .footnote, 13, .regular, Style.secondary, lines: 2)
        detail.text = playlist.detail
        detail.isHidden = playlist.detail.isEmpty
        return row([cover, column([title, detail], spacing: 4)], spacing: 14)
    }

    private func soundCard() -> UIView {
        let caption = label(UILabel(), .caption2, 11, .bold, Style.tertiary)
        caption.text = "SOUND"
        _ = label(modeLabel, .caption2, 11, .bold, Style.primary)
        modeLabel.textAlignment = .right
        energy.seed(playlist.title)
        size(energy, nil, 54)
        chips = SoundMode.crateOrder.map { mode in
            let chip = UIButton(type: .system)
            chip.setTitle(mode.title, for: .normal)
            chip.titleLabel?.font = Style.font(.caption1, 12, .semibold, max: 14)
            chip.titleLabel?.adjustsFontSizeToFitWidth = true
            chip.titleLabel?.minimumScaleFactor = 0.7
            chip.layer.cornerRadius = 17
            chip.addAction(UIAction { [weak self] _ in
                Haptics.tap()
                SoundMode.apply(mode)
                if let uri = self?.pageURI, PlaybackRules.sound(for: uri) != nil { PlaybackRules.remember(mode, for: uri) }
                self?.refresh()
                self?.onChange()
            }, for: .touchUpInside)
            size(chip, nil, 34)
            return chip
        }
        let chipRow = row(chips, spacing: 6)
        chipRow.distribution = .fillEqually
        _ = label(rememberTitle, .footnote, 14, .semibold, Style.primary)
        _ = label(rememberDetail, .caption1, 12, .regular, Style.secondary, lines: 2)
        remember.onTintColor = Style.green
        remember.setContentHuggingPriority(.required, for: .horizontal)
        remember.setContentCompressionResistancePriority(.required, for: .horizontal)
        remember.addAction(UIAction { [weak self] _ in
            guard let self, let uri = self.pageURI else { return }
            Haptics.tap()
            PlaybackRules.remember(self.remember.isOn ? SoundMode.current : nil, for: uri)
            self.refresh()
        }, for: .valueChanged)
        let rememberRow = row([column([rememberTitle, rememberDetail], spacing: 1), remember], spacing: 12)
        return card(column([row([caption, modeLabel], spacing: 8), energy, chipRow, rememberRow], spacing: 12))
    }

    private func round(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(Style.symbol(symbol, 14, .bold), for: .normal)
        button.tintColor = Style.primary
        button.backgroundColor = UIColor(white: 1, alpha: 0.12)
        button.layer.cornerRadius = 19
        button.accessibilityLabel = name
        button.addAction(UIAction { _ in Haptics.soft(); action() }, for: .touchUpInside)
        size(button, 38, 38)
        return button
    }

    private func playerCard() -> UIView {
        picture(art, side: 48, radius: 10)
        _ = label(song, .subheadline, 15, .semibold, Style.primary)
        _ = label(artist, .footnote, 13, .regular, Style.secondary)
        for time in [elapsed, remaining] {
            time.font = Style.font(.caption2, 11, .semibold, monospacedDigits: true, max: 13)
            time.textColor = Style.tertiary
            time.setContentHuggingPriority(.required, for: .horizontal)
            time.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        wave.seeks = true
        size(wave, nil, 34)
        size(play, 48, 48)
        play.addAction(UIAction { [weak self] _ in
            Haptics.firm()
            SpotifyPlayback.togglePause()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.refresh() }
        }, for: .touchUpInside)
        let equalizer = round("slider.vertical.3", "Equalizer") { [weak self] in
            guard let self else { return }
            presentEevee(from: self.view) { EqualizerSettingsView() }
        }
        let output = OutputPill()
        size(output, 38, 38)
        let controls = row([equalizer, round("backward.end.fill", "Previous") { SpotifyPlayback.previous() }, play,
                            nextButton, output], spacing: 0)
        controls.distribution = .equalSpacing

        let speaker = UIImageView(image: Style.symbol("speaker.wave.2.fill", 12, .semibold))
        speaker.tintColor = Style.secondary
        speaker.contentMode = .center
        size(speaker, 22, 30)
        let volume = MPVolumeView()
        volume.showsRouteButton = false
        volume.tintColor = Style.primary
        size(volume, nil, 30)
        return card(column([row([art, column([song, artist], spacing: 2)], spacing: 12),
                            row([elapsed, wave, remaining], spacing: 8), controls, row([speaker, volume], spacing: 8)], spacing: 14))
    }

    // MARK: State

    private func refresh() {
        let mode = SoundMode.current
        modeLabel.text = mode.title.uppercased()
        let levels: [SoundMode: CGFloat] = [.slowed: 0.3, .normal: 0.5, .spedUp: 0.8, .bass: 1]
        energy.set(progress: levels[mode] ?? 0.5)
        for (chip, item) in zip(chips, SoundMode.crateOrder) {
            let on = item == mode
            chip.backgroundColor = on ? .white : UIColor(white: 1, alpha: 0.1)
            chip.setTitleColor(on ? .black : Style.primary, for: .normal)
            chip.accessibilityTraits = on ? [.button, .selected] : .button
        }

        if pageURI == nil { pageURI = ListeningLog.uri(ofPageNamed: playlist.title) }
        let kind = pageURI?.contains(":album:") == true ? "album" : pageURI?.contains(":artist:") == true ? "artist" : "playlist"
        let saved = pageURI.flatMap(PlaybackRules.sound)
        rememberTitle.text = "Remember for this \(kind)"
        rememberDetail.text = pageURI == nil ? "Play it once first, then you can save its sound"
            : saved.map { "Always starts with \($0.title)" } ?? "Starts with this sound every time"
        remember.isEnabled = pageURI != nil
        remember.accessibilityLabel = rememberTitle.text
        if remember.isOn != (saved != nil) { remember.setOn(saved != nil, animated: false) }

        let info = SpotifyPlayback.info
        if info?.trackURI != menuSong || nextButton.menu == nil {
            menuSong = info?.trackURI
            nextButton.menu = PlaybackRules.blockMenu(for: info)
        }
        song.text = info?.title ?? "Nothing playing"
        artist.text = info?.artist ?? "Play a song to see it here"
        play.set(playing: info.map { !$0.isPaused } ?? false)
        wave.seed(info?.trackURI ?? info?.title ?? "")
        let timing = info == nil ? nil : SpotifyPlayback.timing
        wave.set(progress: timing.map { CGFloat($0.position / $0.duration) } ?? 0)
        wave.set(song: info?.trackURI, duration: timing?.duration ?? 0)
        elapsed.text = timing.map { Style.time($0.position) } ?? "0:00"
        remaining.text = timing.map { "-" + Style.time($0.duration - $0.position) } ?? "0:00"
        if info?.artworkURL != shownArt {
            shownArt = info?.artworkURL
            art.image = nil
            if let url = shownArt {
                ArtworkCache.load(url) { [weak self] image in
                    if self?.shownArt == url { self?.art.image = image }
                }
            }
        }

        let replayed = ListeningLog.mostReplayed(onPageNamed: playlist.title, limit: replayedRows.count)
        replayedTitle.isHidden = replayed.isEmpty
        for (index, row) in replayedRows.enumerated() {
            row.isHidden = index >= replayed.count
            guard index < replayed.count else { continue }
            let song = replayed[index]
            row.show((song.title, song.artist, song.artwork.flatMap(SpotifyPlayback.imageURL)), note: "\(song.count) plays")
        }

        let queue = info == nil ? [] : SpotifyPlayback.upNext(nextRows.count) ?? []
        nextTitle.isHidden = queue.isEmpty
        for (index, row) in nextRows.enumerated() {
            row.isHidden = index >= queue.count
            if index < queue.count { row.show(queue[index]) }
        }
    }
}

private extension SoundMode {
    static let crateOrder: [SoundMode] = [.normal, .slowed, .spedUp, .bass]
}

private final class CrateSongRow: UIView {
    private let art = UIImageView()
    private let title = UILabel()
    private let artist = UILabel()
    private let note = UILabel()
    private var shown: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Just under required: a stack view collapses hidden rows to zero height.
        let height = heightAnchor.constraint(equalToConstant: 48)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = 8
        art.backgroundColor = UIColor(white: 1, alpha: 0.08)
        title.font = Style.font(.subheadline, 15, .semibold, max: 18)
        title.textColor = Style.primary
        artist.font = Style.font(.footnote, 13, .regular, max: 16)
        artist.textColor = Style.secondary
        note.font = Style.font(.caption1, 12, .semibold, monospacedDigits: true, max: 14)
        note.textColor = Style.secondary
        note.textAlignment = .right
        [art, title, artist, note].forEach(addSubview)
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ track: (title: String, artist: String, artwork: URL?), note text: String? = nil) {
        title.text = track.title
        artist.text = track.artist
        note.text = text
        setNeedsLayout()
        accessibilityLabel = [track.title, track.artist, text].compactMap { $0 }.joined(separator: ", ")
        guard track.artwork != shown else { return }
        shown = track.artwork
        art.image = nil
        guard let url = track.artwork else { return }
        ArtworkCache.load(url) { [weak self] image in
            if self?.shown == url { self?.art.image = image }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        art.frame = CGRect(x: 0, y: 0, width: 48, height: 48)
        let noteWidth = note.text == nil ? 0 : ceil(note.intrinsicContentSize.width) + 8
        note.frame = CGRect(x: bounds.width - noteWidth, y: 0, width: noteWidth, height: 48)
        let width = max(0, bounds.width - 60 - noteWidth)
        title.frame = CGRect(x: 60, y: 4, width: width, height: 21)
        artist.frame = CGRect(x: 60, y: 25, width: width, height: 19)
    }
}

// MARK: - Page strips (Search: Era & Genre Horizon)

struct EeveeStripsGroup: HookGroup {}

enum PageStripSettings {
    @UserDefault(key: "eeveeSearchHorizon", defaultValue: true) static var searchHorizon: Bool
    @UserDefault(key: "eeveePlaylistCrate", defaultValue: true) static var playlistCrate: Bool
}

private class StripView: UIView {
    var onHeightChange: (() -> Void)?
    func preferredHeight(for width: CGFloat) -> CGFloat { 0 }
}

// Puts a strip above a Spotify page's list, the same way Eevee Home sits above the Home feed:
// extra top inset, our view in the inset area, re-applied whenever Spotify resets the inset.
private enum PageStrip {
    private static var key: UInt8 = 0

    private final class State {
        let strip: StripView
        weak var list: UIScrollView?
        var applied: CGFloat = 0
        var expected: CGFloat?
        var applying = false
        var scrolled = false
        var watch: NSKeyValueObservation?
        var fights: [Date] = []
        var gaveUp = false
        // Keeps the strip from showing through Spotify's search bar and the status bar.
        let blur = TopBlur()
        var offsetWatch: NSKeyValueObservation?
        init(_ strip: StripView) { self.strip = strip }
    }

    private static var noted = Set<String>()

    private static func note(_ page: UIViewController, _ text: String) {
        let key = NSStringFromClass(type(of: page)) + text.prefix(8)
        guard noted.insert(key).inserted else { return }
        PremiumDiag.note("strip \(NSStringFromClass(type(of: page)).suffix(28)): \(text)")
    }

    // The page's main vertical list: the largest scroll view spanning the page, searched deep
    // (playlist pages nest it in child controllers). Horizontal shelves are skipped.
    private static func mainList(in root: UIView) -> UIScrollView? {
        var best: UIScrollView?
        var level = [root]
        for _ in 0..<10 where !level.isEmpty {
            var next: [UIView] = []
            for view in level {
                for sub in view.subviews where !sub.isHidden && sub.alpha > 0.01 {
                    if let scroll = sub as? UIScrollView, !(scroll is UITextView),
                       scroll.bounds.width >= root.bounds.width * 0.9, scroll.bounds.height >= root.bounds.height * 0.5,
                       scroll.contentSize.width <= scroll.bounds.width + 1 {
                        if best == nil || scroll.bounds.height > best!.bounds.height { best = scroll }
                        continue
                    }
                    next.append(sub)
                }
            }
            if best != nil { break }
            level = next
        }
        return best
    }

    static func install(in page: UIViewController, make: () -> StripView) {
        guard let root = page.viewIfLoaded, root.window != nil, root.bounds.width > 0 else { return }
        guard let list = mainList(in: root) ?? HomeGradient.list(in: root), list.bounds.width > 0 else {
            if root.bounds.height > 300 { note(page, "no list found") }
            return
        }
        note(page, "installed in \(NSStringFromClass(type(of: list)).suffix(40))")
        let state: State
        if let existing = objc_getAssociatedObject(page, &key) as? State {
            state = existing
        } else {
            state = State(make())
            objc_setAssociatedObject(page, &key, state, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        if state.list !== list {
            state.list = list
            state.watch = list.observe(\.contentInset, options: [.new]) { [weak state] list, _ in
                guard let state else { return }
                apply(state, to: list, adjustOffset: false)
            }
            state.offsetWatch = list.observe(\.contentOffset) { [weak state] list, _ in
                guard let state else { return }
                placeBlur(state, in: list)
            }
            state.strip.onHeightChange = { [weak state, weak list] in
                guard let state, let list else { return }
                apply(state, to: list)
            }
        }
        apply(state, to: list)
    }

    private static func apply(_ state: State, to list: UIScrollView, adjustOffset: Bool = true) {
        guard !state.applying, !state.gaveUp else { return }
        state.applying = true
        defer { state.applying = false }
        let height = state.strip.preferredHeight(for: list.bounds.width)
        let current = list.contentInset.top
        let base = state.expected == current ? current - state.applied : current
        let wanted = base + height
        if abs(current - wanted) > 0.5 {
            // The page keeps resetting its inset: back off rather than loop against it.
            let now = Date()
            state.fights = state.fights.filter { now.timeIntervalSince($0) < 3 } + [now]
            if state.fights.count > 12 {
                state.gaveUp = true
                state.watch = nil
                state.offsetWatch = nil
                state.blur.removeFromSuperview()
                state.strip.removeFromSuperview()
                list.contentInset.top = base
                PremiumDiag.note("strip: page keeps resetting its layout, strip removed")
                return
            }
            list.contentInset.top = wanted
            // Scroll to the strip once, on first install only: doing it again later fought the
            // user's scrolling and made the page jump back to the top.
            if adjustOffset, !state.scrolled, !list.isTracking, !list.isDecelerating {
                list.contentOffset.y = -list.adjustedContentInset.top
            }
        }
        if adjustOffset { state.scrolled = true }
        state.applied = height
        state.expected = wanted
        // Behind the page's own views, so a sticky header or nav bar scrolls over the strip.
        if state.strip.superview !== list { list.insertSubview(state.strip, at: 0) }
        // Top of the whole inset: pages with a header in the inset (playlists) keep it right
        // below the strip instead of the strip covering it.
        let frame = CGRect(x: 0, y: -wanted, width: list.bounds.width, height: height)
        if state.strip.frame != frame { state.strip.frame = frame }
        if state.blur.superview !== list { list.insertSubview(state.blur, aboveSubview: state.strip) }
        placeBlur(state, in: list)
    }

    private static func placeBlur(_ state: State, in list: UIScrollView) {
        let top = list.adjustedContentInset.top
        let frame = CGRect(x: 0, y: list.contentOffset.y, width: list.bounds.width, height: max(0, top - state.applied) + 12)
        if state.blur.frame != frame { state.blur.frame = frame }
        state.blur.show(list.contentOffset.y + top > 8)
    }
}

private func sectionLabel(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = Style.font(.headline, 17, .bold, max: 21)
    label.textColor = Style.primary
    return label
}

private func openSearch(_ base: String, era: SearchHorizonQueries.Era?) {
    let year = Calendar.current.component(.year, from: Date())
    guard let uri = SearchHorizonQueries.uri(for: SearchHorizonQueries.query(base, era: era, currentYear: year)) else { return }
    Haptics.tap()
    SpotifyNavigator.open(uri)
}

// MARK: Era & Genre Horizon

private final class EraHorizonStrip: StripView, UITextFieldDelegate {
    private let eraTitle = sectionLabel("Decades & Era Horizon")
    private let eraCaption = UILabel()
    private let timeline = UIView()
    private let line = UIView()
    private let timelineGlass = makeGlass(radius: 16)
    private var eraButtons: [UIButton] = []
    private var eraMarks: [UIImageView] = []
    private let lyricCaption = UILabel()
    private let genreTitle = sectionLabel("Genre Geography")
    private let genreScroll = UIScrollView()
    private var genreCards: [UIControl] = []
    private let soundTitle = sectionLabel("Instrumental & Sonic Filters")
    private let soundScroll = UIScrollView()
    private var soundChips: [UIButton] = []
    private let lyricTitle = sectionLabel("Quick Lyric Fragment Finder")
    private let lyricGlass = makeGlass(radius: 16)
    private let lyricField = UITextField()
    private var era: SearchHorizonQueries.Era?

    private static let cardSize = CGSize(width: 120, height: 196)
    private static let timelineHeight: CGFloat = 66
    private static let lyricHeight: CGFloat = 94
    private static let lilac = UIColor(red: 0.66, green: 0.55, blue: 1, alpha: 1)
    private static let amber = UIColor(red: 1, green: 0.72, blue: 0.3, alpha: 1)
    private static let soundSymbols = ["guitars.fill", "pianokeys", "music.quarternote.3", "pianokeys.inverse", "hifispeaker.fill", "waveform", "music.mic"]
    private static let palettes: [(UIColor, UIColor, String)] = [
        (UIColor(red: 0.85, green: 0.45, blue: 0.30, alpha: 1), UIColor(red: 0.30, green: 0.22, blue: 0.40, alpha: 1), "guitars"),
        (UIColor(red: 0.95, green: 0.35, blue: 0.65, alpha: 1), UIColor(red: 0.25, green: 0.15, blue: 0.55, alpha: 1), "sun.horizon.fill"),
        (UIColor(red: 0.45, green: 0.65, blue: 0.75, alpha: 1), UIColor(red: 0.20, green: 0.26, blue: 0.36, alpha: 1), "cloud.rain.fill"),
        (UIColor(red: 0.55, green: 0.35, blue: 0.95, alpha: 1), UIColor(red: 0.12, green: 0.10, blue: 0.30, alpha: 1), "waveform"),
        (UIColor(red: 0.90, green: 0.25, blue: 0.25, alpha: 1), UIColor(red: 0.18, green: 0.08, blue: 0.10, alpha: 1), "car.fill"),
        (UIColor(red: 0.30, green: 0.90, blue: 0.80, alpha: 1), UIColor(red: 0.35, green: 0.15, blue: 0.60, alpha: 1), "sparkles"),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        [eraTitle, eraCaption, timeline, genreTitle, genreScroll, soundTitle, soundScroll, lyricTitle, lyricGlass, lyricCaption, lyricField].forEach(addSubview)
        eraCaption.font = Style.font(.caption1, 12, .regular, max: 14)
        eraCaption.textColor = Style.secondary
        line.backgroundColor = UIColor(white: 1, alpha: 0.22)
        timeline.addSubview(timelineGlass)
        timeline.addSubview(line)
        eraMarks = SearchHorizonQueries.eras.map { era in
            let mark = UIImageView(image: Style.symbol(era.to == nil ? "star.fill" : "diamond.fill", 13, .bold))
            mark.contentMode = .center
            timeline.addSubview(mark)
            return mark
        }
        eraButtons = SearchHorizonQueries.eras.enumerated().map { index, era in
            let button = UIButton(type: .system)
            button.tag = index
            button.setTitle(era.title, for: .normal)
            button.titleLabel?.font = Style.font(.caption1, 12, .semibold, max: 13)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.contentVerticalAlignment = .bottom
            button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 0, bottom: 11, right: 0)
            button.addTarget(self, action: #selector(eraTapped(_:)), for: .touchUpInside)
            timeline.addSubview(button)
            return button
        }
        for scroll in [genreScroll, soundScroll] {
            scroll.showsHorizontalScrollIndicator = false
            scroll.alwaysBounceHorizontal = true
            scroll.clipsToBounds = false
        }
        genreCards = SearchHorizonQueries.genres.enumerated().map { index, genre in
            let card = makeGenreCard(genre, palette: Self.palettes[index % Self.palettes.count])
            card.tag = index
            card.addTarget(self, action: #selector(genreTapped(_:)), for: .touchUpInside)
            genreScroll.addSubview(card)
            return card
        }
        soundChips = SearchHorizonQueries.sounds.enumerated().map { index, sound in
            let chip = UIButton(type: .system)
            chip.tag = index
            chip.setTitle(sound, for: .normal)
            chip.setTitleColor(Style.primary, for: .normal)
            chip.titleLabel?.font = Style.font(.footnote, 13, .medium, max: 16)
            chip.backgroundColor = UIColor(white: 1, alpha: 0.10)
            chip.layer.borderWidth = 0.75
            chip.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
            chip.contentEdgeInsets = UIEdgeInsets(top: 0, left: 13, bottom: 0, right: 14)
            if index < Self.soundSymbols.count, let icon = Style.symbol(Self.soundSymbols[index], 11, .semibold) {
                chip.setImage(icon, for: .normal)
                chip.setTitle(" " + sound, for: .normal)
                chip.tintColor = Self.lilac
                chip.accessibilityLabel = sound
            }
            chip.addTarget(self, action: #selector(soundTapped(_:)), for: .touchUpInside)
            soundScroll.addSubview(chip)
            return chip
        }
        lyricField.attributedPlaceholder = NSAttributedString(string: "“dancing in the kitchen”", attributes: [.foregroundColor: Style.tertiary])
        lyricCaption.text = "Remember a lyric? Type a phrase…"
        lyricCaption.font = Style.font(.caption1, 12, .regular, max: 14)
        lyricCaption.textColor = Style.secondary
        lyricField.accessibilityLabel = "Lyric phrase"
        lyricField.backgroundColor = UIColor(white: 1, alpha: 0.08)
        lyricField.layer.cornerRadius = 11
        lyricField.layer.cornerCurve = .continuous
        lyricField.textColor = Style.primary
        lyricField.font = Style.font(.body, 16, .regular, max: 20)
        lyricField.returnKeyType = .search
        lyricField.clearButtonMode = .whileEditing
        // In a plain container: a text field shrinks a bare image view to the icon, against the edge.
        let quote = UIImageView(image: Style.symbol("text.quote", 15, .semibold))
        quote.tintColor = Style.tertiary
        quote.contentMode = .center
        quote.frame = CGRect(x: 0, y: 0, width: 38, height: 44)
        let quoteBox = UIView(frame: quote.frame)
        quoteBox.addSubview(quote)
        lyricField.leftView = quoteBox
        lyricField.leftViewMode = .always
        lyricField.delegate = self
        refreshEra()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func makeGenreCard(_ genre: SearchHorizonQueries.Genre, palette: (UIColor, UIColor, String)) -> UIControl {
        let card = UIControl()
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.layer.borderWidth = 0.75
        card.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        card.backgroundColor = UIColor(white: 1, alpha: 0.07)
        let side = Self.cardSize.width - 18
        let picture = UIImageView(image: Self.genrePicture(palette, side: side))
        picture.frame = CGRect(x: 9, y: 9, width: side, height: side)
        picture.layer.cornerRadius = 10
        picture.layer.cornerCurve = .continuous
        picture.clipsToBounds = true
        let title = UILabel()
        title.text = genre.title
        title.numberOfLines = 2
        title.font = Style.font(.footnote, 13, .bold, max: 14)
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.8
        title.textColor = .white
        let tags = UILabel()
        tags.text = genre.tags
        tags.numberOfLines = 2
        tags.font = Style.font(.caption2, 11, .regular, max: 12)
        tags.textColor = Style.secondary
        let w = side - 2
        let titleHeight = min(ceil(title.font.lineHeight) * 2, ceil(title.sizeThatFits(CGSize(width: w, height: 60)).height))
        title.frame = CGRect(x: 10, y: picture.frame.maxY + 8, width: w, height: titleHeight)
        let tagsHeight = min(Self.cardSize.height - title.frame.maxY - 10, ceil(tags.sizeThatFits(CGSize(width: w, height: 60)).height))
        tags.frame = CGRect(x: 10, y: title.frame.maxY + 2, width: w, height: tagsHeight)
        [picture, title, tags].forEach { $0.isUserInteractionEnabled = false; card.addSubview($0) }
        card.isAccessibilityElement = true
        card.accessibilityLabel = "\(genre.title), \(genre.tags)"
        card.accessibilityTraits = .button
        return card
    }

    // A small drawn cover per genre: its colours, a glow and a big emblem; the horizon one gets a striped sun over a grid.
    private static func genrePicture(_ palette: (UIColor, UIColor, String), side: CGFloat) -> UIImage {
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size).image { renderer in
            let context = renderer.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            func gradient(_ colors: [UIColor]) -> CGGradient? {
                CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: nil)
            }
            if let fill = gradient([palette.1, palette.0]) {
                context.drawLinearGradient(fill, start: .zero, end: CGPoint(x: 0, y: side), options: [])
            }
            let center = CGPoint(x: side / 2, y: side * 0.46)
            if let glow = gradient([UIColor(white: 1, alpha: 0.35), UIColor(white: 1, alpha: 0)]) {
                context.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: side * 0.55, options: [])
            }
            guard palette.2 == "sun.horizon.fill" else {
                guard let emblem = Style.symbol(palette.2, side * 0.44, .semibold)?.withTintColor(UIColor(white: 1, alpha: 0.92), renderingMode: .alwaysOriginal) else { return }
                context.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: UIColor(white: 0, alpha: 0.4).cgColor)
                emblem.draw(at: CGPoint(x: (side - emblem.size.width) / 2, y: (side - emblem.size.height) / 2))
                return
            }
            let horizon = side * 0.66, radius = side * 0.3
            context.saveGState()
            context.addEllipse(in: CGRect(x: side / 2 - radius, y: horizon - radius * 1.6, width: radius * 2, height: radius * 2))
            context.clip()
            if let sun = gradient([UIColor(red: 1, green: 0.85, blue: 0.4, alpha: 1), UIColor(red: 1, green: 0.3, blue: 0.55, alpha: 1)]) {
                context.drawLinearGradient(sun, start: CGPoint(x: 0, y: horizon - radius * 1.6), end: CGPoint(x: 0, y: horizon), options: .drawsAfterEndLocation)
            }
            context.setFillColor(palette.1.cgColor)
            for stripe in 0..<4 {
                context.fill(CGRect(x: 0, y: horizon - radius * 0.7 + CGFloat(stripe) * radius * 0.2, width: side, height: 1 + CGFloat(stripe) * 0.6))
            }
            context.restoreGState()
            context.setFillColor(UIColor(red: 0.1, green: 0.05, blue: 0.25, alpha: 1).cgColor)
            context.fill(CGRect(x: 0, y: horizon, width: side, height: side - horizon))
            context.setStrokeColor(UIColor(red: 1, green: 0.4, blue: 0.85, alpha: 0.8).cgColor)
            context.setLineWidth(0.8)
            for step in -6...6 {
                context.move(to: CGPoint(x: side / 2 + CGFloat(step) * side * 0.07, y: horizon))
                context.addLine(to: CGPoint(x: side / 2 + CGFloat(step) * side * 0.24, y: side))
            }
            for step in 0..<5 {
                let y = horizon + (side - horizon) * CGFloat(step * step) / 16
                context.move(to: CGPoint(x: 0, y: y))
                context.addLine(to: CGPoint(x: side, y: y))
            }
            context.strokePath()
        }
    }

    private func refreshEra() {
        for (index, button) in eraButtons.enumerated() {
            let selected = era == SearchHorizonQueries.eras[index]
            let color = SearchHorizonQueries.eras[index].to == nil ? Self.amber : Self.lilac
            button.setTitleColor(selected ? Style.primary : color == Self.amber ? Self.amber : Style.secondary, for: .normal)
            button.backgroundColor = selected ? UIColor(white: 1, alpha: 0.12) : .clear
            eraMarks[index].tintColor = selected ? .white : color
            eraMarks[index].transform = selected ? CGAffineTransform(scaleX: 1.35, y: 1.35) : .identity
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
        eraCaption.text = era.map { "Genres, sounds and lyrics below search the \($0.title). Tap again to clear." }
            ?? "Pick an era to narrow everything below."
    }

    @objc private func eraTapped(_ sender: UIButton) {
        Haptics.tap()
        let picked = SearchHorizonQueries.eras[sender.tag]
        era = era == picked ? nil : picked
        Style.spring { self.refreshEra() }
    }

    @objc private func genreTapped(_ sender: UIControl) { openSearch(SearchHorizonQueries.genres[sender.tag].query, era: era) }
    @objc private func soundTapped(_ sender: UIButton) { openSearch(SearchHorizonQueries.sounds[sender.tag], era: era) }

    // The lyric card sits where the keyboard opens, so bring it up under the search bar.
    func textFieldDidBeginEditing(_ textField: UITextField) {
        guard let list = superview as? UIScrollView else { return }
        list.keyboardDismissMode = .onDrag
        let bar = list.adjustedContentInset.top - bounds.height
        list.setContentOffset(CGPoint(x: 0, y: frame.minY + lyricTitle.frame.minY - max(0, bar) - 12), animated: true)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let text = textField.text ?? ""
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        textField.resignFirstResponder()
        openSearch(text, era: era)
        return true
    }

    private var titleHeight: CGFloat { ceil(Style.font(.headline, 17, .bold, max: 21).lineHeight) }
    private var captionHeight: CGFloat { ceil(Style.font(.caption1, 12, .regular, max: 14).lineHeight) }

    override func preferredHeight(for width: CGFloat) -> CGFloat {
        let t = titleHeight
        return 8 + t + 2 + captionHeight + 10 + Self.timelineHeight + 22 + t + 10 + Self.cardSize.height + 22 + t + 10 + 34 + 22 + t + 10 + Self.lyricHeight + 24
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let m = Style.margin, w = bounds.width - m * 2, t = titleHeight
        var y: CGFloat = 8
        eraTitle.frame = CGRect(x: m, y: y, width: w, height: t); y += t + 2
        eraCaption.frame = CGRect(x: m, y: y, width: w, height: captionHeight); y += captionHeight + 10
        timeline.frame = CGRect(x: m, y: y, width: w, height: Self.timelineHeight)
        timelineGlass.frame = timeline.bounds
        let slot = (w - 12) / CGFloat(eraButtons.count)
        line.frame = CGRect(x: 6 + slot / 2, y: 22.5, width: w - 12 - slot, height: 1)
        for (index, button) in eraButtons.enumerated() {
            button.frame = CGRect(x: 6 + CGFloat(index) * slot + 1, y: 5, width: slot - 2, height: Self.timelineHeight - 10)
            button.layer.cornerRadius = 12
            eraMarks[index].bounds = CGRect(x: 0, y: 0, width: 20, height: 20)
            eraMarks[index].center = CGPoint(x: button.frame.midX, y: 23)
        }
        y += Self.timelineHeight + 22
        genreTitle.frame = CGRect(x: m, y: y, width: w, height: t); y += t + 10
        genreScroll.frame = CGRect(x: 0, y: y, width: bounds.width, height: Self.cardSize.height)
        var x = m
        for card in genreCards {
            card.frame = CGRect(origin: CGPoint(x: x, y: 0), size: Self.cardSize)
            x += Self.cardSize.width + 10
        }
        genreScroll.contentSize = CGSize(width: x - 10 + m, height: Self.cardSize.height)
        y += Self.cardSize.height + 22
        soundTitle.frame = CGRect(x: m, y: y, width: w, height: t); y += t + 10
        soundScroll.frame = CGRect(x: 0, y: y, width: bounds.width, height: 34)
        x = m
        for chip in soundChips {
            let size = chip.sizeThatFits(CGSize(width: 300, height: 34))
            chip.frame = CGRect(x: x, y: 0, width: size.width, height: 34)
            chip.layer.cornerRadius = 17
            x += size.width + 8
        }
        soundScroll.contentSize = CGSize(width: x - 8 + m, height: 34)
        y += 34 + 22
        lyricTitle.frame = CGRect(x: m, y: y, width: w, height: t); y += t + 10
        lyricGlass.frame = CGRect(x: m, y: y, width: w, height: Self.lyricHeight)
        lyricCaption.frame = CGRect(x: m + 14, y: y + 11, width: w - 28, height: captionHeight)
        lyricField.frame = CGRect(x: m + 12, y: y + Self.lyricHeight - 12 - 42, width: w - 24, height: 42)
    }
}

// MARK: Hooks

class SearchHorizonHook: ClassHook<UIViewController> {
    typealias Group = EeveeStripsGroup
    static let targetName = "_TtC21Browse_BrowsePageImpl24BrowsePageViewController"

    func viewDidLayoutSubviews() {
        orig.viewDidLayoutSubviews()
        guard PageStripSettings.searchHorizon else { return }
        PageStrip.install(in: target) { EraHorizonStrip() }
    }
}

func activateEeveeStrips() {
    guard PageStripSettings.searchHorizon else { return }
    guard NSClassFromString(SearchHorizonHook.targetName) != nil else {
        PremiumDiag.note("eevee strips skipped, missing " + SearchHorizonHook.targetName)
        return
    }
    EeveeStripsGroup().activate()
    PremiumDiag.note("eevee strips active")
}

import UIKit
import WebKit

enum Layout { case columns, grid, cascade, maximize }

/// Il desktop: finestre libere o affiancate e la barra in basso.
/// Sta sull'iPhone (modalità specchio) oppure negli occhiali.
final class DesktopViewController: UIViewController {
    let desk = UIView()
    let bar = TaskBar()
    let cursor = CursorView()
    private(set) var windows: [BrowserWindow] = []
    weak var active: BrowserWindow?
    private var saveWork: DispatchWorkItem?
    private var restored = false

    var showsCursor = false {
        didSet {
            loadViewIfNeeded()
            cursor.isHidden = !showsCursor
            if showsCursor && !oldValue {
                cursor.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            }
        }
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .bottom }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        desk.clipsToBounds = true
        view.addSubview(desk)
        view.addSubview(bar)
        cursor.isHidden = !showsCursor
        view.addSubview(cursor)
        bar.desktop = self
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: .gdPrefs, object: nil)
        restore()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let s = view.safeAreaInsets, b = view.bounds
        let barH: CGFloat = 56
        // la barra arriva fino al bordo inferiore; lo spazio della Home è solo margine interno
        bar.frame = CGRect(x: 0, y: b.height - barH - s.bottom, width: b.width, height: barH + s.bottom)
        bar.insets = s
        desk.frame = CGRect(x: s.left, y: s.top, width: max(0, b.width - s.left - s.right),
                            height: max(0, bar.frame.minY - s.top))
        windows.forEach { $0.layoutIn(desk.bounds) }
        view.bringSubviewToFront(cursor)
        clampCursor()
    }

    @objc private func prefsChanged() {
        bar.restyle()
    }

    // MARK: finestre

    @discardableResult
    func openWindow(url: URL? = nil, configuration: WKWebViewConfiguration? = nil,
                    norm: CGRect? = nil, desktopMode: Bool = false) -> BrowserWindow {
        loadViewIfNeeded()
        let w = BrowserWindow(configuration: configuration)
        w.desktop = self
        w.desktopMode = desktopMode
        w.norm = norm ?? nextCascade()
        windows.append(w)
        desk.addSubview(w)
        w.layoutIn(desk.bounds)
        if configuration == nil {
            if let u = url { w.load(u) } else { w.showStart() }
        }
        activate(w)
        scheduleSave()
        return w
    }

    private func nextCascade() -> CGRect {
        let i = CGFloat(windows.count % 6)
        return CGRect(x: 0.04 + i * 0.045, y: 0.03 + i * 0.05, width: 0.6, height: 0.82)
    }

    func activate(_ w: BrowserWindow) {
        if w.isMinimized { w.isMinimized = false }
        active = w
        desk.bringSubviewToFront(w)
        windows.forEach { $0.setActive($0 === w) }
        bar.reload()
    }

    func close(_ w: BrowserWindow) {
        guard windows.contains(where: { $0 === w }) else { return }
        w.teardown()
        w.removeFromSuperview()
        windows.removeAll { $0 === w }
        if active === w {
            active = nil
            if let n = windows.last(where: { !$0.isMinimized }) { activate(n) }
        }
        bar.reload()
        scheduleSave()
    }

    func minimize(_ w: BrowserWindow) {
        w.isMinimized = true
        if active === w {
            active = nil
            if let n = windows.last(where: { !$0.isMinimized }) { activate(n) } else { windows.forEach { $0.setActive(false) } }
        }
        bar.reload()
        scheduleSave()
    }

    /// Passa alla finestra successiva.
    func cycle() {
        guard !windows.isEmpty else { return }
        let i = windows.firstIndex(where: { $0 === active }) ?? -1
        activate(windows[(i + 1) % windows.count])
    }

    func arrange(_ l: Layout) {
        var vis = windows.filter { !$0.isMinimized }
        if let a = active, let i = vis.firstIndex(where: { $0 === a }) {
            vis.remove(at: i)
            vis.insert(a, at: 0)
        }
        guard !vis.isEmpty else { return }
        switch l {
        case .maximize:
            (active ?? vis[0]).toggleMax()
            return
        case .columns:
            let n = vis.count
            if n > 3 { arrange(.grid); return }
            for (i, w) in vis.enumerated() {
                w.setNorm(CGRect(x: CGFloat(i) / CGFloat(n), y: 0, width: 1 / CGFloat(n), height: 1))
            }
        case .grid:
            let cols = vis.count <= 4 ? min(2, vis.count) : 3
            let rows = Int((Double(vis.count) / Double(cols)).rounded(.up))
            for (i, w) in vis.enumerated() {
                let r = i / cols, c = i % cols
                w.setNorm(CGRect(x: CGFloat(c) / CGFloat(cols), y: CGFloat(r) / CGFloat(rows),
                                 width: 1 / CGFloat(cols), height: 1 / CGFloat(rows)))
            }
        case .cascade:
            for (i, w) in vis.reversed().enumerated() {
                let k = CGFloat(i % 6)
                w.setNorm(CGRect(x: 0.04 + k * 0.045, y: 0.03 + k * 0.05, width: 0.6, height: 0.82))
            }
            vis.reversed().forEach { desk.bringSubviewToFront($0) }
        }
        UIView.animate(withDuration: 0.22) {
            self.windows.forEach { $0.layoutIn(self.desk.bounds) }
        }
        scheduleSave()
    }

    // MARK: cursore (desktop negli occhiali, comandato dal touchpad dell'iPhone)

    func moveCursor(by d: CGPoint) {
        cursor.center = CGPoint(x: cursor.center.x + d.x, y: cursor.center.y + d.y)
        clampCursor()
    }

    private func clampCursor() {
        let b = view.bounds
        cursor.center = CGPoint(x: min(max(cursor.center.x, 0), b.width), y: min(max(cursor.center.y, 0), b.height))
    }

    private func window(containing v: UIView) -> BrowserWindow? {
        var x: UIView? = v
        while let c = x {
            if let w = c as? BrowserWindow { return w }
            x = c.superview
        }
        return nil
    }

    private func button(containing v: UIView, stopAt stop: UIView?) -> UIButton? {
        var x: UIView? = v
        while let c = x, c !== stop {
            if let b = c as? UIButton { return b }
            x = c.superview
        }
        return nil
    }

    func click() {
        let p = cursor.center
        cursor.pulse()
        guard let hit = view.hitTest(p, with: nil) else { return }
        let w = window(containing: hit)
        if let w = w { activate(w) }
        if let w = w {
            let pw = w.web.convert(p, from: view)
            if w.web.bounds.contains(pw) {
                w.clickAt(pw)
                return
            }
        }
        if let b = button(containing: hit, stopAt: nil) {
            b.sendActions(for: .touchUpInside)
        }
    }

    func scroll(by d: CGPoint) {
        let p = cursor.center
        var target: BrowserWindow?
        if let hit = view.hitTest(p, with: nil) { target = window(containing: hit) }
        guard let w = target ?? active else { return }
        w.scroll(by: d, at: w.web.convert(p, from: view))
    }

    private enum Drag { case move(BrowserWindow), resize(BrowserWindow) }
    private var drag: Drag?

    func dragBegan() {
        drag = nil
        guard let hit = view.hitTest(cursor.center, with: nil), let w = window(containing: hit) else { return }
        activate(w)
        if hit.isDescendant(of: w.resizeHandle) {
            drag = .resize(w)
        } else if hit.isDescendant(of: w.titleBar), button(containing: hit, stopAt: w.titleBar) == nil {
            drag = .move(w)
        }
    }

    func dragMoved(_ d: CGPoint) {
        moveCursor(by: d)
        switch drag {
        case .move(let w)?: w.moveBy(d)
        case .resize(let w)?: w.resizeBy(d)
        case nil: break
        }
    }

    func dragEnded() {
        drag = nil
        scheduleSave()
    }

    // MARK: sessione salvata (finestre e siti aperti)

    private struct Saved: Codable {
        var url: String?
        var x, y, w, h: Double
        var max: Bool
        var min: Bool
        var desk: Bool
        var zoom: Double
    }

    func scheduleSave() {
        guard restored else { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func saveNow() {
        guard restored else { return }
        let arr = windows.map {
            Saved(url: $0.currentURLString, x: Double($0.norm.minX), y: Double($0.norm.minY),
                  w: Double($0.norm.width), h: Double($0.norm.height),
                  max: $0.maximized, min: $0.isMinimized, desk: $0.desktopMode, zoom: Double($0.web.pageZoom))
        }
        if let d = try? JSONEncoder().encode(arr) { UserDefaults.standard.set(d, forKey: "session") }
    }

    private func restore() {
        defer { restored = true }
        guard let d = UserDefaults.standard.data(forKey: "session"),
              let arr = try? JSONDecoder().decode([Saved].self, from: d), !arr.isEmpty else {
            openWindow()
            return
        }
        for s in arr {
            let w = openWindow(url: s.url.flatMap { URL(string: $0) },
                               norm: CGRect(x: s.x, y: s.y, width: s.w, height: s.h), desktopMode: s.desk)
            w.web.pageZoom = CGFloat(s.zoom)
            w.maximized = s.max
            if s.min { w.isMinimized = true }
        }
        if let last = windows.last(where: { !$0.isMinimized }) { activate(last) }
    }
}

/// Puntatore mostrato negli occhiali.
final class CursorView: UIView {
    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 24, height: 24))
        isUserInteractionEnabled = false
        layer.cornerRadius = 12
        layer.borderWidth = 2.5
        layer.borderColor = Prefs.accent.cgColor
        backgroundColor = Prefs.accent.withAlphaComponent(0.22)
        let dot = UIView(frame: CGRect(x: 9, y: 9, width: 6, height: 6))
        dot.backgroundColor = .white
        dot.layer.cornerRadius = 3
        dot.isUserInteractionEnabled = false
        addSubview(dot)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    func pulse() {
        UIView.animate(withDuration: 0.08, animations: {
            self.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        }, completion: { _ in
            UIView.animate(withDuration: 0.12) { self.transform = .identity }
        })
    }
}

/// Barra in basso: nuova finestra, disposizione, finestre aperte, opzioni, ora.
final class TaskBar: UIView {
    weak var desktop: DesktopViewController?
    var insets: UIEdgeInsets = .zero { didSet { setNeedsLayout() } }

    private let row = UIStackView()
    private let pillScroll = UIScrollView()
    private let pills = UIStackView()
    private let clock = UILabel()
    private let topLine = UIView()
    private var newB: GDButton!, layoutB: GDButton!, optB: GDButton!, glassB: GDButton!, modeB: GDButton!
    private var timer: Timer?

    init() {
        super.init(frame: .zero)
        newB = GDButton("Nuova", "plus") { [weak self] in self?.desktop?.openWindow() }
        layoutB = GDButton(nil, "rectangle.split.2x1") {}
        layoutB.menu = Hub.layoutMenu { [weak self] l in self?.desktop?.arrange(l) }
        layoutB.showsMenuAsPrimaryAction = true
        glassB = GDButton(nil, "circle.lefthalf.filled") { Prefs.glass.toggle() }
        optB = GDButton(nil, "slider.horizontal.3") {}
        optB.menu = Hub.optionsMenu()
        optB.showsMenuAsPrimaryAction = true
        modeB = GDButton("Occhiali", "eyeglasses") { Hub.shared.toggleExtend() }

        pills.axis = .horizontal
        pills.spacing = 6
        pills.alignment = .center
        pillScroll.showsHorizontalScrollIndicator = false
        pillScroll.addSubview(pills)
        pills.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            pills.leadingAnchor.constraint(equalTo: pillScroll.contentLayoutGuide.leadingAnchor),
            pills.trailingAnchor.constraint(equalTo: pillScroll.contentLayoutGuide.trailingAnchor),
            pills.topAnchor.constraint(equalTo: pillScroll.contentLayoutGuide.topAnchor),
            pills.bottomAnchor.constraint(equalTo: pillScroll.contentLayoutGuide.bottomAnchor),
            pills.heightAnchor.constraint(equalTo: pillScroll.frameLayoutGuide.heightAnchor)
        ])
        pillScroll.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pillScroll.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        clock.font = .monospacedDigitSystemFont(ofSize: 17, weight: .medium)
        clock.textColor = .white

        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center
        for v in [newB!, layoutB!, pillScroll, glassB!, optB!, modeB!, clock] as [UIView] {
            row.addArrangedSubview(v)
            if v !== pillScroll {
                v.setContentHuggingPriority(.required, for: .horizontal)
                v.setContentCompressionResistancePriority(.required, for: .horizontal)
            }
        }
        addSubview(row)
        addSubview(topLine)

        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        restyle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    private func tick() {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        clock.text = f.string(from: Date())
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let l = max(10, insets.left), r = max(10, insets.right)
        row.frame = CGRect(x: l, y: 0, width: max(0, bounds.width - l - r), height: 56)
        topLine.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
    }

    func restyle() {
        backgroundColor = Prefs.glass ? .black : UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 0.96)
        topLine.backgroundColor = Prefs.line
        glassB.isOn = Prefs.glass
    }

    func reload() {
        let hub = Hub.shared
        modeB.isHidden = !hub.glassesConnected
        modeB.configuration?.title = hub.onGlasses ? "Specchia" : "Occhiali"
        restyle()
        pills.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let d = desktop else { return }
        let compact = bounds.width < 600
        for w in d.windows {
            let b = GDButton(compact ? nil : w.displayTitle, "globe", size: 14) { [weak d, weak w] in
                guard let d = d, let w = w else { return }
                if d.active === w && !w.isMinimized { d.minimize(w) } else { d.activate(w) }
            }
            b.isOn = (d.active === w && !w.isMinimized)
            b.widthAnchor.constraint(lessThanOrEqualToConstant: 210).isActive = true
            pills.addArrangedSubview(b)
        }
    }
}

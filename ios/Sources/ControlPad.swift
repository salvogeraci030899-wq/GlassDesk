import UIKit

/// Lo schermo dell'iPhone quando il desktop è negli occhiali:
/// comandi rapidi, indirizzo, touchpad e tastiera per scrivere nei siti.
final class ControlPadViewController: UIViewController, UITextFieldDelegate {
    private var desk: DesktopViewController { Hub.shared.desktop }
    private let urlField = UITextField()
    private let textField = UITextField()
    private let pad = TrackpadView()
    private let root = UIStackView()
    private var glassB: GDButton!

    override var prefersStatusBarHidden: Bool { false }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let mirrorB = GDButton("Specchia", "rectangle.on.rectangle") { Hub.shared.toggleExtend() }
        glassB = GDButton(nil, "circle.lefthalf.filled") { Prefs.glass.toggle() }
        let layoutB = GDButton("Disponi", "rectangle.split.2x1") {}
        layoutB.menu = Hub.layoutMenu { [weak self] l in self?.desk.arrange(l) }
        layoutB.showsMenuAsPrimaryAction = true
        let optB = GDButton(nil, "slider.horizontal.3") {}
        optB.menu = Hub.optionsMenu()
        optB.showsMenuAsPrimaryAction = true
        let newB = GDButton("Nuova", "plus") { [weak self] in self?.desk.openWindow() }
        let row1 = hstack([mirrorB, layoutB, newB, glassB!, optB], equal: false)

        let row2 = hstack([
            GDButton(nil, "chevron.backward") { [weak self] in self?.desk.active?.web.goBack() },
            GDButton(nil, "chevron.forward") { [weak self] in self?.desk.active?.web.goForward() },
            GDButton(nil, "arrow.clockwise") { [weak self] in self?.desk.active?.web.reload() },
            GDButton(nil, "textformat.size.smaller") { [weak self] in self?.desk.active?.zoom(by: -0.1) },
            GDButton(nil, "textformat.size.larger") { [weak self] in self?.desk.active?.zoom(by: 0.1) }
        ], equal: true)
        let row3 = hstack([
            GDButton(nil, "rectangle.2.swap") { [weak self] in self?.desk.cycle() },
            GDButton(nil, "desktopcomputer") { [weak self] in self?.desk.active?.toggleDesktopMode() },
            GDButton(nil, "arrow.up.left.and.arrow.down.right") { [weak self] in self?.desk.active?.toggleMax() },
            GDButton(nil, "minus") { [weak self] in
                guard let s = self, let w = s.desk.active else { return }
                s.desk.minimize(w)
            },
            GDButton(nil, "xmark") { [weak self] in
                guard let s = self, let w = s.desk.active else { return }
                s.desk.close(w)
            }
        ], equal: true)

        styleField(urlField, placeholder: "Vai a un sito o cerca")
        urlField.keyboardType = .webSearch
        urlField.returnKeyType = .go

        styleField(textField, placeholder: "Scrivi nel sito (clicca prima il campo)")
        textField.returnKeyType = .send
        let writeB = GDButton("Scrivi", nil) { [weak self] in self?.send(enter: false) }
        let enterB = GDButton(nil, "return") { [weak self] in self?.send(enter: true) }
        let delB = GDButton(nil, "delete.left") { [weak self] in self?.desk.active?.backspace() }
        let textRow = UIStackView(arrangedSubviews: [textField, delB, writeB, enterB])
        textRow.spacing = 6
        textRow.alignment = .fill
        for b in [delB, writeB, enterB] {
            b.setContentHuggingPriority(.required, for: .horizontal)
            b.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        pad.onMove = { [weak self] d in self?.desk.moveCursor(by: d) }
        pad.onClick = { [weak self] in self?.desk.click() }
        pad.onScroll = { [weak self] d in self?.desk.scroll(by: d) }
        pad.onDragBegin = { [weak self] in self?.desk.dragBegan() }
        pad.onDragMove = { [weak self] d in self?.desk.dragMoved(d) }
        pad.onDragEnd = { [weak self] in self?.desk.dragEnded() }

        root.axis = .vertical
        root.spacing = 10
        for v in [row1, row2, row3, urlField, pad, textRow] as [UIView] { root.addArrangedSubview(v) }
        view.addSubview(root)
        root.translatesAutoresizingMaskIntoConstraints = false
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 12),
            root.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -12),
            root.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            root.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
            urlField.heightAnchor.constraint(equalToConstant: 46),
            textField.heightAnchor.constraint(equalToConstant: 46),
            row1.heightAnchor.constraint(equalToConstant: 44),
            row2.heightAnchor.constraint(equalToConstant: 44),
            row3.heightAnchor.constraint(equalToConstant: 44),
            pad.heightAnchor.constraint(greaterThanOrEqualToConstant: 120)
        ])
        pad.setContentHuggingPriority(.defaultLow, for: .vertical)
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: .gdPrefs, object: nil)
        refresh()
    }

    private func hstack(_ views: [UIView], equal: Bool) -> UIStackView {
        let s = UIStackView(arrangedSubviews: views)
        s.axis = .horizontal
        s.spacing = 8
        s.alignment = .fill
        s.distribution = equal ? .fillEqually : .fill
        return s
    }

    private func styleField(_ f: UITextField, placeholder: String) {
        f.delegate = self
        f.font = .systemFont(ofSize: 17)
        f.textColor = .white
        f.tintColor = Prefs.accent
        f.attributedPlaceholder = NSAttributedString(string: placeholder,
            attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.4)])
        f.autocapitalizationType = .none
        f.autocorrectionType = .no
        f.clearButtonMode = .whileEditing
        f.backgroundColor = Prefs.glass2
        f.layer.cornerRadius = 12
        f.layer.borderWidth = 1
        f.layer.borderColor = Prefs.line.cgColor
        f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 10))
        f.leftViewMode = .always
    }

    @objc private func prefsChanged() { refresh() }

    func refresh() {
        glassB?.isOn = Prefs.glass
    }

    private func send(enter: Bool) {
        let t = textField.text ?? ""
        guard let w = desk.active else { return }
        w.typeText(t, enter: enter)
        textField.text = ""
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === urlField {
            let t = urlField.text ?? ""
            if let w = desk.active { w.go(t) } else if let u = BrowserWindow.resolve(t) { desk.openWindow(url: u) }
            urlField.text = ""
            urlField.resignFirstResponder()
        } else {
            send(enter: true)
        }
        return false
    }
}

/// Touchpad: 1 dito muove il puntatore, tocco = clic, 2 dita scorrono,
/// tieni premuto e trascina per spostare o ridimensionare le finestre.
final class TrackpadView: UIView {
    var onMove: ((CGPoint) -> Void)?
    var onClick: (() -> Void)?
    var onScroll: ((CGPoint) -> Void)?
    var onDragBegin: (() -> Void)?
    var onDragMove: ((CGPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    private var last = CGPoint.zero
    private let hint = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Prefs.glassBG
        layer.cornerRadius = 18
        layer.borderWidth = 1
        layer.borderColor = Prefs.accent.withAlphaComponent(0.3).cgColor
        isMultipleTouchEnabled = true

        hint.text = "1 dito: muovi · tocco: clic · 2 dita: scorri\ntieni premuto e trascina: sposta le finestre"
        hint.numberOfLines = 0
        hint.textAlignment = .center
        hint.font = .systemFont(ofSize: 13)
        hint.textColor = UIColor(white: 1, alpha: 0.35)
        addSubview(hint)
        hint.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            hint.centerXAnchor.constraint(equalTo: centerXAnchor),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            hint.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12)
        ])

        let pan1 = UIPanGestureRecognizer(target: self, action: #selector(padMove(_:)))
        pan1.minimumNumberOfTouches = 1
        pan1.maximumNumberOfTouches = 1
        let pan2 = UIPanGestureRecognizer(target: self, action: #selector(padScroll(_:)))
        pan2.minimumNumberOfTouches = 2
        pan2.maximumNumberOfTouches = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(padTap(_:)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(padHold(_:)))
        hold.minimumPressDuration = 0.35
        hold.allowableMovement = 12
        for g in [pan1, pan2, tap, hold] as [UIGestureRecognizer] { addGestureRecognizer(g) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    @objc private func padMove(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        let v = g.velocity(in: self)
        let acc = 1.6 + min(hypot(v.x, v.y) / 550, 2.6)
        onMove?(CGPoint(x: t.x * acc, y: t.y * acc))
    }

    @objc private func padScroll(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        onScroll?(CGPoint(x: t.x * 2.2, y: t.y * 2.2))
    }

    @objc private func padTap(_ g: UITapGestureRecognizer) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onClick?()
    }

    @objc private func padHold(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            last = p
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onDragBegin?()
        case .changed:
            let d = CGPoint(x: (p.x - last.x) * 2, y: (p.y - last.y) * 2)
            last = p
            onDragMove?(d)
        default:
            onDragEnd?()
        }
    }
}

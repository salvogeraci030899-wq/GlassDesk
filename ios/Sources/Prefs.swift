import UIKit

extension Notification.Name {
    static let gdPrefs = Notification.Name("gd.prefs")
}

/// Impostazioni salvate sul telefono.
enum Prefs {
    private static var d: UserDefaults { .standard }

    static let accent = UIColor(red: 0.37, green: 0.906, blue: 1.0, alpha: 1)
    static let glassBG = UIColor(red: 0.043, green: 0.059, blue: 0.09, alpha: 1)
    static let glass2 = UIColor(red: 0.07, green: 0.094, blue: 0.149, alpha: 1)

    /// Modalità trasparente: negli occhiali il nero puro non si vede.
    static var glass: Bool {
        get { d.bool(forKey: "glass") }
        set { d.set(newValue, forKey: "glass"); changed() }
    }
    /// Inverte i colori delle pagine bianche, così diventano nere (trasparenti negli occhiali).
    static var invert: Bool {
        get { d.bool(forKey: "invert") }
        set { d.set(newValue, forKey: "invert"); changed() }
    }
    /// true: desktop negli occhiali e iPhone come touchpad. false: specchio.
    static var extend: Bool {
        get { d.object(forKey: "extend") as? Bool ?? true }
        set { d.set(newValue, forKey: "extend"); changed() }
    }
    static var fade: CGFloat {
        get { CGFloat(d.object(forKey: "fade") as? Double ?? 0.55) }
        set { d.set(Double(newValue), forKey: "fade"); changed() }
    }

    static func changed() {
        NotificationCenter.default.post(name: .gdPrefs, object: nil)
    }

    static var windowBG: UIColor { glass ? .black : glassBG }
    static var chromeBG: UIColor { glass ? .black : glass2 }
    static var line: UIColor { glass ? accent.withAlphaComponent(0.35) : UIColor(white: 1, alpha: 0.12) }
}

/// Pulsante con lo stile di GlassDesk; si aggiorna da solo quando cambia la modalità trasparente.
final class GDButton: UIButton {
    var isOn = false { didSet { setNeedsUpdateConfiguration() } }
    private let fontSize: CGFloat

    init(_ title: String?, _ symbol: String?, size: CGFloat = 15, compact: Bool = false,
         action: @escaping () -> Void) {
        fontSize = size
        super.init(frame: .zero)
        var c = UIButton.Configuration.plain()
        c.title = title
        if let s = symbol {
            c.image = UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .semibold))
        }
        c.imagePadding = 6
        c.titleLineBreakMode = .byTruncatingTail
        c.contentInsets = compact
            ? NSDirectionalEdgeInsets(top: 4, leading: 7, bottom: 4, trailing: 7)
            : NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        let fs = size
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
            var a = a
            a.font = UIFont.systemFont(ofSize: fs, weight: .semibold)
            return a
        }
        configuration = c
        addAction(UIAction { _ in action() }, for: .touchUpInside)
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: .gdPrefs, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    @objc private func prefsChanged() { setNeedsUpdateConfiguration() }

    override func updateConfiguration() {
        guard var c = configuration else { return }
        let on = isOn, glass = Prefs.glass
        let fg: UIColor = on ? (glass ? Prefs.accent : .black) : (isEnabled ? .white : UIColor(white: 1, alpha: 0.3))
        c.baseForegroundColor = fg
        let imgColor: UIColor = on ? fg : (isEnabled ? Prefs.accent : UIColor(white: 1, alpha: 0.3))
        c.imageColorTransformer = UIConfigurationColorTransformer { _ in imgColor }
        var bg = c.background
        if glass {
            bg.backgroundColor = isHighlighted ? Prefs.accent.withAlphaComponent(0.2) : .black
            bg.strokeColor = on ? Prefs.accent : Prefs.line
            bg.strokeWidth = on ? 1.5 : 1
        } else {
            bg.backgroundColor = on ? Prefs.accent : UIColor(white: 1, alpha: isHighlighted ? 0.18 : 0.08)
            bg.strokeWidth = 0
        }
        bg.cornerRadius = 10
        c.background = bg
        configuration = c
    }
}

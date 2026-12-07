import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if connectingSceneSession.role == .windowExternalDisplayNonInteractive {
            let c = UISceneConfiguration(name: "Glasses", sessionRole: connectingSceneSession.role)
            c.delegateClass = GlassesSceneDelegate.self
            return c
        }
        let c = UISceneConfiguration(name: "Phone", sessionRole: connectingSceneSession.role)
        c.delegateClass = PhoneSceneDelegate.self
        return c
    }
}

/// Lo schermo dell'iPhone.
final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.backgroundColor = .black
        w.overrideUserInterfaceStyle = .dark
        window = w
        Hub.shared.phoneWindow = w
        Hub.shared.refresh()
        w.makeKeyAndVisible()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        Hub.shared.desktop.saveNow()
    }
}

/// Gli occhiali (schermo esterno via USB-C). Se non mettiamo una finestra qui, iOS specchia l'iPhone.
final class GlassesSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        Hub.shared.glassesScene = ws
        Hub.shared.refresh()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        Hub.shared.glassesScene = nil
        Hub.shared.refresh()
    }
}

/// Decide dove sta il desktop: sull'iPhone (specchio) o sugli occhiali con l'iPhone come touchpad.
final class Hub {
    static let shared = Hub()

    let desktop = DesktopViewController()
    lazy var pad = ControlPadViewController()
    var phoneWindow: UIWindow?
    var glassesScene: UIWindowScene?
    private var glassesWindow: UIWindow?

    var glassesConnected: Bool { glassesScene != nil }
    var onGlasses: Bool { glassesConnected && Prefs.extend }

    private init() {
        NotificationCenter.default.addObserver(forName: .gdPrefs, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        guard let phone = phoneWindow else { return }
        if onGlasses, let scene = glassesScene {
            if phone.rootViewController !== pad { phone.rootViewController = pad }
            let gw = glassesWindow ?? UIWindow(windowScene: scene)
            gw.backgroundColor = .black
            gw.overrideUserInterfaceStyle = .dark
            if gw.rootViewController !== desktop { gw.rootViewController = desktop }
            gw.isHidden = false
            glassesWindow = gw
            desktop.showsCursor = true
        } else {
            if let gw = glassesWindow {
                gw.rootViewController = nil
                gw.isHidden = true
                glassesWindow = nil
            }
            if phone.rootViewController !== desktop { phone.rootViewController = desktop }
            desktop.showsCursor = false
        }
        desktop.bar.reload()
        if pad.isViewLoaded { pad.refresh() }
    }

    func toggleExtend() { Prefs.extend.toggle() }

    @discardableResult
    func presentOnPhone(_ vc: UIViewController) -> Bool {
        guard var top = phoneWindow?.rootViewController else { return false }
        while let p = top.presentedViewController { top = p }
        top.present(vc, animated: true)
        return true
    }

    static func layoutMenu(_ act: @escaping (Layout) -> Void) -> UIMenu {
        UIMenu(title: "Disponi le finestre", children: [
            UIAction(title: "Affiancate", image: UIImage(systemName: "rectangle.split.3x1")) { _ in act(.columns) },
            UIAction(title: "Griglia", image: UIImage(systemName: "square.grid.2x2")) { _ in act(.grid) },
            UIAction(title: "A cascata", image: UIImage(systemName: "square.stack")) { _ in act(.cascade) },
            UIAction(title: "Ingrandisci quella attiva", image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")) { _ in act(.maximize) }
        ])
    }

    static func optionsMenu() -> UIMenu {
        UIMenu(title: "Opzioni", children: [UIDeferredMenuElement.uncached { done in
            let glass = UIAction(title: "Modalità trasparente", image: UIImage(systemName: "circle.lefthalf.filled"),
                                 state: Prefs.glass ? .on : .off) { _ in Prefs.glass.toggle() }
            let inv = UIAction(title: "Pagine chiare in scuro", image: UIImage(systemName: "moon"),
                               state: Prefs.invert ? .on : .off) { _ in Prefs.invert.toggle() }
            let fades: [UIAction] = [0.3, 0.55, 0.8, 1.0].map { v in
                UIAction(title: v >= 1 ? "Non attenuare" : "Visibili al \(Int(v * 100))%",
                         state: abs(Double(Prefs.fade) - v) < 0.01 ? .on : .off) { _ in Prefs.fade = CGFloat(v) }
            }
            let fm = UIMenu(title: "Finestre non attive", image: UIImage(systemName: "square.on.square"), children: fades)
            done([glass, inv, fm])
        }])
    }
}

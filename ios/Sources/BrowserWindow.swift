import UIKit
import WebKit

/// Una finestra del desktop con dentro un vero browser (stesso motore di Safari):
/// a differenza degli iframe della web app, qui si apre qualsiasi sito.
final class BrowserWindow: UIView, WKNavigationDelegate, WKUIDelegate, UITextFieldDelegate {
    weak var desktop: DesktopViewController?

    /// Posizione e dimensione in frazioni del desktop (0...1), così si adatta a iPhone e occhiali.
    var norm = CGRect(x: 0.1, y: 0.05, width: 0.6, height: 0.85)
    var maximized = false
    var isMinimized = false { didSet { isHidden = isMinimized } }
    var desktopMode = false

    let titleBar = UIView()
    let urlField = UITextField()
    let resizeHandle = ResizeGrip()
    let web: WKWebView
    private let progress = UIView()
    private let stack = UIStackView()
    private var obs: [NSKeyValueObservation] = []
    private var isActive = false
    private var backB: GDButton!, fwdB: GDButton!, reloadB: GDButton!, modeB: GDButton!
    private var minB: GDButton!, maxB: GDButton!, closeB: GDButton!

    static let pool = WKProcessPool()

    static func makeConfig() -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.processPool = pool
        c.websiteDataStore = .default()
        c.allowsInlineMediaPlayback = true
        c.allowsPictureInPictureMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.preferences.isElementFullscreenEnabled = true
        return c
    }

    init(configuration: WKWebViewConfiguration?) {
        web = WKWebView(frame: .zero, configuration: configuration ?? BrowserWindow.makeConfig())
        super.init(frame: .zero)
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        clipsToBounds = true

        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.isInspectable = true
        addSubview(web)

        backB = GDButton(nil, "chevron.backward", size: 14, compact: true) { [weak self] in self?.web.goBack() }
        fwdB = GDButton(nil, "chevron.forward", size: 14, compact: true) { [weak self] in self?.web.goForward() }
        reloadB = GDButton(nil, "arrow.clockwise", size: 14, compact: true) { [weak self] in self?.reloadOrStop() }
        modeB = GDButton(nil, "desktopcomputer", size: 14, compact: true) { [weak self] in self?.toggleDesktopMode() }
        minB = GDButton(nil, "minus", size: 14, compact: true) { [weak self] in
            guard let s = self else { return }
            s.desktop?.minimize(s)
        }
        maxB = GDButton(nil, "arrow.up.left.and.arrow.down.right", size: 14, compact: true) { [weak self] in self?.toggleMax() }
        closeB = GDButton(nil, "xmark", size: 14, compact: true) { [weak self] in
            guard let s = self else { return }
            s.desktop?.close(s)
        }

        urlField.delegate = self
        urlField.font = .systemFont(ofSize: 15)
        urlField.textColor = .white
        urlField.tintColor = Prefs.accent
        urlField.attributedPlaceholder = NSAttributedString(string: "Cerca o scrivi un sito",
            attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.4)])
        urlField.keyboardType = .webSearch
        urlField.returnKeyType = .go
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        urlField.spellCheckingType = .no
        urlField.clearButtonMode = .whileEditing
        urlField.layer.cornerRadius = 8
        urlField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        urlField.leftViewMode = .always
        urlField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        urlField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        stack.axis = .horizontal
        stack.spacing = 4
        stack.alignment = .center
        for v in [backB!, fwdB!, reloadB!] as [UIView] { stack.addArrangedSubview(v) }
        stack.addArrangedSubview(urlField)
        for v in [modeB!, minB!, maxB!, closeB!] as [UIView] { stack.addArrangedSubview(v) }
        for b in [backB!, fwdB!, reloadB!, modeB!, minB!, maxB!, closeB!] {
            b.setContentHuggingPriority(.required, for: .horizontal)
            b.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        titleBar.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: titleBar.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: titleBar.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: titleBar.centerYAnchor),
            urlField.heightAnchor.constraint(equalToConstant: 30)
        ])
        addSubview(titleBar)
        progress.backgroundColor = Prefs.accent
        titleBar.addSubview(progress)
        addSubview(resizeHandle)

        titleBar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panTitle(_:))))
        let dbl = UITapGestureRecognizer(target: self, action: #selector(doubleTapTitle))
        dbl.numberOfTapsRequired = 2
        titleBar.addGestureRecognizer(dbl)
        resizeHandle.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panResize(_:))))

        obs = [
            web.observe(\.title) { [weak self] _, _ in self?.refreshInfo() },
            web.observe(\.url) { [weak self] _, _ in self?.refreshInfo() },
            web.observe(\.canGoBack) { [weak self] _, _ in self?.refreshInfo() },
            web.observe(\.canGoForward) { [weak self] _, _ in self?.refreshInfo() },
            web.observe(\.isLoading) { [weak self] _, _ in self?.refreshInfo() },
            web.observe(\.estimatedProgress) { [weak self] w, _ in self?.setProgress(w.estimatedProgress, loading: w.isLoading) }
        ]
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: .gdPrefs, object: nil)
        applyInvert()
        restyle()
        refreshInfo()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    func teardown() {
        obs.removeAll()
        web.stopLoading()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: aspetto

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds, th: CGFloat = 44
        titleBar.frame = CGRect(x: 0, y: 0, width: b.width, height: th)
        web.frame = CGRect(x: 0, y: th, width: b.width, height: max(0, b.height - th))
        resizeHandle.frame = CGRect(x: b.width - 30, y: b.height - 30, width: 30, height: 30)
        progress.frame.origin.y = th - 2
        progress.frame.size.height = 2
        // finestre strette: tolgo i pulsanti meno usati
        fwdB.isHidden = b.width < 470
        modeB.isHidden = b.width < 420
        minB.isHidden = b.width < 360
        reloadB.isHidden = b.width < 320
        bringSubviewToFront(resizeHandle)
    }

    func layoutIn(_ desk: CGRect) {
        let r = maximized ? CGRect(x: 0, y: 0, width: 1, height: 1) : norm
        let f = CGRect(x: desk.minX + r.minX * desk.width, y: desk.minY + r.minY * desk.height,
                       width: r.width * desk.width, height: r.height * desk.height).insetBy(dx: 3, dy: 3)
        frame = f.integral
    }

    func setActive(_ a: Bool) {
        isActive = a
        restyle()
    }

    func restyle() {
        backgroundColor = Prefs.windowBG
        titleBar.backgroundColor = Prefs.chromeBG
        let glass = Prefs.glass
        layer.borderColor = (isActive ? Prefs.accent.withAlphaComponent(glass ? 0.85 : 0.6) : Prefs.line).cgColor
        layer.borderWidth = isActive ? 1.5 : 1
        alpha = (glass && !isActive) ? Prefs.fade : 1
        urlField.backgroundColor = glass ? .black : UIColor(white: 0, alpha: 0.35)
        urlField.layer.borderWidth = glass ? 1 : 0
        urlField.layer.borderColor = Prefs.line.cgColor
        resizeHandle.color = isActive ? Prefs.accent : UIColor(white: 1, alpha: 0.3)
    }

    @objc private func prefsChanged() {
        restyle()
        applyInvert()
    }

    private var lastInvert: Bool?

    /// Pagine chiare in scuro: inverto i colori della pagina e rimetto a posto foto e video.
    func applyInvert() {
        let on = Prefs.invert
        if lastInvert == on { return }
        lastInvert = on
        let ucc = web.configuration.userContentController
        ucc.removeAllUserScripts()
        if on {
            ucc.addUserScript(WKUserScript(source: BrowserWindow.invertJS(true), injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        web.evaluateJavaScript(BrowserWindow.invertJS(on), completionHandler: nil)
    }

    static func invertJS(_ on: Bool) -> String {
        """
        (function(on){var id='__gd_inv',s=document.getElementById(id);
        if(!on){if(s)s.remove();return}if(s)return;s=document.createElement('style');s.id=id;
        s.textContent='html{filter:invert(1) hue-rotate(180deg)!important;background:#fff!important}img,video,picture,canvas,iframe,embed,object,[style*="background-image"]{filter:invert(1) hue-rotate(180deg)!important}';
        (document.head||document.documentElement).appendChild(s)})(\(on ? "true" : "false"))
        """
    }

    private func setProgress(_ p: Double, loading: Bool) {
        progress.isHidden = !loading
        progress.frame.size.width = titleBar.bounds.width * CGFloat(max(0.05, p))
    }

    var displayTitle: String {
        if let t = web.title, !t.isEmpty { return t }
        if let h = web.url?.host { return h }
        return "Nuova finestra"
    }

    var currentURLString: String? {
        guard let u = web.url, let s = u.scheme?.lowercased(), s == "http" || s == "https" else { return nil }
        return u.absoluteString
    }

    private func refreshInfo() {
        backB.isEnabled = web.canGoBack
        fwdB.isEnabled = web.canGoForward
        reloadB.configuration?.image = UIImage(systemName: web.isLoading ? "xmark" : "arrow.clockwise",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        if !urlField.isEditing {
            var h = web.url?.host ?? ""
            if h.hasPrefix("www.") { h.removeFirst(4) }
            urlField.text = h
        }
        desktop?.bar.reload()
        desktop?.scheduleSave()
    }

    // MARK: navigazione

    func load(_ url: URL) {
        web.load(URLRequest(url: url))
    }

    func go(_ text: String) {
        if let u = BrowserWindow.resolve(text) { load(u) }
    }

    static func resolve(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        let lower = t.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return URL(string: t) }
        if !t.contains(" "), t.contains("."), let u = URL(string: "https://" + t), let h = u.host, h.contains(".") {
            return u
        }
        var c = URLComponents(string: "https://www.google.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: t)]
        return c.url
    }

    func showStart() {
        web.loadHTMLString(BrowserWindow.startHTML, baseURL: nil)
    }

    private func reloadOrStop() {
        if web.isLoading { web.stopLoading() } else if web.url == nil || web.url?.scheme == "about" { showStart() } else { web.reload() }
    }

    func toggleDesktopMode() {
        desktopMode.toggle()
        modeB.configuration?.image = UIImage(systemName: desktopMode ? "iphone" : "desktopcomputer",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        if web.url != nil, currentURLString != nil { web.reload() }
        desktop?.scheduleSave()
    }

    func toggleMax() {
        maximized.toggle()
        guard let d = desktop else { return }
        UIView.animate(withDuration: 0.2) { self.layoutIn(d.desk.bounds) }
        d.scheduleSave()
    }

    func zoom(by step: CGFloat) {
        web.pageZoom = min(3, max(0.5, web.pageZoom + step))
        desktop?.scheduleSave()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        preferences.preferredContentMode = desktopMode ? .desktop : .mobile
        if let u = navigationAction.request.url, let s = u.scheme?.lowercased(),
           !["http", "https", "about", "data", "blob", "file", "javascript"].contains(s) {
            UIApplication.shared.open(u)
            decisionHandler(.cancel, preferences)
            return
        }
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if Prefs.invert { webView.evaluateJavaScript(BrowserWindow.invertJS(true), completionHandler: nil) }
        refreshInfo()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled { return }
        let msg = e.localizedDescription.replacingOccurrences(of: "<", with: "")
        webView.loadHTMLString(BrowserWindow.errorHTML(msg), baseURL: nil)
    }

    // finestre aperte dai siti (link "nuova scheda", login con Google ecc.) diventano nuove finestre
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let d = desktop else { return nil }
        return d.openWindow(configuration: configuration).web
    }

    func webViewDidClose(_ webView: WKWebView) {
        desktop?.close(self)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: webView.url?.host, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        if !Hub.shared.presentOnPhone(a) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: webView.url?.host, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Annulla", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        if !Hub.shared.presentOnPhone(a) { completionHandler(false) }
    }

    // MARK: barra dell'indirizzo

    func textFieldDidBeginEditing(_ textField: UITextField) {
        desktop?.activate(self)
        textField.text = currentURLString ?? ""
        DispatchQueue.main.async { textField.selectAll(nil) }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        refreshInfo()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        go(textField.text ?? "")
        textField.resignFirstResponder()
        return false
    }

    // MARK: spostare e ridimensionare

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        if v != nil, event != nil, desktop?.active !== self {
            DispatchQueue.main.async { [weak self] in
                guard let s = self else { return }
                s.desktop?.activate(s)
            }
        }
        return v
    }

    @objc private func panTitle(_ g: UIPanGestureRecognizer) {
        guard let sv = superview else { return }
        moveBy(g.translation(in: sv))
        g.setTranslation(.zero, in: sv)
        if g.state == .ended || g.state == .cancelled { desktop?.scheduleSave() }
    }

    @objc private func panResize(_ g: UIPanGestureRecognizer) {
        guard let sv = superview else { return }
        resizeBy(g.translation(in: sv))
        g.setTranslation(.zero, in: sv)
        if g.state == .ended || g.state == .cancelled { desktop?.scheduleSave() }
    }

    @objc private func doubleTapTitle() { toggleMax() }

    private func unmaximizeIfNeeded() {
        if maximized {
            maximized = false
            norm = CGRect(x: 0.08, y: 0.04, width: 0.84, height: 0.9)
        }
    }

    func moveBy(_ d: CGPoint) {
        guard let ds = superview?.bounds, ds.width > 0, ds.height > 0 else { return }
        unmaximizeIfNeeded()
        norm.origin.x = min(max(norm.origin.x + d.x / ds.width, -norm.width + 0.12), 0.9)
        norm.origin.y = min(max(norm.origin.y + d.y / ds.height, 0), 0.9)
        layoutIn(ds)
    }

    func resizeBy(_ d: CGPoint) {
        guard let ds = superview?.bounds, ds.width > 0, ds.height > 0 else { return }
        unmaximizeIfNeeded()
        norm.size.width = min(max(norm.width + d.x / ds.width, 0.2), 1 - max(0, norm.minX))
        norm.size.height = min(max(norm.height + d.y / ds.height, 0.22), 1 - norm.minY)
        layoutIn(ds)
    }

    func setNorm(_ r: CGRect) {
        maximized = false
        norm = r
    }

    // MARK: comandi dal touchpad (quando il desktop è negli occhiali)

    private var cssScale: CGFloat { max(0.01, web.scrollView.zoomScale * web.pageZoom) }

    func clickAt(_ p: CGPoint) {
        let x = p.x / cssScale, y = p.y / cssScale
        let js = """
        (function(x,y){var e=document.elementFromPoint(x,y);if(!e)return;
        var o={bubbles:true,cancelable:true,clientX:x,clientY:y,view:window};
        try{e.dispatchEvent(new PointerEvent('pointerdown',o))}catch(_){}
        e.dispatchEvent(new MouseEvent('mousedown',o));
        try{e.dispatchEvent(new PointerEvent('pointerup',o))}catch(_){}
        e.dispatchEvent(new MouseEvent('mouseup',o));
        var f=e.closest('input,textarea,select,[contenteditable],[tabindex]');if(f&&f.focus)f.focus();
        if(typeof e.click==='function')e.click();else e.dispatchEvent(new MouseEvent('click',o));})(\(x),\(y))
        """
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    func scroll(by d: CGPoint, at p: CGPoint) {
        let sv = web.scrollView
        let inset = sv.adjustedContentInset
        let maxY = max(-inset.top, sv.contentSize.height - sv.bounds.height + inset.bottom)
        let maxX = max(-inset.left, sv.contentSize.width - sv.bounds.width + inset.right)
        let old = sv.contentOffset
        var o = old
        o.y = min(max(o.y - d.y, -inset.top), maxY)
        o.x = min(max(o.x - d.x, -inset.left), maxX)
        if o != old {
            sv.setContentOffset(o, animated: false)
            return
        }
        // la pagina non scorre da sé (siti con riquadri interni): scorro il riquadro sotto il cursore
        let x = p.x / cssScale, y = p.y / cssScale, dx = -d.x / cssScale, dy = -d.y / cssScale
        let js = """
        (function(x,y,dx,dy){var e=document.elementFromPoint(x,y);
        while(e&&e!==document.body){var s=getComputedStyle(e);
        if((/(auto|scroll)/.test(s.overflowY)&&e.scrollHeight>e.clientHeight)||(/(auto|scroll)/.test(s.overflowX)&&e.scrollWidth>e.clientWidth)){e.scrollBy(dx,dy);return}
        e=e.parentElement}window.scrollBy(dx,dy)})(\(x),\(y),\(dx),\(dy))
        """
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Scrive nel campo del sito che ha il fuoco (quello cliccato col cursore).
    func typeText(_ text: String, enter: Bool) {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let arr = String(data: data, encoding: .utf8) else { return }
        let js = """
        (function(t,enter){var e=document.activeElement;if(!e||e===document.body)return;
        if(t){if(e.isContentEditable){document.execCommand('insertText',false,t)}
        else if('value' in e){var a=e.selectionStart,b=e.selectionEnd;if(a==null){a=b=e.value.length}
        var nv=e.value.slice(0,a)+t+e.value.slice(b);var d=Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e),'value');
        if(d&&d.set)d.set.call(e,nv);else e.value=nv;try{e.setSelectionRange(a+t.length,a+t.length)}catch(_){}
        e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}))}}
        if(enter){['keydown','keypress','keyup'].forEach(function(k){e.dispatchEvent(new KeyboardEvent(k,{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true,cancelable:true}))});
        if(e.form){if(e.form.requestSubmit)e.form.requestSubmit();else e.form.submit()}}})(\(arr)[0],\(enter ? "true" : "false"))
        """
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    func backspace() {
        let js = """
        (function(){var e=document.activeElement;if(!e)return;
        if(e.isContentEditable){document.execCommand('delete',false);return}
        if('value' in e){var a=e.selectionStart,b=e.selectionEnd;if(a==null){a=b=e.value.length}
        if(a===b&&a>0)a--;var nv=e.value.slice(0,a)+e.value.slice(b);var d=Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e),'value');
        if(d&&d.set)d.set.call(e,nv);else e.value=nv;try{e.setSelectionRange(a,a)}catch(_){}
        e.dispatchEvent(new Event('input',{bubbles:true}))}})()
        """
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: pagine interne

    static let startHTML = """
    <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <style>
    body{margin:0;background:#000;color:#f3f5fa;font:17px -apple-system,system-ui,sans-serif;display:flex;flex-direction:column;align-items:center;padding:7vh 18px 30px}
    h1{font-weight:300;font-size:34px;margin:0 0 18px;letter-spacing:.5px}
    form{width:min(640px,100%)}
    input{width:100%;box-sizing:border-box;font:inherit;font-size:19px;padding:14px 18px;border-radius:14px;border:1px solid #1f4f5c;background:#000;color:#fff;outline:none}
    input:focus{border-color:#5ee7ff}
    .g{display:grid;grid-template-columns:repeat(auto-fill,minmax(120px,1fr));gap:10px;width:min(640px,100%);margin-top:22px}
    a{display:block;padding:14px 16px;border-radius:14px;border:1px solid #173a44;color:#f3f5fa;text-decoration:none}
    a b{display:block;font-size:22px;color:#5ee7ff;margin-bottom:4px}
    p{color:#8b93a7;font-size:14px;max-width:640px;text-align:center;margin-top:26px}
    </style></head><body>
    <h1>GlassDesk</h1>
    <form action="https://www.google.com/search" method="get"><input name="q" placeholder="Cerca su Google" autocomplete="off"></form>
    <div class="g">
    <a href="https://www.google.com"><b>G</b>Google</a>
    <a href="https://www.youtube.com"><b>▶</b>YouTube</a>
    <a href="https://it.wikipedia.org"><b>W</b>Wikipedia</a>
    <a href="https://www.amazon.it"><b>a</b>Amazon</a>
    <a href="https://mail.google.com"><b>@</b>Gmail</a>
    <a href="https://www.instagram.com"><b>◎</b>Instagram</a>
    <a href="https://www.twitch.tv"><b>◆</b>Twitch</a>
    <a href="https://www.raiplay.it"><b>R</b>RaiPlay</a>
    <a href="https://open.spotify.com"><b>♪</b>Spotify</a>
    <a href="https://claude.ai"><b>✳</b>Claude</a>
    </div>
    <p>Scrivi un indirizzo nella barra della finestra. Con l'icona del computer chiedi la versione desktop dei siti.</p>
    </body></html>
    """

    static func errorHTML(_ msg: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>body{margin:0;background:#000;color:#f3f5fa;font:17px -apple-system,system-ui;display:flex;flex-direction:column;align-items:center;justify-content:center;height:100vh;text-align:center;padding:20px;box-sizing:border-box}b{font-size:22px;font-weight:500}p{color:#8b93a7}</style>
        </head><body><b>Pagina non raggiungibile</b><p>\(msg)</p></body></html>
        """
    }
}

/// Angolo in basso a destra per ridimensionare.
final class ResizeGrip: UIView {
    var color: UIColor = .gray { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    override func draw(_ rect: CGRect) {
        let p = UIBezierPath()
        let w = rect.width, h = rect.height
        for i in 0..<3 {
            let o = CGFloat(8 + i * 6)
            p.move(to: CGPoint(x: w - 5, y: h - o))
            p.addLine(to: CGPoint(x: w - o, y: h - 5))
        }
        color.setStroke()
        p.lineWidth = 1.6
        p.lineCapStyle = .round
        p.stroke()
    }
}

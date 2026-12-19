import SwiftUI
import UIKit
import WebKit
import PuzzleBoxCore

/// Hides whatever secret screen is on top before UIKit takes a system snapshot.
@MainActor
final class SecretSurface {
    static let shared = SecretSurface()
    weak var controller: SecretOverlayController?

    func concealImmediately(blankPage: Bool = false) {
        controller?.conceal(blankPage: blankPage)
    }

    func reveal() {
        controller?.reveal()
    }

    func maskForSystemUI() {
        controller?.mask()
    }

    func unmask() {
        controller?.unmask()
    }
}

/// Puts the lock screen and the site in one layer that can be removed in the
/// same turn as Hide or leaving the app. The game stays behind this layer, so
/// the app switcher shows Snake. The layer is hosted in the secure text canvas
/// when iOS provides one, which keeps the site out of screenshots. If that
/// canvas will not grow to the window, the site is hosted normally instead —
/// a squeezed page is worse than a screenshot.
struct SecretOverlay: UIViewControllerRepresentable {
    var visible: Bool
    private let content: AnyView

    /// The hosted view is installed once. Replacing it on every refresh would
    /// wipe what the person is typing and reload the site.
    init<V: View>(visible: Bool, @ViewBuilder content: () -> V) {
        self.visible = visible
        self.content = AnyView(content())
    }

    func makeUIViewController(context: Context) -> SecretOverlayController {
        SecretOverlayController(rootView: content)
    }

    func updateUIViewController(_ controller: SecretOverlayController, context: Context) {
        if visible {
            controller.reveal()
        } else {
            controller.conceal(blankPage: false)
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiViewController: SecretOverlayController,
        context: Context
    ) -> CGSize? {
        let screen = uiViewController.view.window?.windowScene?.screen.bounds.size
            ?? uiViewController.view.bounds.size
        return CGSize(
            width: Self.length(proposal.width, fallback: screen.width),
            height: Self.length(proposal.height, fallback: screen.height)
        )
    }

    /// A text field's one-line intrinsic size must not become the overlay's size.
    private static func length(_ proposed: CGFloat?, fallback: CGFloat) -> CGFloat {
        if let proposed, proposed.isFinite, proposed > 1 { return proposed }
        if fallback > 1 { return fallback }
        return 844
    }
}

final class SecretOverlayController: UIViewController {
    let host: UIHostingController<AnyView>
    private let field = QuietSecureField()
    private var canvas: UIView?
    private var didEmbed = false
    private var shielded = false
    private var masked = false
    private var layoutPasses = 0
    private var layingOut = false
    private(set) var isConcealed = false

    init(rootView: some View) {
        host = UIHostingController(rootView: AnyView(rootView))
        super.init(nibName: nil, bundle: nil)
        host.view.backgroundColor = .systemBackground
        host.view.isOpaque = true
        host.view.alpha = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.isOpaque = true
        soften(view)
        SecretSurface.shared.controller = self
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !layingOut else { return }
        layingOut = true
        defer { layingOut = false }
        embedIfNeeded()
        guard !isConcealed else {
            applyConcealed(includingPresented: false)
            return
        }
        guard !masked else {
            view.alpha = 0
            view.isHidden = true
            host.view.alpha = 0
            return
        }
        guard shielded, let canvas else {
            if didEmbed { revealContent() }
            return
        }
        let decision = CapturePolicy.shieldFit(
            field: ViewSize(width: Double(field.bounds.width), height: Double(field.bounds.height)),
            canvas: ViewSize(width: Double(canvas.bounds.width), height: Double(canvas.bounds.height)),
            window: ViewSize(width: Double(view.bounds.width), height: Double(view.bounds.height)),
            pass: layoutPasses
        )
        switch decision {
        case .show:
            layoutPasses = 0
            revealContent()
        case .stretchCanvas:
            canvas.frame = field.bounds
            let grown = CapturePolicy.shieldFit(
                field: ViewSize(width: Double(field.bounds.width), height: Double(field.bounds.height)),
                canvas: ViewSize(width: Double(canvas.bounds.width), height: Double(canvas.bounds.height)),
                window: ViewSize(width: Double(view.bounds.width), height: Double(view.bounds.height)),
                pass: 0
            )
            if grown == .show {
                layoutPasses = 0
                revealContent()
            } else {
                layoutPasses += 1
            }
        case .wait:
            layoutPasses += 1
        case .hostUnshielded:
            abandonShield()
            revealContent()
        }
    }

    /// Called synchronously from Hide and from leaving the foreground.
    /// Blanking is only for leaving the app or a capture. Hide keeps the page.
    func conceal(blankPage: Bool) {
        let wasConcealed = isConcealed
        masked = false
        let animationsWereEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsWereEnabled) }
        isConcealed = true
        applyConcealed(includingPresented: !wasConcealed)
        if blankPage {
            blankWebContent(in: view)
        } else if !wasConcealed {
            suspendWebContent(in: view)
        }
        guard !wasConcealed || blankPage else { return }
        if let root = view.window?.rootViewController {
            dismissPresentedChain(from: root)
        }
        view.window?.windowScene?.windows.forEach { $0.endEditing(true) }
        view.window?.layoutIfNeeded()
        CATransaction.flush()
    }

    /// Shows the layer again. A page that was blanked loads once more; a kept page does not.
    func reveal() {
        guard isConcealed else { return }
        isConcealed = false
        masked = false
        view.isHidden = false
        view.alpha = 1
        host.view.alpha = 0
        resumeWebContent(in: view)
        if let root = view.window?.rootViewController {
            restorePresentedChain(from: root)
        }
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    /// Hides the layer for a system alert, a permission prompt or the app
    /// switcher without dropping the page or dismissing sheets. Returning to
    /// the active scene brings the same page back.
    func mask() {
        guard !isConcealed, !masked else { return }
        masked = true
        let animationsWereEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsWereEnabled) }
        view.alpha = 0
        view.isHidden = true
        host.view.alpha = 0
        if let root = view.window?.rootViewController {
            hidePresentedChain(from: root)
        }
        view.window?.windowScene?.windows.forEach { $0.endEditing(true) }
        view.window?.layoutIfNeeded()
        CATransaction.flush()
    }

    func unmask() {
        guard masked, !isConcealed else { return }
        masked = false
        view.isHidden = false
        view.alpha = 1
        host.view.alpha = 0
        if let root = view.window?.rootViewController {
            restorePresentedChain(from: root)
        }
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func applyConcealed(includingPresented: Bool) {
        view.alpha = 0
        view.isHidden = true
        host.view.alpha = 0
        if includingPresented, let root = view.window?.rootViewController {
            hidePresentedChain(from: root)
        }
    }

    private func revealContent() {
        guard !isConcealed, !masked else { return }
        host.view.alpha = 1
    }

    private func embedIfNeeded() {
        guard !didEmbed, view.bounds.width > 1, view.bounds.height > 1 else { return }
        installFieldIfNeeded()
        field.layoutIfNeeded()
        if let canvas = secureCanvas(in: field) {
            prepare(canvas)
            pinEdges(of: canvas, to: field)
            pinEdges(of: host.view, to: canvas)
            addChild(host)
            host.didMove(toParent: self)
            self.canvas = canvas
            shielded = true
            didEmbed = true
        } else if view.window != nil {
            field.removeFromSuperview()
            pinEdges(of: host.view, to: view)
            addChild(host)
            host.didMove(toParent: self)
            shielded = false
            didEmbed = true
        }
    }

    private func installFieldIfNeeded() {
        guard field.superview == nil else { return }
        field.isSecureTextEntry = true
        field.isUserInteractionEnabled = true
        field.backgroundColor = .clear
        field.borderStyle = .none
        field.tintColor = .clear
        field.textColor = .clear
        field.isAccessibilityElement = false
        soften(field)
        pinEdges(of: field, to: view)
        field.layoutIfNeeded()
    }

    /// iOS 26's first private subview is a small text fragment. Hosting there
    /// squeezes the page into the corner, so only the full-size canvas is used.
    private func secureCanvas(in root: UIView) -> UIView? {
        var matches: [UIView] = []
        func walk(_ view: UIView) {
            let name = String(describing: type(of: view))
            if name.contains("Canvas") {
                matches.append(view)
            }
            view.subviews.forEach(walk)
        }
        walk(root)
        return matches.first { String(describing: type(of: $0)).contains("TextLayoutCanvasView") }
            ?? matches.first { String(describing: type(of: $0)).contains("TextFieldCanvasView") }
            ?? matches.max { lhs, rhs in
                lhs.bounds.width * lhs.bounds.height < rhs.bounds.width * rhs.bounds.height
            }
    }

    private func prepare(_ canvas: UIView) {
        canvas.subviews.forEach { $0.removeFromSuperview() }
        canvas.isUserInteractionEnabled = true
        canvas.clipsToBounds = false
        canvas.layer.mask = nil
        canvas.layer.masksToBounds = false
        canvas.transform = .identity
        canvas.backgroundColor = .systemBackground
        soften(canvas)
        relaxConstraints(on: canvas)
    }

    /// The secure canvas refused to leave the text-field size. Drop it and
    /// show the page at the full window rather than leave it squeezed.
    private func abandonShield() {
        guard shielded else { return }
        shielded = false
        deactivateEdges(of: host.view)
        host.view.removeFromSuperview()
        field.removeFromSuperview()
        canvas?.removeFromSuperview()
        canvas = nil
        pinEdges(of: host.view, to: view)
    }

    /// Edge constraints may live on the canvas, the field, or a higher ancestor.
    /// Clearing the whole chain stops a re-pin from fighting the old parent.
    private func deactivateEdges(of child: UIView) {
        var view: UIView? = child
        var stale: [NSLayoutConstraint] = []
        while let current = view {
            for constraint in current.constraints {
                let first = constraint.firstItem as? UIView
                let second = constraint.secondItem as? UIView
                guard first === child || second === child else { continue }
                switch constraint.firstAttribute {
                case .top, .bottom, .leading, .trailing, .width, .height:
                    stale.append(constraint)
                default:
                    break
                }
            }
            view = current.superview
        }
        NSLayoutConstraint.deactivate(stale)
    }

    private func pinEdges(of child: UIView, to parent: UIView) {
        deactivateEdges(of: child)
        if child.superview !== parent {
            child.removeFromSuperview()
            parent.addSubview(child)
        }
        child.translatesAutoresizingMaskIntoConstraints = false
        soften(child)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
        ])
    }

    private func relaxConstraints(on view: UIView) {
        let pool = view.constraints + (view.superview?.constraints ?? [])
        for constraint in pool {
            let first = constraint.firstItem as? UIView
            let second = constraint.secondItem as? UIView
            guard first === view || second === view else { continue }
            constraint.priority = UILayoutPriority(249)
        }
    }

    private func soften(_ view: UIView) {
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        view.setContentHuggingPriority(.init(1), for: .vertical)
        view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        view.setContentCompressionResistancePriority(.init(1), for: .vertical)
    }

    private func blankWebContent(in view: UIView) {
        if let webView = view as? WKWebView {
            webView.stopLoading()
            webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
            if let blank = URL(string: "about:blank") {
                webView.load(URLRequest(url: blank))
            }
        }
        view.subviews.forEach { blankWebContent(in: $0) }
    }

    private func suspendWebContent(in view: UIView) {
        if let webView = view as? WKWebView {
            webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        }
        view.subviews.forEach { suspendWebContent(in: $0) }
    }

    private func resumeWebContent(in view: UIView) {
        if let webView = view as? WKWebView {
            webView.setAllMediaPlaybackSuspended(false, completionHandler: nil)
            let address = webView.url?.absoluteString ?? ""
            if address.isEmpty || address == "about:blank" {
                let stored = UserDefaults.standard.string(forKey: TelegramWeb.clientPreferenceKey)
                let client = stored.flatMap(TelegramWebClient.init(rawValue:)) ?? TelegramWeb.defaultClient
                webView.load(URLRequest(url: client.url))
            }
        }
        view.subviews.forEach { resumeWebContent(in: $0) }
    }

    private func hidePresentedChain(from controller: UIViewController) {
        for child in controller.children {
            hidePresentedChain(from: child)
        }
        guard let presented = controller.presentedViewController else { return }
        presented.view.alpha = 0
        presented.view.isHidden = true
        hidePresentedChain(from: presented)
    }

    private func dismissPresentedChain(from controller: UIViewController) {
        for child in controller.children {
            dismissPresentedChain(from: child)
        }
        controller.presentedViewController?.dismiss(animated: false)
    }

    private func restorePresentedChain(from controller: UIViewController) {
        for child in controller.children {
            restorePresentedChain(from: child)
        }
        guard let presented = controller.presentedViewController else { return }
        presented.view.isHidden = false
        presented.view.alpha = 1
        restorePresentedChain(from: presented)
    }
}

private final class QuietSecureField: UITextField {
    override var canBecomeFirstResponder: Bool { false }

    @discardableResult
    override func becomeFirstResponder() -> Bool { false }

    /// The field itself must not take the touch. Its private hit testing also
    /// skips views we add to the secure canvas, which would leave the site dead.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }
        for subview in subviews.reversed() {
            let converted = subview.convert(point, from: self)
            if let hit = subview.hitTest(converted, with: event) {
                return hit
            }
        }
        return nil
    }
}

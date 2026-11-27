import UIKit

/// For recordings of the walkthrough only (`-CCShowTouches YES`): a ring appears where a finger touches the screen,
/// so a viewer can follow each tap. The overlay window takes no touches itself.
@MainActor
enum TouchIndicator {
    private static var window: PassthroughWindow?

    static func install() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = PassthroughWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.backgroundColor = .clear
        w.isUserInteractionEnabled = true
        w.rootViewController = UIViewController()
        w.rootViewController?.view.backgroundColor = .clear
        w.isHidden = false
        window = w
    }
}

final class PassthroughWindow: UIWindow {
    private var lastShown = Date.distantPast
    private var lastPoint = CGPoint(x: -100, y: -100)

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // hitTest runs on every touch-down (sometimes twice); draw once per touch, then let the touch pass through.
        // System menus may hit-test with a point that is not a number: no ring then (a NaN frame would abort the app).
        guard point.x.isFinite, point.y.isFinite else { return nil }
        let now = Date()
        if now.timeIntervalSince(lastShown) > 0.25 || hypot(point.x - lastPoint.x, point.y - lastPoint.y) > 12 {
            lastShown = now
            lastPoint = point
            showRing(at: point)
        }
        return nil
    }

    private func showRing(at p: CGPoint) {
        guard let host = rootViewController?.view else { return }
        let d: CGFloat = 44
        let ring = UIView(frame: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d))
        ring.layer.cornerRadius = d / 2
        ring.layer.borderWidth = 3
        ring.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
        ring.backgroundColor = UIColor.white.withAlphaComponent(0.25)
        ring.isUserInteractionEnabled = false
        host.addSubview(ring)
        UIView.animate(withDuration: 0.6, delay: 0.25, options: [.curveEaseOut]) {
            ring.alpha = 0
            ring.transform = CGAffineTransform(scaleX: 1.4, y: 1.4)
        } completion: { _ in ring.removeFromSuperview() }
    }
}

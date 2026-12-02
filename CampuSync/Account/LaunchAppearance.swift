import SwiftUI

struct LaunchAppearance: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.brandTheme) private var theme
    let onSkip: () -> Void
    let onReveal: () -> Void

    var body: some View {
        Group {
            if reduceMotion || voiceOver {
                Color.clear.onAppear(perform: onSkip)
            } else {
                LaunchArtwork(theme: theme, onFinished: onReveal)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onSkip)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct LaunchArtwork: UIViewRepresentable {
    let theme: BrandTheme
    let onFinished: () -> Void

    func makeUIView(context: Context) -> AnimatedWordmark { AnimatedWordmark() }

    func updateUIView(_ view: AnimatedWordmark, context: Context) {
        view.apply(theme, environment: context.environment)
        view.onFinished = onFinished
    }

    static func dismantleUIView(_ view: AnimatedWordmark, coordinator: ()) {
        view.stop()
    }
}

private final class AnimatedWordmark: UIView, CAAnimationDelegate {
    private let wordmark = UILabel()
    var onFinished: (() -> Void)?
    private let lockup = UIView()
    private let mark = CALayer()
    private let initial = CAShapeLayer()
    private let sync = CAShapeLayer()
    // The junction of the y has enough solid ink for the final full-screen reveal.
    private let focus = CGPoint(x: 137, y: 91)
    private var displayLink: CADisplayLink?
    private var firstActiveFrame = false
    private var startTime: CFTimeInterval?
    private var lastSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(named: "LaunchPaper")
        clipsToBounds = true
        addSubview(lockup)
        lockup.layer.opacity = 0
        lockup.layer.addSublayer(mark)
        let lettering = CampuSyncLettering.fullBounds
        mark.bounds = CGRect(origin: .zero, size: lettering.size)
        mark.anchorPoint = CGPoint(x: (focus.x - lettering.minX) / lettering.width,
                                   y: (focus.y - lettering.minY) / lettering.height)
        let syncPath = CGMutablePath()
        syncPath.addPath(CampuSyncLettering.s)
        syncPath.addPath(CampuSyncLettering.tail)
        var origin = CGAffineTransform(translationX: -lettering.minX, y: -lettering.minY)
        initial.path = CampuSyncLettering.initial.copy(using: &origin)
        sync.path = syncPath.copy(using: &origin)
        for shape in [initial, sync] {
            shape.frame = mark.bounds
            mark.addSublayer(shape)
        }
        wordmark.text = "CampuSync"
        wordmark.textAlignment = .center
        lockup.addSubview(wordmark)
    }

    required init?(coder: NSCoder) { nil }

    func apply(_ theme: BrandTheme, environment: EnvironmentValues) {
        wordmark.textColor = UIColor(theme.ink)
        initial.fillColor = theme.ink.resolve(in: environment).cgColor
        sync.fillColor = theme.accent.resolve(in: environment).cgColor
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { stop(); return }
        guard displayLink == nil, startTime == nil else { return }
        displayLink = CADisplayLink(target: self, selector: #selector(beginWhenVisible))
        displayLink?.add(to: .main, forMode: .common)
    }

    @objc private func beginWhenVisible() {
        guard window?.windowScene?.activationState == .foregroundActive, !bounds.isEmpty else {
            firstActiveFrame = false
            return
        }
        // Let UIKit present an active frame before starting the clock for the readable hold.
        guard firstActiveFrame else { firstActiveFrame = true; return }
        displayLink?.invalidate()
        displayLink = nil
        let start = layer.convertTime(CACurrentMediaTime(), from: nil)
        startTime = start
        animate(startingAt: start)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        lockup.frame = bounds
        let size = min(26, bounds.width * 0.07)
        wordmark.font = BrandTypography.uiFont(size: size)
        wordmark.sizeToFit()
        if let startTime { animate(startingAt: startTime) }
    }

    private func animate(startingAt start: CFTimeInterval) {
        let lettering = CampuSyncLettering.fullBounds
        let width = min(218, min(bounds.width, bounds.height) * 0.55)
        let initialScale = width / lettering.width
        let cover = hypot(bounds.width, bounds.height) / (10 * initialScale)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let markCenter = CGPoint(x: center.x, y: center.y - 25)
        let markOrigin = CGPoint(x: markCenter.x + (focus.x - lettering.midX) * initialScale,
                                 y: markCenter.y + (focus.y - lettering.midY) * initialScale)
        let nameOrigin = CGPoint(x: center.x, y: markCenter.y + lettering.height * initialScale / 2
                                 + 16 + wordmark.bounds.height / 2)
        let zoomStart = start + 1.05
        let zoomDuration = 1.05

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lockup.layer.opacity = 1
        mark.position = markOrigin
        wordmark.center = nameOrigin
        CATransaction.commit()

        animate(lockup.layer, "opacity", from: 0, to: 1, at: start, duration: 0.34)
        animate(mark, "position", from: markOrigin, to: center, at: zoomStart, duration: 0.5)
        let zoom = CAKeyframeAnimation(keyPath: "transform.scale")
        zoom.values = (0...60).map { index in
            let progress = CGFloat(index) / 60
            return initialScale * pow(cover, progress * (0.1 + 0.9 * progress))
        }
        zoom.beginTime = zoomStart
        zoom.duration = zoomDuration
        zoom.fillMode = .both
        zoom.isRemovedOnCompletion = false
        zoom.delegate = self
        mark.add(zoom, forKey: "zoom")

        animate(wordmark.layer, "transform.scale", from: 1, to: 1.4, at: zoomStart, duration: 0.34)
        animate(wordmark.layer, "position.y", from: nameOrigin.y, to: nameOrigin.y + 16, at: zoomStart, duration: 0.34)
        animate(wordmark.layer, "opacity", from: 1, to: 0, at: zoomStart + 0.04, duration: 0.29)
    }

    private func animate(_ layer: CALayer, _ keyPath: String, from: Any, to: Any,
                         at start: CFTimeInterval, duration: CFTimeInterval) {
        let change = CABasicAnimation(keyPath: keyPath)
        change.fromValue = from
        change.toValue = to
        change.beginTime = start
        change.duration = duration
        change.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        change.fillMode = .both
        change.isRemovedOnCompletion = false
        layer.add(change, forKey: keyPath)
    }

    func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        if flag { onFinished?() }
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        onFinished = nil
        mark.removeAllAnimations()
    }
}

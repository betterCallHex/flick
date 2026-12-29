import AppKit

final class WindowFit {
    static let showFallbackSeconds = 0.75

    var onFirstShow: (() -> Void)?
    private weak var window: NSWindow?
    private var displayedVideoSize: CGSize?
    private var isWaitingToShow = false

    init(window: NSWindow) {
        self.window = window
    }

    func showOnceFitted() {
        guard let window else { return }
        isWaitingToShow = true
        window.alphaValue = 0
        window.center()
        window.orderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.showFallbackSeconds) { [weak self] in
            self?.showIfWaiting()
        }
    }

    func render(_ state: PlaybackState) {
        guard let size = state.shape.size, !size.hasSameShape(as: displayedVideoSize) else { return }
        displayedVideoSize = size
        fit(to: size)
    }

    func resize(_ videoSize: CGSize, to size: VideoSize) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
        let frame = NSRect(video: videoSize, at: size, minimum: window.minSize, centeredAt: center, within: screen.visibleFrame)
        window.setFrame(frame, display: true, animate: true)
    }

    func showIfWaiting() {
        guard isWaitingToShow, let window else { return }
        isWaitingToShow = false
        window.alphaValue = 1
        window.makeKeyAndOrderFront(nil)
        onFirstShow?()
    }

    private func fit(to videoSize: CGSize) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        window.contentAspectRatio = videoSize
        guard !window.styleMask.contains(.fullScreen) else { return }
        let visible = screen.visibleFrame
        let center = isWaitingToShow ? CGPoint(x: visible.midX, y: visible.midY) : CGPoint(x: window.frame.midX, y: window.frame.midY)
        let frame = NSRect(fittingVideo: videoSize, centeredAt: center, within: visible)
        window.setFrame(frame, display: true, animate: !isWaitingToShow)
        showIfWaiting()
    }
}

enum VideoSize: Int {
    case half
    case normal
    case double
    case fitScreen

    var scale: Double? {
        switch self {
        case .half: 0.5
        case .normal: 1
        case .double: 2
        case .fitScreen: nil
        }
    }
}

extension NSRect {
    init(fittingVideo videoSize: CGSize, centeredAt center: CGPoint, within visible: NSRect) {
        let screenShare = 0.85
        let minimumWidth = 480.0
        let maximum = CGSize(width: visible.width * screenShare, height: visible.height * screenShare)
        let growTiny = max(1, minimumWidth / videoSize.width)
        let scale = min(growTiny, maximum.width / videoSize.width, maximum.height / videoSize.height)
        self.init(video: videoSize, scaledBy: scale, centeredAt: center, within: visible)
    }

    init(video videoSize: CGSize, at size: VideoSize, minimum: CGSize, centeredAt center: CGPoint, within visible: NSRect) {
        let largest = min(visible.width / videoSize.width, visible.height / videoSize.height)
        let smallest = max(minimum.width / videoSize.width, minimum.height / videoSize.height)
        let scale = min(max(size.scale ?? largest, smallest), largest)
        self.init(video: videoSize, scaledBy: scale, centeredAt: center, within: visible)
    }

    private init(video videoSize: CGSize, scaledBy scale: Double, centeredAt center: CGPoint, within visible: NSRect) {
        let size = CGSize(width: (videoSize.width * scale).rounded(), height: (videoSize.height * scale).rounded())
        let x = (center.x - size.width / 2).clamped(to: visible.minX...max(visible.minX, visible.maxX - size.width))
        let y = (center.y - size.height / 2).clamped(to: visible.minY...max(visible.minY, visible.maxY - size.height))
        self.init(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
    }
}

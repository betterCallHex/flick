import AppKit

struct PixelPreview: Equatable {
    static let coarseColumns = 8
    static let fineColumns = 32

    let image: URL
    let columns: Int
}

extension PixelPreview {
    init?(loading state: PlaybackState, remembered: URL?) {
        guard !state.hasStartedPlaying, state.loadFailure == nil, let url = state.url, !url.isFileURL else { return nil }
        if let thumbnail = state.thumbnail {
            self.init(image: thumbnail, columns: Self.fineColumns)
        } else if let remembered {
            self.init(image: remembered, columns: Self.coarseColumns)
        } else {
            return nil
        }
    }
}

final class PixelPreviewView: NSView {
    static let sharpenSeconds = 0.35
    static let fadeOutSeconds = 0.3

    var onShowPixels: (() -> Void)?
    private(set) var isShowingPixels = false
    private let thumbnails: Thumbnails
    private var preview: PixelPreview?

    init(thumbnails: Thumbnails) {
        self.thumbnails = thumbnails
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resizeAspect
        layer?.magnificationFilter = .nearest
        alphaValue = 0
    }

    required init?(coder: NSCoder) {
        fatalError("PixelPreviewView is created in code only")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ preview: PixelPreview?) {
        guard preview != self.preview else { return }
        self.preview = preview
        guard let preview else { return fadeOut() }
        Task { @MainActor [weak self, thumbnails, bounds] in
            let image = await thumbnails.image(at: preview.image, size: bounds.size)
            guard let blocks = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)?.pixelated(columns: preview.columns) else { return }
            self?.present(blocks, for: preview)
        }
    }

    private func present(_ blocks: CGImage, for preview: PixelPreview) {
        guard preview == self.preview, let layer else { return }
        let sharpen = CATransition()
        sharpen.duration = Self.sharpenSeconds
        layer.add(sharpen, forKey: kCATransition)
        layer.contents = blocks
        alphaValue = 1
        isShowingPixels = true
        onShowPixels?()
    }

    private func fadeOut() {
        isShowingPixels = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeOutSeconds
            animator().alphaValue = 0
        }
    }
}

extension CGImage {
    func pixelated(columns: Int) -> CGImage? {
        let rows = max(1, Int((Double(columns) * Double(height) / Double(width)).rounded()))
        guard let blocks = redrawn(width: columns, height: rows, interpolation: .high) else { return nil }
        return blocks.redrawn(width: width, height: height, interpolation: .none)
    }

    private func redrawn(width: Int, height: Int, interpolation: CGInterpolationQuality) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = interpolation
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

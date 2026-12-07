import AppKit

struct PixelPreview: Equatable {
    enum Stage: Equatable {
        case resolving
        case opening
    }

    let image: URL
    let stage: Stage
}

extension PixelPreview {
    init?(loading state: PlaybackState, remembered: URL?) {
        guard !state.hasStartedPlaying, state.loadFailure == nil, let url = state.url, !url.isFileURL else { return nil }
        if let thumbnail = state.thumbnail {
            self.init(image: thumbnail, stage: .opening)
        } else if let remembered {
            self.init(image: remembered, stage: .resolving)
        } else {
            return nil
        }
    }
}

struct LoadingProgress {
    static let resolvingCap = 0.45
    static let openingCap = 0.85
    private static let finishedWithin = 0.01

    private(set) var fraction = 0.0

    var isComplete: Bool { fraction >= 1 }

    mutating func advance(by seconds: Double, toward stage: PixelPreview.Stage?) {
        let (cap, timeConstant) = Self.pace(toward: stage)
        guard fraction < cap else { return }
        fraction += (cap - fraction) * (1 - exp(-seconds / timeConstant))
        if stage == nil, 1 - fraction < Self.finishedWithin { fraction = 1 }
    }

    private static func pace(toward stage: PixelPreview.Stage?) -> (cap: Double, timeConstant: Double) {
        switch stage {
        case .resolving: (resolvingCap, 2.5)
        case .opening: (openingCap, 1.2)
        case nil: (1, 0.1)
        }
    }
}

struct TileSweep {
    static let rowOverlap = 1.5

    let columns: Int
    let rows: Int
    let levels: Int
    private let ranks: [Int]

    init(columns: Int, rows: Int, levels: Int) {
        self.columns = columns
        self.rows = rows
        self.levels = levels
        let tiles = 0..<(columns * rows)
        let bottomFirst = tiles.sorted { Self.order(of: $0, columns: columns) < Self.order(of: $1, columns: columns) }
        var ranks = Array(repeating: 0, count: tiles.count)
        for (rank, tile) in bottomFirst.enumerated() { ranks[tile] = rank }
        self.ranks = ranks
    }

    func levels(at fraction: Double) -> [Int] {
        let tileCount = ranks.count
        let upgrades = Int((fraction.clamped(to: 0...1) * Double(tileCount * levels)).rounded(.down))
        let fullWaves = upgrades / tileCount
        let aheadInWave = upgrades % tileCount
        return ranks.map { rank in min(levels, fullWaves + (rank < aheadInWave ? 1 : 0)) }
    }

    private static func order(of tile: Int, columns: Int) -> Double {
        Double(tile / columns) + jitter(of: tile) * rowOverlap
    }

    private static func jitter(of tile: Int) -> Double {
        let seed = UInt64(tile) &* 0x9E37_79B9_7F4A_7C15
        let mixed = (seed ^ (seed >> 31)) &* 0xBF58_476D_1CE4_E5B9
        return Double((mixed ^ (mixed >> 27)) % 1000) / 1000
    }
}

final class PixelPreviewView: NSView {
    static let columnSteps = [24, 48, 96]
    static let tileFadeSeconds = 0.3
    static let fadeOutSeconds = 0.3

    var onShowPixels: (() -> Void)?
    private(set) var isShowingPixels = false
    private let thumbnails: Thumbnails
    private let mosaic = CALayer()
    private var preview: PixelPreview?
    private var isFinishing = false
    private var progress = LoadingProgress()
    private var sourceSize = CGSize.zero
    private var tileImages: [[CGImage]] = []
    private var sweep: TileSweep?
    private var tiles: [CALayer] = []
    private var tileLevels: [Int] = []
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    init(thumbnails: Thumbnails) {
        self.thumbnails = thumbnails
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(mosaic)
        alphaValue = 0
    }

    required init?(coder: NSCoder) {
        fatalError("PixelPreviewView is created in code only")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        layoutTiles()
    }

    func show(_ preview: PixelPreview?) {
        guard preview != self.preview else { return }
        let previous = self.preview
        self.preview = preview
        guard let preview else { return finish() }
        if previous == nil { start() }
        guard preview.image != previous?.image else { return }
        load(preview.image)
    }

    func abandon() {
        preview = nil
        stop()
        guard isShowingPixels else { return }
        fadeOut()
    }

    private func start() {
        stop()
        progress = LoadingProgress()
        isFinishing = false
        lastTimestamp = nil
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func finish() {
        guard isShowingPixels else { return stop() }
        isFinishing = true
    }

    private func load(_ image: URL) {
        Task { @MainActor [weak self, thumbnails, bounds] in
            guard let source = await thumbnails.image(at: image, size: bounds.size)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            guard let self, preview?.image == image else { return }
            present(Self.columnSteps.compactMap(source.pixelated(columns:)) + [source])
        }
    }

    private func present(_ steps: [CGImage]) {
        guard let source = steps.last, let columns = Self.columnSteps.first else { return }
        let sweep = TileSweep(columns: columns, rows: source.blockRows(columns: columns), levels: steps.count - 1)
        self.sweep = sweep
        sourceSize = CGSize(width: source.width, height: source.height)
        tileImages = steps.map { $0.tiles(columns: sweep.columns, rows: sweep.rows) }
        rebuildTiles(for: sweep)
        alphaValue = 1
        isShowingPixels = true
        onShowPixels?()
    }

    private func rebuildTiles(for sweep: TileSweep) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tiles.forEach { $0.removeFromSuperlayer() }
        tileLevels = sweep.levels(at: progress.fraction)
        tiles = tileLevels.enumerated().map { tile, level in
            let layer = CALayer()
            layer.edgeAntialiasingMask = []
            layer.contents = tileImages[level][tile]
            mosaic.addSublayer(layer)
            return layer
        }
        CATransaction.commit()
        layoutTiles()
    }

    private func layoutTiles() {
        guard let sweep else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = window?.backingScaleFactor ?? 2
        mosaic.frame = bounds.aspectFit(sourceSize).snapped(to: scale)
        let columnEdges = Double.edges(dividing: mosaic.bounds.width, into: sweep.columns, scale: scale)
        let rowEdges = Double.edges(dividing: mosaic.bounds.height, into: sweep.rows, scale: scale)
        for (tile, layer) in tiles.enumerated() {
            let column = tile % sweep.columns, row = tile / sweep.columns
            let overlap = 1 / scale
            layer.frame = CGRect(
                x: columnEdges[column], y: rowEdges[row],
                width: columnEdges[column + 1] - columnEdges[column] + overlap, height: rowEdges[row + 1] - rowEdges[row] + overlap
            )
        }
        CATransaction.commit()
    }

    @objc private func tick(_ link: CADisplayLink) {
        let elapsed = lastTimestamp.map { link.timestamp - $0 } ?? 0
        lastTimestamp = link.timestamp
        progress.advance(by: elapsed, toward: isFinishing ? nil : preview?.stage)
        sharpenTiles()
        guard isFinishing, progress.isComplete else { return }
        stop()
        fadeOut()
    }

    private func sharpenTiles() {
        guard let sweep else { return }
        let levels = sweep.levels(at: progress.fraction)
        CATransaction.begin()
        CATransaction.setAnimationDuration(Self.tileFadeSeconds)
        for (tile, level) in levels.enumerated() where level != tileLevels[tile] {
            tiles[tile].contents = tileImages[level][tile]
        }
        CATransaction.commit()
        tileLevels = levels
    }

    private func stop() {
        displayLink?.invalidate()
        displayLink = nil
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
        guard let blocks = redrawn(width: columns, height: blockRows(columns: columns), interpolation: .high) else { return nil }
        return blocks.redrawn(width: width, height: height, interpolation: .none)
    }

    func tiles(columns: Int, rows: Int) -> [CGImage] {
        let columnEdges = Double.edges(dividing: Double(width), into: columns, scale: 1)
        let rowEdges = Double.edges(dividing: Double(height), into: rows, scale: 1)
        return (0..<(columns * rows)).map { tile in
            let column = tile % columns, row = tile / columns
            let crop = CGRect(
                x: columnEdges[column], y: Double(height) - rowEdges[row + 1],
                width: columnEdges[column + 1] - columnEdges[column], height: rowEdges[row + 1] - rowEdges[row]
            )
            return cropping(to: crop) ?? self
        }
    }

    func blockRows(columns: Int) -> Int {
        max(1, Int((Double(columns) * Double(height) / Double(width)).rounded()))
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

extension Double {
    static func edges(dividing length: Double, into parts: Int, scale: Double) -> [Double] {
        (0...parts).map { part in (length * Double(part) / Double(parts) * scale).rounded() / scale }
    }
}

extension CGRect {
    func aspectFit(_ content: CGSize) -> CGRect {
        guard content.width > 0, content.height > 0 else { return self }
        let scale = min(width / content.width, height / content.height)
        let fitted = CGSize(width: content.width * scale, height: content.height * scale)
        return CGRect(x: midX - fitted.width / 2, y: midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }

    func snapped(to scale: Double) -> CGRect {
        let minX = (minX * scale).rounded() / scale, minY = (minY * scale).rounded() / scale
        let maxX = (maxX * scale).rounded() / scale, maxY = (maxY * scale).rounded() / scale
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

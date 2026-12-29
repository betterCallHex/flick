import AppKit
import QuickLookThumbnailing

final class LibraryView: NSView, NSCollectionViewDataSource {
    static let itemSize = NSSize(width: 208, height: 172)
    static let headerHeight: CGFloat = 92

    var onPlay: (([URL]) -> Void)?
    var onAddFiles: (() -> Void)?
    var onAddLink: (() -> Void)?
    private let library: Library
    private let thumbnails: Thumbnails
    private var shownItems: [LibraryItem] = []
    private let grid = LibraryGrid()
    private let scrollView = NSScrollView()
    private let header = NSStackView()
    private let emptyState = EmptyStateView()

    init(library: Library, thumbnails: Thumbnails) {
        self.library = library
        self.thumbnails = thumbnails
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.07, alpha: 1).cgColor
        buildHeader()
        buildGrid()
        layoutSubviews()
        emptyState.onOpen = { NSApp.sendAction(#selector(AppDelegate.openDocument(_:)), to: nil, from: nil) }
        library.onChange = { [weak self] in self?.reload() }
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("LibraryView is created in code only")
    }

    var isEmpty: Bool { shownItems.isEmpty }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {}

    override func scrollWheel(with event: NSEvent) {}

    override func magnify(with event: NSEvent) {}

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        shownItems.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let cell = collectionView.makeItem(withIdentifier: LibraryCell.identifier, for: indexPath)
        guard let cell = cell as? LibraryCell else { return cell }
        let item = shownItems[indexPath.item]
        cell.show(item, menu: { [weak self] in self?.menu(for: item) })
        cell.onPlay = { [weak self] in self?.onPlay?([item.url]) }
        Task { @MainActor [thumbnails] in
            let image = await thumbnails.image(for: item, size: Self.itemSize)
            cell.showThumbnail(image, for: item.url)
        }
        return cell
    }

    func takeFocus() {
        guard !isHidden else { return }
        window?.makeFirstResponder(isEmpty ? superview : grid)
    }

    private func menu(for item: LibraryItem) -> NSMenu {
        let selected = urls(at: grid.selectionIndexPaths)
        let urls = selected.contains(item.url) ? selected : [item.url]
        let files = urls.filter(\.isFileURL)
        let links = urls.filter { !$0.isFileURL }
        let menu = NSMenu()
        menu.addItem(menuItem(urls.count == 1 ? "Play" : "Play \(urls.count) Items", #selector(playClicked(_:)), for: urls))
        if !files.isEmpty {
            menu.addItem(menuItem("Show in Finder", #selector(showClickedInFinder(_:)), for: files))
        }
        if !links.isEmpty {
            menu.addItem(menuItem(links.count == 1 ? "Copy Link" : "Copy \(links.count) Links", #selector(copyClicked(_:)), for: links))
        }
        menu.addItem(.separator())
        let removeTitle = urls.count == 1 ? "Remove from Library" : "Remove \(urls.count) Items from Library"
        menu.addItem(menuItem(removeTitle, #selector(removeClicked(_:)), for: urls))
        return menu
    }

    private func urls(at indexPaths: Set<IndexPath>) -> [URL] {
        indexPaths.map(\.item).sorted().filter(shownItems.indices.contains).map { shownItems[$0].url }
    }

    private func buildHeader() {
        let title = NSTextField(labelWithString: "Library")
        title.font = .systemFont(ofSize: 22, weight: .bold)
        title.textColor = .white
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let addLink = headerButton("Add Link…", symbol: "link", action: #selector(addLinkPressed))
        let addFiles = headerButton("Add Files…", symbol: "plus", action: #selector(addFilesPressed))
        let fromPhone = headerButton("From Phone…", symbol: "iphone", action: #selector(AppDelegate.playFromPhone(_:)))
        fromPhone.target = nil
        header.orientation = .horizontal
        header.spacing = 8
        header.setViews([title, spacer, fromPhone, addLink, addFiles], in: .leading)
        header.setClippingResistancePriority(.defaultLow, for: .horizontal)
        header.setVisibilityPriority(.detachOnlyIfNecessary, for: addLink)
        header.setVisibilityPriority(.detachOnlyIfNecessary - 1, for: fromPhone)
    }

    private func headerButton(_ title: String, symbol: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.bezelStyle = .push
        return button
    }

    private func buildGrid() {
        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = Self.itemSize
        layout.minimumInteritemSpacing = 16
        layout.minimumLineSpacing = 20
        layout.sectionInset = NSEdgeInsets(top: 4, left: 24, bottom: 24, right: 24)
        grid.collectionViewLayout = layout
        grid.backgroundColors = [.clear]
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.dataSource = self
        grid.register(LibraryCell.self, forItemWithIdentifier: LibraryCell.identifier)
        grid.onPlay = { [weak self] indexPaths in self.map { $0.onPlay?($0.urls(at: indexPaths)) } }
        grid.onRemove = { [weak self] indexPaths in self.map { $0.remove($0.urls(at: indexPaths)) } }
        grid.onCopy = { [weak self] indexPaths in self.map { $0.copy($0.urls(at: indexPaths)) } }
        scrollView.documentView = grid
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
    }

    private func layoutSubviews() {
        for view in [header, scrollView, emptyState] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 40),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: Self.headerHeight),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            emptyState.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private func reload() {
        let selected = Set(urls(at: grid.selectionIndexPaths))
        shownItems = library.items
        header.isHidden = isEmpty
        scrollView.isHidden = isEmpty
        emptyState.isHidden = !isEmpty
        grid.reloadData()
        let stillSelected = shownItems.indices.filter { selected.contains(shownItems[$0].url) }
        grid.selectionIndexPaths = Set(stillSelected.map { IndexPath(item: $0, section: 0) })
        takeFocus()
    }

    @objc private func addLinkPressed() {
        onAddLink?()
    }

    @objc private func addFilesPressed() {
        onAddFiles?()
    }

    private func menuItem(_ title: String, _ action: Selector, for urls: [URL]) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        menuItem.representedObject = urls
        return menuItem
    }

    @objc private func playClicked(_ sender: NSMenuItem) {
        guard let urls = sender.representedObject as? [URL] else { return }
        onPlay?(urls)
    }

    @objc private func showClickedInFinder(_ sender: NSMenuItem) {
        guard let urls = sender.representedObject as? [URL] else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc private func copyClicked(_ sender: NSMenuItem) {
        guard let urls = sender.representedObject as? [URL] else { return }
        copy(urls)
    }

    @objc private func removeClicked(_ sender: NSMenuItem) {
        guard let urls = sender.representedObject as? [URL] else { return }
        remove(urls)
    }

    private func copy(_ urls: [URL]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls as [NSURL])
    }

    private func remove(_ urls: [URL]) {
        let removed = library.remove(urls)
        undoManager?.registerUndo(withTarget: self) { $0.restore(removed) }
        undoManager?.setActionName("Remove from Library")
    }

    private func restore(_ items: [LibraryItem]) {
        library.restore(items)
        undoManager?.registerUndo(withTarget: self) { $0.remove(items.map(\.url)) }
        undoManager?.setActionName("Remove from Library")
    }
}

final class LibraryCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("LibraryCell")
    static let thumbnailHeight: CGFloat = 117

    var onPlay: (() -> Void)?
    private let tile = TileView()
    private let thumbnail = ThumbnailView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let sourceLabel = NSTextField(labelWithString: "")
    private var shownURL: URL?

    override func loadView() {
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        titleLabel.textColor = NSColor.white.withAlphaComponent(0.92)
        titleLabel.maximumNumberOfLines = 2
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.cell?.wraps = true
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.preferredMaxLayoutWidth = LibraryView.itemSize.width - 4
        sourceLabel.font = .systemFont(ofSize: 11)
        sourceLabel.textColor = NSColor.white.withAlphaComponent(0.5)
        sourceLabel.lineBreakMode = .byTruncatingTail
        tile.onPress = { [weak self] in self?.onPlay?() }
        let container = tile
        for subview in [thumbnail, titleLabel, sourceLabel] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(subview)
        }
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            thumbnail.topAnchor.constraint(equalTo: container.topAnchor),
            thumbnail.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            thumbnail.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            thumbnail.heightAnchor.constraint(equalToConstant: Self.thumbnailHeight),
            titleLabel.topAnchor.constraint(equalTo: thumbnail.bottomAnchor, constant: 7),
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -2),
            sourceLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            sourceLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            sourceLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
        ])
        view = container
    }

    override var isSelected: Bool {
        didSet { showSelection() }
    }

    override var highlightState: NSCollectionViewItem.HighlightState {
        didSet { showSelection() }
    }

    private func showSelection() {
        thumbnail.isRinged = highlightState == .forSelection || (isSelected && highlightState != .forDeselection)
        tile.setAccessibilitySelected(isSelected)
    }

    func show(_ item: LibraryItem, menu: @escaping () -> NSMenu?) {
        shownURL = item.url
        tile.makeMenu = menu
        tile.setAccessibilityLabel(item.displayTitle)
        titleLabel.stringValue = item.displayTitle
        titleLabel.toolTip = item.displayTitle
        sourceLabel.stringValue = [item.source, item.duration > 0 ? item.duration.clockText : nil]
            .compactMap { $0 }
            .joined(separator: "  ·  ")
        thumbnail.progress = item.progress
        thumbnail.image = nil
        thumbnail.placeholderSymbol = item.url.isFileURL ? "film" : "play.rectangle"
    }

    func showThumbnail(_ image: NSImage?, for url: URL) {
        guard url == shownURL else { return }
        thumbnail.image = image
    }
}

final class TileView: NSView {
    var onPress: (() -> Void)?
    var makeMenu: (() -> NSMenu?)?

    override var menu: NSMenu? {
        get { makeMenu?() }
        set { makeMenu = { newValue } }
    }

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }

    override func accessibilityPerformPress() -> Bool {
        guard let onPress else { return false }
        onPress()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let menu else { return false }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height), in: self)
        return true
    }
}

final class ThumbnailView: NSView {
    private let imageLayer = CALayer()
    private let placeholder = NSImageView()
    private let track = CALayer()
    private let fill = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        imageLayer.contentsGravity = .resizeAspectFill
        track.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        fill.backgroundColor = NSColor.white.cgColor
        layer?.addSublayer(imageLayer)
        layer?.addSublayer(track)
        layer?.addSublayer(fill)
        placeholder.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 28, weight: .light)
        placeholder.contentTintColor = NSColor.white.withAlphaComponent(0.3)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.centerXAnchor.constraint(equalTo: centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("ThumbnailView is created in code only")
    }

    var image: NSImage? {
        didSet {
            imageLayer.contents = image
            placeholder.isHidden = image != nil
        }
    }

    var isRinged = false {
        didSet {
            layer?.borderColor = NSColor.controlAccentColor.cgColor
            layer?.borderWidth = isRinged ? 3 : 0
        }
    }

    var placeholderSymbol = "play.rectangle" {
        didSet { placeholder.image = NSImage(systemSymbolName: placeholderSymbol, accessibilityDescription: nil) }
    }

    var progress = 0.0 {
        didSet { needsLayout = true }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        let barHeight: CGFloat = 4
        track.frame = NSRect(x: 0, y: 0, width: bounds.width, height: barHeight)
        fill.frame = NSRect(x: 0, y: 0, width: bounds.width * progress, height: barHeight)
        track.isHidden = progress <= 0
        fill.isHidden = progress <= 0
        CATransaction.commit()
    }
}

@MainActor
final class Thumbnails {
    private let cache = NSCache<NSURL, NSImage>()
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(
            memoryCapacity: 8 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024,
            directory: URL.cachesDirectory.appending(components: "Flick", "thumbnails")
        )
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: configuration)
    }()

    func image(for item: LibraryItem, size: NSSize) async -> NSImage? {
        guard let source = item.url.isFileURL ? item.url : item.thumbnail else { return nil }
        return await image(at: source, size: size)
    }

    func image(at source: URL, size: NSSize) async -> NSImage? {
        if let cached = cache.object(forKey: source as NSURL) { return cached }
        let image = source.isFileURL ? await frame(of: source, size: size) : await download(source)
        if let image { cache.setObject(image, forKey: source as NSURL) }
        return image
    }

    private func frame(of file: URL, size: NSSize) async -> NSImage? {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: file, size: size, scale: scale, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }

    private func download(_ url: URL) async -> NSImage? {
        guard let (data, _) = try? await session.data(from: url) else { return nil }
        return NSImage(data: data)
    }
}

final class EmptyStateView: NSStackView {
    var onOpen: (() -> Void)?

    init() {
        super.init(frame: .zero)
        let icon = NSImageView(image: NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 44, weight: .light)
        icon.contentTintColor = NSColor.white.withAlphaComponent(0.35)
        let title = NSTextField(labelWithString: "Drop a video or link here")
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        title.textColor = NSColor.white.withAlphaComponent(0.9)
        let hint = NSTextField(labelWithString: "⌘O to choose a file  ·  ⌘V to paste a YouTube, Loom or other link")
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = NSColor.white.withAlphaComponent(0.5)
        let openButton = NSButton(title: "Open…", target: self, action: #selector(openPressed))
        openButton.bezelStyle = .push
        let fromPhoneButton = NSButton(title: "From Phone…", target: nil, action: #selector(AppDelegate.playFromPhone(_:)))
        fromPhoneButton.bezelStyle = .push
        let buttons = NSStackView(views: [openButton, fromPhoneButton])
        buttons.spacing = 8
        orientation = .vertical
        spacing = 8
        setViews([icon, title, hint, buttons], in: .center)
        setCustomSpacing(14, after: icon)
        setCustomSpacing(16, after: hint)
    }

    required init?(coder: NSCoder) {
        fatalError("EmptyStateView is created in code only")
    }

    @objc private func openPressed() {
        onOpen?()
    }
}

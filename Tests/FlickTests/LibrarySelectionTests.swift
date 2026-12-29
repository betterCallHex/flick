import AppKit
import Testing
@testable import Flick

@MainActor
@Suite(.serialized)
struct LibrarySelectionTests {
    @Test func selectAllSelectsEveryItemWithoutPlayingIt() throws {
        let window = try LibraryWindow(itemCount: 3)

        #expect(window.sendAction(#selector(NSResponder.selectAll(_:))))

        #expect(window.grid.selectionIndexPaths.count == 3)
        #expect(window.played.isEmpty)
    }

    @Test func theEditMenuOffersSelectAllInTheLibrary() throws {
        let window = try LibraryWindow(itemCount: 1)
        let edit = try #require(MainMenu.make { nil }.items.compactMap(\.submenu).first { $0.title == "Edit" })
        let selectAll = try #require(edit.items.first { $0.title == "Select All" })

        #expect(selectAll.keyEquivalent == "a" && selectAll.keyEquivalentModifierMask == .command)
        #expect(window.grid.responds(to: selectAll.action))
        #expect((window.grid as? NSUserInterfaceValidations)?.validateUserInterfaceItem(selectAll) ?? true)
    }

    @Test func selectedItemsLookSelected() throws {
        let window = try LibraryWindow(itemCount: 3)
        let plain = try OffscreenRender.png(of: window.host, size: window.host.frame.size)
        window.select(0, 1)

        let selected = try OffscreenRender.png(of: window.host, size: window.host.frame.size)

        #expect(selected != plain)
        if let directory = ProcessInfo.processInfo.environment["FLICK_SNAPSHOT_DIR"] {
            try selected.write(to: URL(fileURLWithPath: directory).appending(path: "library-selected.png"))
        }
    }

    @Test func doubleClickingAnItemPlaysIt() throws {
        let window = try LibraryWindow(itemCount: 3)

        window.doubleClick(item: 1)

        #expect(window.played == [[window.library.items[1].url]])
    }

    @Test func returnPlaysTheSelectionInLibraryOrder() throws {
        let window = try LibraryWindow(itemCount: 3)
        window.select(2, 0)

        window.press(.return)

        #expect(window.played == [[window.library.items[0].url, window.library.items[2].url]])
    }

    @Test func deleteRemovesTheSelectionAndUndoBringsItBack() throws {
        let window = try LibraryWindow(itemCount: 3)
        let before = window.library.items
        window.select(0, 1)

        window.press(.delete)
        #expect(window.library.items == [before[2]])

        window.window.undoManager?.undo()
        #expect(window.library.items == before)

        window.window.undoManager?.redo()
        #expect(window.library.items == [before[2]])
    }

    @Test func deletingEverythingLeavesTheLibraryUsable() throws {
        let window = try LibraryWindow(itemCount: 2)
        #expect(window.sendAction(#selector(NSResponder.selectAll(_:))))

        window.press(.delete)
        #expect(window.view.isEmpty)

        window.window.undoManager?.undo()
        #expect(window.sendAction(#selector(NSResponder.selectAll(_:))))
        #expect(window.grid.selectionIndexPaths.count == 2)
    }

    @Test func escapeClearsTheSelectionBeforeItLeavesTheLibrary() throws {
        let window = try LibraryWindow(itemCount: 2)
        window.select(0)

        window.press(.escape)
        #expect(window.grid.selectionIndexPaths.isEmpty)
        #expect(window.host.escapeCount == 0)

        window.press(.escape)
        #expect(window.host.escapeCount == 1)
    }

    @Test func theSelectionFollowsItsItemsWhenTheLibraryChanges() throws {
        let window = try LibraryWindow(itemCount: 2)
        let selected = window.library.items[0].url
        window.select(0)

        window.clock.advance()
        window.library.save(URL(string: "https://www.loom.com/share/new")!)

        #expect(window.grid.selectionIndexPaths == [IndexPath(item: 1, section: 0)])
        #expect(window.library.items[1].url == selected)
    }

    @Test func theTileMenuActsOnTheWholeSelection() throws {
        let window = try LibraryWindow(itemCount: 3)
        window.select(0, 1)

        let menu = try #require(window.grid.item(at: 0)?.view.menu)
        #expect(menu.items.map(\.title) == ["Play 2 Items", "Copy 2 Links", "", "Remove 2 Items from Library"])

        menu.performActionForItem(at: 3)
        #expect(window.library.items.count == 1)
    }

    @Test func theMenuOfAnUnselectedTileActsOnThatTileOnly() throws {
        let window = try LibraryWindow(itemCount: 3)
        window.select(0, 1)

        let menu = try #require(window.grid.item(at: 2)?.view.menu)

        #expect(menu.items.map(\.title) == ["Play", "Copy Link", "", "Remove from Library"])
    }
}

@MainActor
final class LibraryWindow {
    enum Key: UInt16 {
        case `return` = 36
        case delete = 51
        case escape = 53
    }

    let clock = TestClock()
    let library: Library
    let view: LibraryView
    let host = EscapeCounter(frame: NSRect(x: 0, y: 0, width: 960, height: 620))
    let window: NSWindow
    let grid: NSCollectionView
    private(set) var played: [[URL]] = []

    init(itemCount: Int) throws {
        library = try Library(file: temporaryDirectory().appending(path: "library.json"), now: clock.now)
        for number in 1...itemCount {
            library.save(URL(string: "https://www.loom.com/share/\(number)")!)
            clock.advance()
        }
        view = LibraryView(library: library, thumbnails: Thumbnails())
        window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        view.frame = host.bounds
        host.addSubview(view)
        grid = try #require(Self.grid(in: view))
        view.onPlay = { [weak self] in self?.played.append($0) }
        view.takeFocus()
        host.layoutSubtreeIfNeeded()
        grid.layoutSubtreeIfNeeded()
    }

    func sendAction(_ action: Selector) -> Bool {
        window.firstResponder?.tryToPerform(action, with: nil) ?? false
    }

    func select(_ items: Int...) {
        grid.selectionIndexPaths = Set(items.map { IndexPath(item: $0, section: 0) })
    }

    func doubleClick(item: Int) {
        let tile = grid.item(at: item)!.view
        let point = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
        tile.mouseDown(with: mouseEvent(.leftMouseDown, at: point))
        tile.mouseUp(with: mouseEvent(.leftMouseUp, at: point))
    }

    func press(_ key: Key) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: key.rawValue
        )!
        window.firstResponder?.keyDown(with: event)
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1
        )!
    }

    private static func grid(in view: NSView) -> NSCollectionView? {
        if let grid = view as? NSCollectionView { return grid }
        return view.subviews.lazy.compactMap(grid(in:)).first
    }
}

final class EscapeCounter: NSView {
    private(set) var escapeCount = 0

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        escapeCount += 1
    }
}

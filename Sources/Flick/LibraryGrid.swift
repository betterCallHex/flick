import AppKit

final class LibraryGrid: NSCollectionView {
    var onPlay: ((Set<IndexPath>) -> Void)?
    var onRemove: ((Set<IndexPath>) -> Void)?
    var onCopy: ((Set<IndexPath>) -> Void)?
    private var pressedItem: IndexPath?

    override func mouseDown(with event: NSEvent) {
        let changesSelection = !event.modifierFlags.isDisjoint(with: [.command, .shift])
        guard !changesSelection, let item = item(under: event) else { return super.mouseDown(with: event) }
        window?.makeFirstResponder(self)
        pressedItem = item
    }

    override func mouseUp(with event: NSEvent) {
        guard let pressedItem else { return super.mouseUp(with: event) }
        self.pressedItem = nil
        guard item(under: event) == pressedItem else { return }
        onPlay?([pressedItem])
    }

    override func keyDown(with event: NSEvent) {
        guard let key = Key(rawValue: event.keyCode) else { return super.keyDown(with: event) }
        guard !selectionIndexPaths.isEmpty else {
            nextResponder?.keyDown(with: event)
            return
        }
        switch key {
        case .return, .enter: onPlay?(selectionIndexPaths)
        case .delete, .forwardDelete: onRemove?(selectionIndexPaths)
        case .escape: deselectAll(nil)
        }
    }

    @objc func copy(_ sender: Any?) {
        guard !selectionIndexPaths.isEmpty else { return }
        onCopy?(selectionIndexPaths)
    }

    private func item(under event: NSEvent) -> IndexPath? {
        indexPathForItem(at: convert(event.locationInWindow, from: nil))
    }

    private enum Key: UInt16 {
        case `return` = 36
        case enter = 76
        case delete = 51
        case forwardDelete = 117
        case escape = 53
    }
}

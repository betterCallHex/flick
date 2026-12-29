import AppKit

final class LibraryGrid: NSCollectionView {
    var onPlay: ((Set<IndexPath>) -> Void)?
    var onRemove: ((Set<IndexPath>) -> Void)?
    var onCopy: ((Set<IndexPath>) -> Void)?

    override func mouseDown(with event: NSEvent) {
        let changesSelection = !event.modifierFlags.isDisjoint(with: [.command, .shift])
        guard event.clickCount == 2, !changesSelection, let item = item(under: event) else { return super.mouseDown(with: event) }
        onPlay?([item])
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

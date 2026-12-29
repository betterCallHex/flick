import AppKit

enum MainMenu {
    static let recentItemCount = 10

    static func make(controller: @escaping () -> PlayerWindowController?) -> NSMenu {
        let menu = NSMenu()
        let submenus = [
            appMenu(), fileMenu(controller), editMenu(), playbackMenu(controller), audioMenu(controller),
            videoMenu(), subtitlesMenu(controller), windowMenu(),
        ]
        for submenu in submenus {
            let holder = NSMenuItem()
            holder.submenu = submenu
            menu.addItem(holder)
        }
        return menu
    }

    private static func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Flick")
        menu.addItem(item("About Flick", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        menu.addItem(item("Check for Updates…", #selector(AppDelegate.checkForUpdates(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Hide Flick", #selector(NSApplication.hide(_:)), "h", [.command]))
        menu.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Quit Flick", #selector(NSApplication.terminate(_:)), "q", [.command]))
        return menu
    }

    private static func fileMenu(_ controller: @escaping () -> PlayerWindowController?) -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(item("Open…", #selector(AppDelegate.openDocument(_:)), "o", [.command]))
        menu.addItem(item("Open URL…", #selector(AppDelegate.openLocation(_:)), "o", [.command, .shift]))
        menu.addItem(LiveMenu.item("Open Recent") {
            let played = controller()?.library.items.filter { $0.lastPlayedAt != nil } ?? []
            return played.prefix(recentItemCount).map(recentItem)
        })
        menu.addItem(item("Play from Phone…", #selector(AppDelegate.playFromPhone(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Show Library", #selector(PlayerWindowController.toggleLibrary(_:)), "l", [.command]))
        menu.addItem(item("Add Files to Library…", #selector(PlayerWindowController.addFilesToLibrary(_:))))
        menu.addItem(item("Add Link to Library…", #selector(PlayerWindowController.addLinkToLibrary(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w", [.command]))
        return menu
    }

    private static func recentItem(_ recent: LibraryItem) -> NSMenuItem {
        let menuItem = item(recent.displayTitle, #selector(PlayerWindowController.playRecent(_:)))
        menuItem.representedObject = recent.url
        return menuItem
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(item("Undo", Selector(("undo:")), "z", [.command]))
        menu.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Cut", #selector(NSText.cut(_:)), "x", [.command]))
        menu.addItem(item("Copy", #selector(NSText.copy(_:)), "c", [.command]))
        menu.addItem(item("Paste", #selector(NSText.paste(_:)), "v", [.command]))
        menu.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a", [.command]))
        return menu
    }

    private static func playbackMenu(_ controller: @escaping () -> PlayerWindowController?) -> NSMenu {
        let menu = NSMenu(title: "Playback")
        menu.addItem(item("Play / Pause", #selector(PlayerWindowController.togglePlayback(_:)), " "))
        menu.addItem(item("Next", #selector(PlayerWindowController.playNext(_:)), arrow(NSRightArrowFunctionKey), [.command]))
        menu.addItem(item("Previous", #selector(PlayerWindowController.playPrevious(_:)), arrow(NSLeftArrowFunctionKey), [.command]))
        menu.addItem(item("Repeat One", #selector(PlayerWindowController.toggleRepeatOne(_:)), "r", [.command]))
        menu.addItem(item("Repeat All", #selector(PlayerWindowController.toggleRepeatAll(_:)), "r", [.command, .shift]))
        menu.addItem(.separator())
        let seek = #selector(PlayerWindowController.seekBySeconds(_:))
        menu.addItem(item("Forward 5 Seconds", seek, arrow(NSRightArrowFunctionKey), tag: 5))
        menu.addItem(item("Back 5 Seconds", seek, arrow(NSLeftArrowFunctionKey), tag: -5))
        menu.addItem(item("Forward 30 Seconds", seek, arrow(NSRightArrowFunctionKey), [.shift], tag: 30))
        menu.addItem(item("Back 30 Seconds", seek, arrow(NSLeftArrowFunctionKey), [.shift], tag: -30))
        menu.addItem(item("Forward 1 Second", seek, arrow(NSRightArrowFunctionKey), [.option], tag: 1))
        menu.addItem(item("Back 1 Second", seek, arrow(NSLeftArrowFunctionKey), [.option], tag: -1))
        menu.addItem(item("Jump to Time…", #selector(PlayerWindowController.jumpToTime(_:)), "j", [.command]))
        menu.addItem(.separator())
        menu.addItem(LiveMenu.item("Chapters") {
            guard let state = controller()?.player.state else { return [] }
            return state.chapters.enumerated().map { index, chapter in
                chapterItem(chapter, at: index, isCurrent: index == state.currentChapter)
            }
        })
        menu.addItem(item("Next Chapter", #selector(PlayerWindowController.skipToNextChapter(_:)), arrow(NSRightArrowFunctionKey), [.command, .shift]))
        menu.addItem(item("Previous Chapter", #selector(PlayerWindowController.skipToPreviousChapter(_:)), arrow(NSLeftArrowFunctionKey), [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Next Frame", #selector(PlayerWindowController.stepForward(_:)), "."))
        menu.addItem(item("Previous Frame", #selector(PlayerWindowController.stepBackward(_:)), ","))
        menu.addItem(.separator())
        menu.addItem(item("Faster", #selector(PlayerWindowController.speedUp(_:)), "]"))
        menu.addItem(item("Slower", #selector(PlayerWindowController.slowDown(_:)), "["))
        menu.addItem(item("Normal Speed", #selector(PlayerWindowController.resetSpeed(_:)), "\\"))
        return menu
    }

    private static func chapterItem(_ chapter: Chapter, at index: Int, isCurrent: Bool) -> NSMenuItem {
        let title = "\(chapter.title)  (\(chapter.start.clockText))"
        let menuItem = item(title, #selector(PlayerWindowController.pickChapter(_:)), tag: index)
        menuItem.state = isCurrent ? .on : .off
        return menuItem
    }

    private static func audioMenu(_ controller: @escaping () -> PlayerWindowController?) -> NSMenu {
        let menu = NSMenu(title: "Audio")
        let volume = #selector(PlayerWindowController.changeVolumeBySteps(_:))
        menu.addItem(item("Volume Up", volume, arrow(NSUpArrowFunctionKey), tag: 5))
        menu.addItem(item("Volume Down", volume, arrow(NSDownArrowFunctionKey), tag: -5))
        menu.addItem(item("Mute", #selector(PlayerWindowController.toggleMute(_:)), "m"))
        menu.addItem(.separator())
        menu.addItem(LiveMenu.item("Audio Track") {
            trackItems(controller()?.player.state.audioTracks ?? [], action: #selector(PlayerWindowController.pickAudioTrack(_:)))
        })
        let shift = #selector(PlayerWindowController.shiftAudio(_:))
        menu.addItem(item("Audio 50 ms Later", shift, "k", tag: 50))
        menu.addItem(item("Audio 50 ms Earlier", shift, "j", tag: -50))
        return menu
    }

    private static func videoMenu() -> NSMenu {
        let menu = NSMenu(title: "Video")
        menu.addItem(item("Toggle Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f"))
        menu.addItem(item("Float on Top", #selector(PlayerWindowController.toggleFloating(_:))))
        menu.addItem(.separator())
        let resize = #selector(PlayerWindowController.resizeVideo(_:))
        menu.addItem(item("Half Size", resize, "0", [.command], tag: VideoSize.half.rawValue))
        menu.addItem(item("Normal Size", resize, "1", [.command], tag: VideoSize.normal.rawValue))
        menu.addItem(item("Double Size", resize, "2", [.command], tag: VideoSize.double.rawValue))
        menu.addItem(item("Fit to Screen", resize, "3", [.command], tag: VideoSize.fitScreen.rawValue))
        menu.addItem(.separator())
        let aspectRatio = item("Aspect Ratio", nil)
        aspectRatio.submenu = NSMenu(title: "Aspect Ratio")
        for ratio in AspectRatio.allCases {
            aspectRatio.submenu?.addItem(item(ratio.rawValue, #selector(PlayerWindowController.pickAspectRatio(_:))))
        }
        menu.addItem(aspectRatio)
        menu.addItem(item("Snapshot", #selector(PlayerWindowController.takeSnapshot(_:)), "s", [.command, .shift]))
        return menu
    }

    private static func subtitlesMenu(_ controller: @escaping () -> PlayerWindowController?) -> NSMenu {
        let menu = NSMenu(title: "Subtitles")
        menu.addItem(item("Show Subtitles", #selector(PlayerWindowController.toggleSubtitles(_:)), "c"))
        menu.addItem(item("Add Subtitle File…", #selector(PlayerWindowController.chooseSubtitleFile(_:))))
        menu.addItem(LiveMenu.item("Subtitle Track") {
            trackItems(controller()?.player.state.subtitles.tracks ?? [], action: #selector(PlayerWindowController.pickSubtitleTrack(_:)))
        })
        menu.addItem(.separator())
        let shift = #selector(PlayerWindowController.shiftSubtitles(_:))
        menu.addItem(item("Subtitles 50 ms Later", shift, "h", tag: 50))
        menu.addItem(item("Subtitles 50 ms Earlier", shift, "g", tag: -50))
        return menu
    }

    private static func trackItems(_ tracks: [MediaTrack], action: Selector) -> [NSMenuItem] {
        tracks.map { track in
            let menuItem = item(track.name(), action, tag: track.id)
            menuItem.state = track.isSelected ? .on : .off
            return menuItem
        }
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", [.command]))
        menu.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        NSApp.windowsMenu = menu
        return menu
    }

    private static func item(
        _ title: String,
        _ action: Selector?,
        _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = [],
        tag: Int = 0
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.tag = tag
        return item
    }

    private static func arrow(_ functionKey: Int) -> String {
        String(Character(UnicodeScalar(functionKey)!))
    }
}

final class LiveMenu: NSMenu, NSMenuDelegate {
    private let makeItems: () -> [NSMenuItem]

    static func item(_ title: String, items: @escaping () -> [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = LiveMenu(title: title, items: items)
        return item
    }

    private init(title: String, items: @escaping () -> [NSMenuItem]) {
        makeItems = items
        super.init(title: title)
        delegate = self
    }

    required init(coder: NSCoder) {
        fatalError("LiveMenu is created in code only")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let current = makeItems()
        items = current.isEmpty ? [NSMenuItem(title: "None", action: nil, keyEquivalent: "")] : current
    }
}

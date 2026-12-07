import CoreGraphics
import Foundation
import Testing
@testable import Flick

struct PixelPreviewTests {
    let youtube = URL(string: "https://www.youtube.com/watch?v=aqz-KE-bpKQ")!
    let remembered = URL(string: "https://i.ytimg.com/vi/aqz-KE-bpKQ/hqdefault.jpg")!
    let resolved = URL(string: "https://i.ytimg.com/vi_webp/aqz-KE-bpKQ/maxresdefault.webp")!

    @Test func showsTheRememberedThumbnailWhileTheLinkResolves() {
        let state = PlaybackState().startingNewFile(youtube)

        #expect(PixelPreview(loading: state, remembered: remembered) == PixelPreview(image: remembered, stage: .resolving))
    }

    @Test func showsNothingForANewLinkUntilItResolves() {
        #expect(PixelPreview(loading: PlaybackState().startingNewFile(youtube), remembered: nil) == nil)
    }

    @Test func movesOnOnceTheLinkResolves() {
        var state = PlaybackState().startingNewFile(youtube)
        state.thumbnail = resolved

        #expect(PixelPreview(loading: state, remembered: remembered) == PixelPreview(image: resolved, stage: .opening))
    }

    @Test func staysUpAfterLoadingUntilTheFirstFrameIsReady() {
        var state = PlaybackState().startingNewFile(youtube)
        state.thumbnail = resolved
        state.isLoading = false

        #expect(PixelPreview(loading: state, remembered: remembered) != nil)
    }

    @Test func goesAwayOnceTheFirstFrameIsReady() {
        var state = PlaybackState().startingNewFile(youtube)
        state.thumbnail = resolved
        state.isLoading = false
        state.hasStartedPlaying = true

        #expect(PixelPreview(loading: state, remembered: remembered) == nil)
    }

    @Test func goesAwayWhenTheLinkFails() {
        var state = PlaybackState().startingNewFile(youtube)
        state.isLoading = false
        state.loadFailure = .unplayable

        #expect(PixelPreview(loading: state, remembered: remembered) == nil)
    }

    @Test func comesBackForTheNextLink() {
        var state = PlaybackState().startingNewFile(youtube)
        state.hasStartedPlaying = true

        #expect(PixelPreview(loading: state.startingNewFile(youtube), remembered: remembered) != nil)
    }

    @Test func staysOffWhenReloadingPartWayThrough() {
        var state = PlaybackState().startingNewFile(youtube)
        state.thumbnail = resolved
        state.hasStartedPlaying = true
        state.position = 42

        #expect(PixelPreview(loading: state, remembered: remembered) == nil)
    }

    @Test func staysOffForFiles() {
        let state = PlaybackState().startingNewFile(URL(fileURLWithPath: "/tmp/clip.mp4"))

        #expect(PixelPreview(loading: state, remembered: remembered) == nil)
    }

    @Test func turnsAnImageIntoBlocksOfItsOwnSize() throws {
        let width = 1280, height = 720
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        let image = try #require(context.makeImage())

        let blocks = try #require(image.pixelated(columns: 2))

        #expect(blocks.width == width && blocks.height == height)
        #expect(try distinctColors(in: blocks) == 2)
    }

    @Test func cutsTilesStartingFromTheBottomLeft() throws {
        let width = 120, height = 60
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: height / 2, width: width, height: height / 2))
        let image = try #require(context.makeImage())

        let tiles = image.tiles(columns: 4, rows: 2)

        #expect(tiles.count == 8 && tiles.allSatisfy { $0.width == 30 && $0.height == 30 })
        #expect(isMostlyRed(firstPixel(of: tiles[0])))
        #expect(!isMostlyRed(firstPixel(of: tiles[7])))
    }

    private func isMostlyRed(_ pixel: [UInt8]) -> Bool {
        pixel[0] > 200 && pixel[2] < 50
    }

    private func firstPixel(of image: CGImage) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return pixel
    }

    private func distinctColors(in image: CGImage) throws -> Int {
        let bytes = try #require(image.dataProvider?.data as Data?)
        var colors = Set<UInt32>()
        for offset in stride(from: 0, to: image.width * 4, by: 4) {
            colors.insert(bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) })
        }
        return colors.count
    }
}

struct LoadingProgressTests {
    @Test func creepsTowardsItsCapWhileTheLinkResolvesWithoutReachingIt() {
        var progress = LoadingProgress()
        progress.advance(by: 1, toward: .resolving)
        let afterASecond = progress.fraction
        progress.advance(by: 60, toward: .resolving)

        #expect(afterASecond > 0)
        #expect(progress.fraction > afterASecond && progress.fraction < LoadingProgress.resolvingCap)
    }

    @Test func goesFurtherOnceTheLinkResolves() {
        var progress = LoadingProgress()
        progress.advance(by: 60, toward: .resolving)
        progress.advance(by: 5, toward: .opening)

        #expect(progress.fraction > LoadingProgress.resolvingCap && progress.fraction < LoadingProgress.openingCap)
        #expect(!progress.isComplete)
    }

    @Test func completesQuicklyOnceTheVideoIsReady() {
        var progress = LoadingProgress()
        progress.advance(by: 1, toward: .resolving)
        for _ in 0..<30 { progress.advance(by: 1.0 / 60, toward: nil) }

        #expect(progress.isComplete)
    }
}

struct TileSweepTests {
    let sweep = TileSweep(columns: 24, rows: 14, levels: 3)

    @Test func startsAllCoarseAndEndsAllSharp() {
        #expect(sweep.levels(at: 0).allSatisfy { $0 == 0 })
        #expect(sweep.levels(at: 1).allSatisfy { $0 == 3 })
    }

    @Test func sharpensFromTheBottomUp() {
        let levels = sweep.levels(at: 0.5 / 3)
        let bottomRow = levels[0..<24]
        let topRow = levels[(13 * 24)..<(14 * 24)]

        #expect(bottomRow.allSatisfy { $0 == 1 })
        #expect(topRow.allSatisfy { $0 == 0 })
    }

    @Test func sharpensOneTileAtATime() {
        let before = sweep.levels(at: 0.2)
        let after = sweep.levels(at: 0.2 + 1.0 / Double(24 * 14 * 3))

        #expect(zip(before, after).filter { $0 != $1 }.count == 1)
    }

    @Test func neverLetsOneTileRunTwoStepsAhead() {
        for step in 0...20 {
            let levels = sweep.levels(at: Double(step) / 20)
            #expect(levels.max()! - levels.min()! <= 1)
        }
    }
}

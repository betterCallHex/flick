import CoreGraphics
import Foundation
import Testing
@testable import Flick

struct PixelPreviewTests {
    let youtube = URL(string: "https://www.youtube.com/watch?v=aqz-KE-bpKQ")!
    let remembered = URL(string: "https://i.ytimg.com/vi/aqz-KE-bpKQ/hqdefault.jpg")!
    let resolved = URL(string: "https://i.ytimg.com/vi_webp/aqz-KE-bpKQ/maxresdefault.webp")!

    @Test func showsTheRememberedThumbnailInCoarsePixelsWhileTheLinkResolves() {
        let state = PlaybackState().startingNewFile(youtube)

        #expect(PixelPreview(loading: state, remembered: remembered) == PixelPreview(image: remembered, columns: PixelPreview.coarseColumns))
    }

    @Test func showsNothingForANewLinkUntilItResolves() {
        #expect(PixelPreview(loading: PlaybackState().startingNewFile(youtube), remembered: nil) == nil)
    }

    @Test func sharpensOnceTheLinkResolves() {
        var state = PlaybackState().startingNewFile(youtube)
        state.thumbnail = resolved

        #expect(PixelPreview(loading: state, remembered: remembered) == PixelPreview(image: resolved, columns: PixelPreview.fineColumns))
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

    private func distinctColors(in image: CGImage) throws -> Int {
        let bytes = try #require(image.dataProvider?.data as Data?)
        var colors = Set<UInt32>()
        for offset in stride(from: 0, to: image.width * 4, by: 4) {
            colors.insert(bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) })
        }
        return colors.count
    }
}

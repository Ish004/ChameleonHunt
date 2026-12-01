//
//  SyncScreen.swift
//  The host's side of syncing by screen (v8.2, SquadAlignment): the sync pattern as an
//  image, how big it really is on this screen, and where the screen's middle is from the
//  back camera, whose position is what ARKit tracks.
//

import UIKit

enum SyncScreen {

    /// SyncPattern's pixels as an image: shown on the host's screen and looked for by
    /// the guests' cameras.
    @MainActor static let pattern: CGImage? = {
        let data = Data(SyncPattern.pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: SyncPattern.width, height: SyncPattern.height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: SyncPattern.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()

    /// Pixels per inch of the screen. iOS doesn't say, so these are Apple's published
    /// figures, told apart by the screen's size in pixels: within a couple of per cent for
    /// any model, and ARKit corrects the size it sees as it goes.
    static func pixelsPerInch(_ screen: UIScreen, pad: Bool) -> Float {
        let bounds = screen.nativeBounds
        let short = Int(min(bounds.width, bounds.height)), long = Int(max(bounds.width, bounds.height))
        if pad { return short == 1488 ? 326 : 264 }               // iPad mini, every other iPad
        if short == 1080 && long == 2340 { return 476 }           // iPhone 12 and 13 mini
        if short == 1080 && long == 1920 { return 401 }           // the Plus models
        if (short == 1125 && long == 2436) || (short == 1242 && long == 2688) { return 458 }
        return screen.nativeScale > 2.5 ? 460 : 326
    }

    /// Metres one point covers on this screen.
    static func metresPerPoint(_ screen: UIScreen, pad: Bool) -> Float {
        Float(screen.nativeScale) / pixelsPerInch(screen, pad: pad) * 0.0254
    }

    /// From the back camera to the middle of the screen, in the camera's frame as ARKit
    /// gives it for a portrait screen (viewMatrix(for: .portrait)): x to the right of the
    /// screen as you look at it, y to its top, z out of it. Every iPhone and iPad has its
    /// back camera in the top corner that's on the right as you look at the screen, about
    /// two centimetres in from each edge. Approximate to a centimetre or so, which shifts
    /// the whole room by that much at most.
    static func cameraToMiddle(_ screen: UIScreen, pad: Bool) -> Vec3 {
        let ppi = pixelsPerInch(screen, pad: pad)
        let bounds = screen.nativeBounds
        let width = Float(min(bounds.width, bounds.height)) / ppi * 0.0254
        let height = Float(max(bounds.width, bounds.height)) / ppi * 0.0254
        let bezel: Float = pad ? 0.007 : 0.0025
        let inset: Float = 0.02
        let thickness: Float = pad ? 0.006 : 0.008
        return Vec3(-(width / 2 + bezel - inset), -(height / 2 + bezel - inset), thickness)
    }
}

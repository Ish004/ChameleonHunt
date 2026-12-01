//
//  SyncPattern.swift
//  The picture the host shows on its screen while the others sync (v8.2): what their
//  cameras look for (SquadAlignment has why).
//
//  ARKit finds a picture best when it's busy everywhere, sharp-edged, high in contrast
//  and nowhere the same twice, with no big empty patches. So: a few dozen shapes in the
//  game's colours, of every size, scattered over white inside a thick border, from a
//  fixed seed, so that every device draws exactly the same picture without it being sent.
//
//  Plain Swift, so it's tested in Tools/coretest.
//

import Foundation

enum SyncPattern {
    /// Pixels. 3:2 fits inside an iPhone's screen and an iPad's, held either way.
    static let width = 600
    static let height = 400
    static var aspect: Float { Float(width) / Float(height) }

    /// The game's colours: ink, lime, pink, sun, cyan, and the lilac of a key's lip.
    private static let colours: [(UInt8, UInt8, UInt8)] = [
        (0x1A, 0x0B, 0x3B), (0x8C, 0xE0, 0x4A), (0xFF, 0x4F, 0xA6), (0xFF, 0xD2, 0x3F),
        (0x3E, 0xC8, 0xF0), (0x1A, 0x0B, 0x3B), (0x6B, 0x4F, 0xD8),
    ]

    /// RGBA, row by row from the top.
    static let pixels: [UInt8] = draw()

    private struct Generator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        mutating func unit() -> Float { Float(next() % 10_000) / 10_000 }
    }

    private static func draw() -> [UInt8] {
        var out = [UInt8](repeating: 255, count: width * height * 4)
        func paint(_ x: Int, _ y: Int, _ c: (UInt8, UInt8, UInt8)) {
            let i = (y * width + x) * 4
            out[i] = c.0; out[i + 1] = c.1; out[i + 2] = c.2; out[i + 3] = 255
        }
        var random = Generator(state: 0xC4A3_E1E0_5EED_2026)
        let border = 22
        for _ in 0..<90 {
            let colour = colours[Int(random.next() % UInt64(colours.count))]
            let size = 14 + random.unit() * 80
            let cx = Float(border) + random.unit() * Float(width - 2 * border)
            let cy = Float(border) + random.unit() * Float(height - 2 * border)
            let kind = random.next() % 3
            let turn = random.unit() * .pi
            let (c, s) = (cos(turn), sin(turn))
            let aspect = 0.4 + random.unit() * 1.2
            let reach = Int(size * 1.6) + 2
            for y in max(border, Int(cy) - reach)..<min(height - border, Int(cy) + reach) {
                for x in max(border, Int(cx) - reach)..<min(width - border, Int(cx) + reach) {
                    // In the shape's own turned frame.
                    let dx = Float(x) - cx, dy = Float(y) - cy
                    let u = dx * c + dy * s, v = -dx * s + dy * c
                    let inside: Bool
                    switch kind {
                    case 0: inside = abs(u) < size * 0.5 && abs(v) < size * 0.5 * aspect
                    case 1: inside = (u * u) / (size * size * 0.25) + (v * v) / (size * size * 0.25 * aspect * aspect) < 1
                    default: inside = v > -size * 0.45 && abs(u) < (size * 0.45 - v) * 0.6
                    }
                    if inside { paint(x, y, colour) }
                }
            }
        }
        // The border: ink, all round.
        for y in 0..<height {
            for x in 0..<width where x < border || y < border || x >= width - border || y >= height - border {
                paint(x, y, colours[0])
            }
        }
        return out
    }
}

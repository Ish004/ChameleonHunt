//
//  SquadAlignment.swift
//  Lining a guest's room up with the host's, from the guest's camera looking at the
//  host's screen (v8.2).
//
//  Every device's AR session has its own idea of where things are: its own starting
//  point, facing its own way. For everyone to see a chameleon in the same real place,
//  each guest needs the turn and shift that takes the host's coordinates to its own.
//  Until v8.2 that came from ARKit recognising the room from another device's map, which
//  in playtests took minutes of pointing and nudging, when it happened at all, and was
//  often a few degrees out: enough to leave a chameleon hidden on a wall floating in the
//  air on a friend's screen.
//
//  Now the host shows a pattern on its screen (SyncPattern) and each guest points its
//  camera at it. ARKit finds the pattern in the guest's room; the host knows where its
//  own screen is in its room. Each moment the guest sees it gives a pair: the same point,
//  the middle of the host's screen, in both sets of coordinates, along with the way the
//  screen faces. Both sessions already agree which way is up (ARKit lines every session
//  up with gravity), so what's left is a turn about the vertical and a shift.
//
//  - The turn comes first from which way the screen faces, seen from both sides. That
//    is good to a few degrees.
//  - The host moves its phone slowly from side to side, so the screen's middle traces a
//    line through the room on both devices. Fitting one line to the other gives the turn
//    far more exactly (a centimetre over half a metre is about a degree), and takes over
//    from the first estimate as the line gets longer.
//  - The shift then follows: whatever puts the host's points on the guest's.
//
//  Plain Swift, so it's tested in Tools/coretest.
//

import Foundation
import simd

enum SquadAlignment {

    /// One moment of a guest's camera seeing the host's screen.
    struct Sighting: Sendable {
        /// The middle of the host's screen, in the host's coordinates…
        var host: Vec3
        /// …which way the screen faces there…
        var hostFacing: Vec3
        /// …and the same two in the guest's.
        var guest: Vec3
        var guestFacing: Vec3
    }

    struct Result: Equatable, Sendable {
        /// Radians about the vertical, host to guest.
        var yaw: Float
        var shift: Vec3
        /// How far the host's screen moved across the room while being seen, metres.
        var spread: Float
        /// How far apart the host's points land from the guest's once lined up (root mean
        /// square, metres): small when the sightings agree.
        var misfit: Float
        var count: Int

        /// Takes a transform in the host's coordinates to the guest's.
        var hostToGuest: simd_float4x4 {
            let c = cos(yaw), s = sin(yaw)
            return simd_float4x4(columns: (SIMD4(c, 0, -s, 0), SIMD4(0, 1, 0, 0), SIMD4(s, 0, c, 0),
                                           SIMD4(shift.x, shift.y, shift.z, 1)))
        }

        func apply(_ point: Vec3) -> Vec3 { hostToGuest.transformPoint(point) }
    }

    /// Fewest sightings to go on: half a second of camera frames or so.
    static let fewest = 12
    /// A screen facing more steeply up or down than this (its facing's vertical part) says
    /// little about the turn, and isn't used for it.
    static let steepest: Float = 0.8
    /// How far the screen has to travel before the line it traces is trusted for the turn
    /// on its own, metres. Below this the two estimates are blended.
    static let fullSpread: Float = 0.3
    /// Sightings that disagree with the rest by more than this, once lined up, are left out
    /// (a moment where the guest's camera lost the pattern, or the clocks slipped).
    static let outlier: Float = 0.06

    /// The turn about the vertical that takes direction `a` to direction `b` (only their
    /// level parts count), radians.
    static func yaw(from a: Vec3, to b: Vec3) -> Float {
        atan2(a.z * b.x - a.x * b.z, a.x * b.x + a.z * b.z)
    }

    static func solve(_ sightings: [Sighting]) -> Result? {
        guard sightings.count >= fewest, let first = fit(sightings) else { return nil }
        // Once more without the ones that don't fit.
        let kept = sightings.filter { simd_distance(first.apply($0.host), $0.guest) <= outlier }
        guard kept.count >= fewest, kept.count < sightings.count, let second = fit(kept) else { return first }
        return second
    }

    private static func fit(_ sightings: [Sighting]) -> Result? {
        let n = Float(sightings.count)
        var hostMiddle = Vec3.zero, guestMiddle = Vec3.zero
        for s in sightings { hostMiddle += s.host; guestMiddle += s.guest }
        hostMiddle /= n
        guestMiddle /= n

        // The turn from which way the screen faces: the average of each sighting's, as a
        // direction (so 359° and 1° average to 0°, not 180°).
        var facingSum = Vec2.zero
        for s in sightings {
            guard abs(simd_normalize(s.hostFacing).y) < steepest, abs(simd_normalize(s.guestFacing).y) < steepest else { continue }
            let angle = yaw(from: s.hostFacing, to: s.guestFacing)
            facingSum += Vec2(cos(angle), sin(angle))
        }

        // The turn from the path the screen took: the one that lays the host's level
        // offsets from their middle best over the guest's (a least-squares fit).
        var dotSum: Float = 0, crossSum: Float = 0, spread: Float = 0
        for s in sightings {
            let h = s.host - hostMiddle, g = s.guest - guestMiddle
            dotSum += h.x * g.x + h.z * g.z
            crossSum += h.z * g.x - h.x * g.z
            spread = max(spread, simd_length(Vec2(h.x, h.z)))
        }
        spread *= 2

        let pathWeight = min(1, spread / fullSpread)
        let facingWeight = 1 - pathWeight
        var blend = Vec2.zero
        if simd_length(facingSum) > 1e-4 { blend += simd_normalize(facingSum) * facingWeight }
        if (dotSum * dotSum + crossSum * crossSum).squareRoot() > 1e-6 { blend += simd_normalize(Vec2(dotSum, crossSum)) * pathWeight }
        guard simd_length(blend) > 1e-4 else { return nil }
        let angle = atan2(blend.y, blend.x)

        var result = Result(yaw: angle, shift: .zero, spread: spread, misfit: 0, count: sightings.count)
        result.shift = guestMiddle - result.hostToGuest.transformDirection(hostMiddle)
        var squares: Float = 0
        for s in sightings {
            let d = simd_distance(result.apply(s.host), s.guest)
            squares += d * d
        }
        result.misfit = (squares / n).squareRoot()
        return result
    }
}

/// Host → guests while they sync, about twenty times a second: where the host's screen is
/// right now in the host's room (v8.2).
struct SquadScreenSample: Codable, Equatable, Sendable {
    /// When, on the host's clock.
    var time: Date
    /// The middle of the screen, x y z, metres.
    var middle: [Float]
    /// Which way the screen faces, x y z.
    var facing: [Float]
    /// The sync pattern's width on the screen, metres.
    var width: Float
    /// The host's reference point in the room, a 4×4 transform column by column.
    var origin: [Float]

    var middlePoint: Vec3? { middle.count == 3 ? Vec3(middle[0], middle[1], middle[2]) : nil }
    var facingDirection: Vec3? { facing.count == 3 ? Vec3(facing[0], facing[1], facing[2]) : nil }
}

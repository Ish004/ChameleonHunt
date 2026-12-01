//
//  SurfaceSnap.swift
//  Puts someone else's chameleon back on the surface it was hidden on, as this device
//  sees that surface (v8.2).
//
//  A chameleon travels from its hider's device to the others as a position from the
//  host's reference point. Any error in how a device lined up with the host grows with
//  distance: a degree out is 5 cm at three metres. Along a wall or a floor that hardly
//  shows, but straight out from one it does: in a playtest a chameleon hidden on a wall
//  hung in the air on a friend's screen. So each device looks along the chameleon's own
//  "up" for a surface of its own that faces the same way, near where it landed, and sets
//  it down there, flush. Until v8.2 this was LiDAR devices only, floors and table tops
//  only in practice, and no more than 12 cm away.
//
//  Plain Swift, so it's tested in Tools/coretest.
//

import Foundation
import simd

enum SurfaceSnap {

    /// How far along its "up" a chameleon is looked for a surface, either way, metres.
    static let reach: Float = 0.35
    /// A surface whose facing is further than this from the chameleon's "up" isn't the one
    /// it was hidden on (it's the underside of a shelf it's under, or a wall beside it).
    static let steepest: Float = 30 * .pi / 180
    /// Nearer than this, it's already where it should be.
    static let closeEnough: Float = 0.006

    struct Hit: Sendable {
        var position: Vec3
        var normal: Vec3
    }

    /// The correction, in the chameleon's own frame, that moves it from `placement` onto
    /// the best of `hits` and turns it flush with that surface; identity when it's there
    /// already, nil when none of them will do. Apply it as `placement * correction`, so it
    /// still holds when ARKit nudges the placement a little later.
    static func correction(for placement: simd_float4x4, hits: [Hit]) -> simd_float4x4? {
        let origin = placement.translation
        let up = simd_normalize(placement.yAxis)
        let candidates = hits.filter { simd_length($0.normal) > 1e-4 && simd_dot(simd_normalize($0.normal), up) > cos(steepest) }
        // How far it is from each surface, square to that surface.
        func away(_ hit: Hit) -> Float { simd_dot(origin - hit.position, simd_normalize(hit.normal)) }
        guard let best = candidates.min(by: { abs(away($0)) < abs(away($1)) }) else { return nil }
        let distance = away(best)
        guard abs(distance) <= reach else { return nil }
        let normal = simd_normalize(best.normal)
        let turn = simd_quatf(from: up, to: normal)
        if abs(distance) < closeEnough, turn.angle < 0.01 { return matrix_identity_float4x4 }

        // Straight onto the surface, so it keeps its place along it, and turned flush.
        var corrected = simd_float4x4(turn) * placement
        corrected.columns.3 = SIMD4<Float>(origin - normal * distance, 1)
        return placement.inverse * corrected
    }
}

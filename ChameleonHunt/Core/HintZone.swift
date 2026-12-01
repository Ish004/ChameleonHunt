//
//  HintZone.swift
//  Where the hint sends the seeker in Swarm and Squad (v8.2): an area the chameleon is
//  somewhere in, never the chameleon itself.
//
//  Until v8.2 the hint's arrow pointed at the chameleon and went away the moment it came
//  on screen. A playtester found the catch: turn slowly towards the arrow, and the edge
//  of the screen at the moment it vanishes is where the chameleon is. Now the arrow leads
//  to an area about a metre and a half across, drawn as a circle once it's in view, and
//  the chameleon is somewhere inside it, off its middle by a random amount in a random
//  direction along the surface it's on. Following the arrow to its edge finds the area's
//  middle, which is never where the chameleon is; within the circle it's a search again.
//
//  Plain Swift, so it's tested in Tools/coretest.
//

import Foundation
import simd

enum HintZone {
    /// The area's radius, metres.
    static let radius: Float = 0.75
    /// How far the chameleon sits from the area's middle, metres: never in the middle, and
    /// never so near the edge that a glance at the edge finds it.
    static let nearest: Float = 0.2
    static let furthest: Float = 0.5

    /// Where the area's middle goes for a chameleon at `position` whose "up" (out of the
    /// surface it's on) is `up`. `angle` (radians) and `fraction` (0…1) are its random
    /// draw, kept for the whole hunt: drawn afresh each time, the middles would average
    /// out to the chameleon.
    static func middle(for position: Vec3, up: Vec3, angle: Float, fraction: Float) -> Vec3 {
        let n = simd_length(up) > 1e-4 ? simd_normalize(up) : Vec3(0, 1, 0)
        // Two directions along the surface.
        let helper = abs(n.y) < 0.9 ? Vec3(0, 1, 0) : Vec3(1, 0, 0)
        let along = simd_normalize(simd_cross(n, helper))
        let across = simd_cross(n, along)
        let distance = nearest + (furthest - nearest) * min(max(fraction, 0), 1)
        return position + (along * cos(angle) + across * sin(angle)) * distance
    }
}

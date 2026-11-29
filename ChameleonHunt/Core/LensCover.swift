//
//  LensCover.swift
//  Whether the camera can see the room at all: not with a hand over it, the iPad face
//  down on a table, or a finger resting on the lens.
//
//  The chameleons are drawn over the camera picture in the room's colours. Cover the
//  camera and the picture turns into the dark red glow of a hand, while the chameleons
//  keep the room's colours: every one of them shows as a patch with a clean outline (a
//  playtest screenshot, v8.0). Hiding behind real things, from the depth sensor, didn't
//  catch it: the screenshot has them drawn over the hand. Poor tracking hides them only
//  after a second (TrackingGuard), which is all a seeker needs to see where everything
//  is. So the game looks at the picture itself.
//
//  A covered camera gives a picture no room does: dark even with the exposure turned all
//  the way up, and smooth all over, a glow with no edges anywhere (whatever is on the lens
//  is far too close to be in focus). A dim room still has edges between things. A blank
//  wall close up has none, but once the exposure has adjusted it isn't dark.
//
//  Plain Swift, so it's tested in Tools/coretest.
//

import Foundation

struct LensCover {

    /// One camera picture, boiled down to the two things that tell a covered camera apart.
    struct Reading: Equatable {
        /// Mean brightness of the picture, 0…1.
        var brightness: Float
        /// Share of neighbouring cells, across and down, different enough to be an edge.
        var edges: Float
    }

    /// Darker than this on average, though the camera's exposure tries to bring every
    /// picture up to about 0.45: it's starved of light. (A hand over the lens in a lit
    /// room looks to be about 0.05 to 0.1 in the playtest screenshot: read by eye, not
    /// yet measured on a device. The diagnostics overlay shows the figure.)
    static let darkerThan: Float = 0.18
    /// Fewer edges than this: nothing in focus. Allows for a sliver of light down one side
    /// of a hand that doesn't quite seal (one side's worth is under 3%).
    static let edgesUnder: Float = 0.035
    /// Two neighbouring cells that differ by this, plus a share of the brighter one, are an
    /// edge. Cells average many pixels, so the camera's grain doesn't reach this.
    static let edgeStep: Float = 0.02
    static let edgeShare: Float = 0.1

    /// Seconds a picture has to look covered before the chameleons go: two or three frames.
    static let coverAfter: TimeInterval = 0.05
    /// Seconds it has to look clear before they come back. The exposure, turned right up
    /// while covered, takes about this long to come down again; until it has, the room
    /// looks washed out and the chameleons would stand out against it the other way.
    static let clearAfter: TimeInterval = 0.6

    /// `grid`: the picture's brightness (0…1) averaged over `columns` × `rows` cells, row
    /// by row.
    static func reading(grid: [Float], columns: Int, rows: Int) -> Reading? {
        guard columns > 1, rows > 1, grid.count == columns * rows else { return nil }
        var sum: Float = 0
        for value in grid { sum += value }
        var pairs = 0, edges = 0
        func compare(_ a: Float, _ b: Float) {
            pairs += 1
            if abs(a - b) > edgeStep + edgeShare * max(a, b) { edges += 1 }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let here = grid[row * columns + column]
                if column + 1 < columns { compare(here, grid[row * columns + column + 1]) }
                if row + 1 < rows { compare(here, grid[(row + 1) * columns + column]) }
            }
        }
        return Reading(brightness: sum / Float(grid.count), edges: Float(edges) / Float(pairs))
    }

    static func looksCovered(_ reading: Reading) -> Bool {
        reading.brightness < darkerThan && reading.edges < edgesUnder
    }

    /// The camera is covered, or was until moments ago: the chameleons shouldn't be drawn,
    /// tapped, or learn their colours from the picture.
    private(set) var covered = false
    /// The latest picture looked covered (for the hint, which shouldn't linger).
    private(set) var looksCoveredNow = false
    /// When the pictures started disagreeing with `covered`.
    private var changingSince: TimeInterval?

    /// Feed in each frame's reading. Returns `covered`.
    @discardableResult
    mutating func update(_ reading: Reading, time: TimeInterval) -> Bool {
        looksCoveredNow = Self.looksCovered(reading)
        guard looksCoveredNow != covered else {
            changingSince = nil
            return covered
        }
        let since = changingSince ?? time
        changingSince = since
        if time - since >= (covered ? Self.clearAfter : Self.coverAfter) {
            covered = looksCoveredNow
            changingSince = nil
        }
        return covered
    }

    mutating func reset() {
        self = LensCover()
    }
}

//
//  LensCover.swift
//  Whether the camera can see the room: not with a hand over it, the iPad face down on a
//  table, or a hand over most of the lens with the room showing round one side.
//
//  The chameleons are drawn over the camera picture in the room's colours. Cover the
//  camera and the picture turns into the dark red glow of a hand, while the chameleons
//  keep the room's colours: every one of them shows as a patch with a clean outline (a
//  playtest screenshot, v8.0). Hiding behind real things, from the depth sensor, didn't
//  catch it: the screenshot has them drawn over the hand. Poor tracking hides them only
//  after a second (TrackingGuard), which is all a seeker needs to see where everything
//  is. So the game looks at the picture itself.
//
//  The whole camera covered (v8.0): a picture no room gives, dark even with the exposure
//  turned all the way up, and smooth all over, a glow with no edges anywhere (whatever is
//  on the lens is far too close to be in focus). A dim room still has edges between
//  things. A blank wall close up has none, but once the exposure has adjusted it isn't
//  dark.
//
//  Most of it covered (v8.1): the second playtest screenshot has a hand over about 70% of
//  the picture and a monitor and a bin in the rest, so the picture as a whole has plenty
//  of edges and the check above passed it as clear; the chameleons over the hand showed.
//  So each part of the picture is looked at too. A hand pressed on the lens, measured in
//  that screenshot: smooth (out of focus), dark (0.07 to 0.12) and strongly red, since
//  light through skin loses its green and blue (red part of the colour 0.65 to 0.9 of the
//  brightness). The room around it measured 0.01 to 0.45 on that count, the orange bin
//  highest. And it comes in from an edge of the picture, a big piece of it. Where enough
//  of the picture is like that, it counts as covered; where less is, the chameleons in
//  that part are hidden on their own (ARSessionController.updateActors).
//
//  Plain Swift, so it's tested in Tools/coretest.
//

import Foundation

struct LensCover {

    /// One camera picture, boiled down to what tells a covered camera apart.
    struct Reading: Equatable {
        /// Mean brightness of the picture, 0…1.
        var brightness: Float
        /// Share of neighbouring cells, across and down, different enough to be an edge.
        var edges: Float
        /// Share of the picture with something on the lens (Mask).
        var onLens: Float = 0
    }

    /// Darker than this on average, though the camera's exposure tries to bring every
    /// picture up to about 0.45: it's starved of light.
    static let darkerThan: Float = 0.18
    /// Fewer edges than this: nothing in focus. Allows for a sliver of light down one side
    /// of a hand that doesn't quite seal (one side's worth is under 3%).
    static let edgesUnder: Float = 0.035
    /// Two neighbouring cells that differ by this, plus a share of the brighter one, are an
    /// edge. Cells average many pixels, so the camera's grain doesn't reach this.
    static let edgeStep: Float = 0.02
    static let edgeShare: Float = 0.1
    /// At least this much of the picture with something on the lens counts as covered: the
    /// rest of the room in view is too little to play with, and nothing shows anywhere.
    static let mostlyCovered: Float = 0.5

    /// Seconds a picture has to look covered before the chameleons go: two or three frames.
    static let coverAfter: TimeInterval = 0.05
    /// Seconds it has to look clear before they come back. The exposure, turned right up
    /// while covered, takes about this long to come down again; until it has, the room
    /// looks washed out and the chameleons would stand out against it the other way.
    static let clearAfter: TimeInterval = 0.6

    /// `grid`: the picture's brightness (0…1) averaged over `columns` × `rows` cells, row
    /// by row. `onLens`: Mask.share for the same picture.
    static func reading(grid: [Float], columns: Int, rows: Int, onLens: Float = 0) -> Reading? {
        guard columns > 1, rows > 1, grid.count == columns * rows else { return nil }
        var sum: Float = 0
        for value in grid { sum += value }
        var pairs = 0, edges = 0
        for row in 0..<rows {
            for column in 0..<columns {
                let here = grid[row * columns + column]
                if column + 1 < columns {
                    pairs += 1
                    if isEdge(here, grid[row * columns + column + 1]) { edges += 1 }
                }
                if row + 1 < rows {
                    pairs += 1
                    if isEdge(here, grid[(row + 1) * columns + column]) { edges += 1 }
                }
            }
        }
        return Reading(brightness: sum / Float(grid.count), edges: Float(edges) / Float(pairs), onLens: onLens)
    }

    static func isEdge(_ a: Float, _ b: Float) -> Bool {
        abs(a - b) > edgeStep + edgeShare * max(a, b)
    }

    static func looksCovered(_ reading: Reading) -> Bool {
        (reading.brightness < darkerThan && reading.edges < edgesUnder) || reading.onLens >= mostlyCovered
    }

    /// A grid averaged down to half as many cells each way (for `reading`, whose limits
    /// were set on a coarser grid than the Mask's).
    static func halved(_ grid: [Float], columns: Int, rows: Int) -> [Float] {
        let halfColumns = columns / 2, halfRows = rows / 2
        guard halfColumns > 0, halfRows > 0, grid.count == columns * rows else { return [] }
        var out = [Float](repeating: 0, count: halfColumns * halfRows)
        for row in 0..<halfRows {
            for column in 0..<halfColumns {
                let a = grid[(row * 2) * columns + column * 2], b = grid[(row * 2) * columns + column * 2 + 1]
                let c = grid[(row * 2 + 1) * columns + column * 2], d = grid[(row * 2 + 1) * columns + column * 2 + 1]
                out[row * halfColumns + column] = (a + b + c + d) / 4
            }
        }
        return out
    }

    // MARK: - Which part of the picture

    /// The parts of one camera picture with something on the lens in front of them.
    struct Mask: Equatable {
        let columns: Int
        let rows: Int
        /// Row by row: something on the lens here, or right next to it (a hand's edge is a
        /// blur several cells wide, and a chameleon half in it would still show).
        let blocked: [Bool]
        /// Share of the picture with something on the lens (not counting that margin).
        let share: Float

        static let clear = Mask(columns: 1, rows: 1, blocked: [false], share: 0)

        /// Share of an ellipse of the picture (0…1 across and down, as the cells are) with
        /// something on the lens: a chameleon's outline, roughly. A small one far away that
        /// covers no cell's middle is judged by the cell it's in.
        func share(around centre: SIMD2<Float>, radius: SIMD2<Float>) -> Float {
            guard share > 0 else { return 0 }
            let rx = max(radius.x, 1e-4), ry = max(radius.y, 1e-4)
            guard centre.x > -rx, centre.y > -ry, centre.x < 1 + rx, centre.y < 1 + ry else { return 0 }
            let c0 = max(0, Int(((centre.x - rx) * Float(columns)).rounded(.down)))
            let c1 = min(columns - 1, Int(((centre.x + rx) * Float(columns)).rounded(.down)))
            let r0 = max(0, Int(((centre.y - ry) * Float(rows)).rounded(.down)))
            let r1 = min(rows - 1, Int(((centre.y + ry) * Float(rows)).rounded(.down)))
            var inside = 0, hit = 0
            if c0 <= c1, r0 <= r1 {
                for row in r0...r1 {
                    for column in c0...c1 {
                        let dx = ((Float(column) + 0.5) / Float(columns) - centre.x) / rx
                        let dy = ((Float(row) + 0.5) / Float(rows) - centre.y) / ry
                        guard dx * dx + dy * dy <= 1 else { continue }
                        inside += 1
                        if blocked[row * columns + column] { hit += 1 }
                    }
                }
            }
            if inside > 0 { return Float(hit) / Float(inside) }
            let column = Int(centre.x * Float(columns)), row = Int(centre.y * Float(rows))
            guard column >= 0, row >= 0, column < columns, row < rows else { return 0 }
            return blocked[row * columns + column] ? 1 : 0
        }
    }

    /// Light through a hand pressed on the lens: this dark or darker…
    static let glowDarkerThan: Float = 0.25
    /// …and the red part of its colour (Cr, −0.5…0.5) at least this share of its brightness.
    /// The hand measured 0.65 and up, the room beside it 0.45 at most.
    static let glowRedness: Float = 0.55
    /// So dark it's no colour at all: a hand or anything else that lets no light through.
    static let blackBelow: Float = 0.04
    /// The smallest piece of the picture, touching its edge, taken for something on the
    /// lens. A finger's tip over a corner is about this; a dark-red cushion in the middle
    /// of the view isn't on the lens however it looks.
    static let smallestPatch: Float = 0.1
    /// A chameleon with this much of its outline over something on the lens is hidden.
    static let hiddenFrom: Float = 0.25

    /// `brightness` (0…1) and `redness` (Cr, −0.5…0.5): the picture averaged over
    /// `columns` × `rows` cells, row by row.
    static func mask(brightness: [Float], redness: [Float], columns: Int, rows: Int) -> Mask? {
        let count = columns * rows
        guard columns > 2, rows > 2, brightness.count == count, redness.count == count else { return nil }
        func index(_ column: Int, _ row: Int) -> Int { row * columns + column }

        // Smooth (no edge to any neighbour), dark, and the colour of light through a hand
        // or of no light at all.
        var candidate = [Bool](repeating: false, count: count)
        for row in 0..<rows {
            for column in 0..<columns {
                let i = index(column, row)
                let y = brightness[i], red = redness[i]
                let looks = y < blackBelow || (y < glowDarkerThan && red > max(0.025, glowRedness * y))
                guard looks else { continue }
                var smooth = true
                if column > 0, isEdge(y, brightness[i - 1]) { smooth = false }
                if column + 1 < columns, isEdge(y, brightness[i + 1]) { smooth = false }
                if row > 0, isEdge(y, brightness[i - columns]) { smooth = false }
                if row + 1 < rows, isEdge(y, brightness[i + columns]) { smooth = false }
                candidate[i] = smooth
            }
        }

        // Kept only in big pieces that reach the edge of the picture.
        var onLens = [Bool](repeating: false, count: count)
        var seen = [Bool](repeating: false, count: count)
        var total = 0
        for start in 0..<count where candidate[start] && !seen[start] {
            var piece = [start], next = 0, touchesEdge = false
            seen[start] = true
            while next < piece.count {
                let i = piece[next]; next += 1
                let column = i % columns, row = i / columns
                if column == 0 || row == 0 || column == columns - 1 || row == rows - 1 { touchesEdge = true }
                for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let c = column + dc, r = row + dr
                    guard c >= 0, r >= 0, c < columns, r < rows else { continue }
                    let j = index(c, r)
                    if candidate[j] && !seen[j] { seen[j] = true; piece.append(j) }
                }
            }
            guard touchesEdge, Float(piece.count) >= smallestPatch * Float(count) else { continue }
            for i in piece { onLens[i] = true }
            total += piece.count
        }

        // A cell round each, for the blurred edge.
        var blocked = onLens
        for row in 0..<rows {
            for column in 0..<columns where onLens[index(column, row)] {
                for dr in -1...1 {
                    for dc in -1...1 {
                        let c = column + dc, r = row + dr
                        if c >= 0, r >= 0, c < columns, r < rows { blocked[index(c, r)] = true }
                    }
                }
            }
        }
        return Mask(columns: columns, rows: rows, blocked: blocked, share: Float(total) / Float(count))
    }

    // MARK: - Covered, over time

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

    /// One chameleon with part of the picture covered: gone the moment something on the
    /// lens is over it, back (fading in) once it has been clear for `clearAfter`.
    struct Hold: Equatable {
        private(set) var fade: Float = 1
        private var clearFrom: TimeInterval = -.greatestFiniteMagnitude
        private var lastTime: TimeInterval?

        /// Hidden (or not yet faded back in far enough to be played with).
        var hides: Bool { fade < 0.5 }

        @discardableResult
        mutating func update(blocked: Bool, time: TimeInterval) -> Float {
            let dt = Float(min(max(time - (lastTime ?? time), 0), 0.1))
            lastTime = time
            if blocked {
                fade = 0
                clearFrom = time + LensCover.clearAfter
            } else if time >= clearFrom {
                fade += (1 - fade) * min(1, dt * 6)
                if fade > 0.995 { fade = 1 }
            }
            return fade
        }
    }
}

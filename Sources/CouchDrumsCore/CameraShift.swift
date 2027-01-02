import Foundation

/// Where the picture has moved since the camera started, in whole pixels.
///
/// A plain tabletop has nothing to hold on to, so look at the whole picture. First learn
/// which details stay put. Then move only when most of them have left their place and
/// most of them agree on a new one, twice in a row. Arms, a turned page or a player who
/// leans can't do that. Everything is measured from home, so errors never add up.
struct CameraShift {
    private(set) var x = 0, y = 0
    /// The camera moved and nothing says where to. Stays until the tracker starts over,
    /// or the room the outlines were drawn for is found again.
    private(set) var gone = false
    private var home: Steady?
    /// Where home was learned. Not zero once the room has been learned again.
    private var origin = (x: 0, y: 0)
    /// Since when most steady details have been missing, and how often a search failed.
    private var lost: (since: Double, searches: Int)?
    private var checked = -Double.infinity
    private var size: (width: Int, height: Int)?
    private var search: Search?
    private var candidate: (x: Int, y: Int)?

    /// A quarter-size picture, as its horizontal and vertical edges.
    private struct Edges {
        static let scale = 4
        let width, height: Int
        var across, down: [Float]
        /// How much there is to see.
        private(set) var detail: Float = 0
        init?(_ frame: GrayFrame) {
            let s = Self.scale
            let w = frame.width / s, h = frame.height / s
            guard min(w, h) >= 30 else { return nil }
            width = w
            height = h
            var small = [Float](repeating: 0, count: w * h)
            frame.pixels.withUnsafeBufferPointer { p in
                for y in 0..<(h * s) {
                    let row = y * frame.width, out = y / s * w
                    for x in 0..<(w * s) { small[out + x / s] += Float(p[row + x]) }
                }
            }
            across = [Float](repeating: 0, count: w * h)
            down = across
            let limit: Float = 12, share = 1 / Float(s * s)
            for y in 1..<(h - 1) {
                for x in 1..<(w - 1) {
                    let i = y * w + x
                    across[i] = min(limit, max(-limit, (small[i + 1] - small[i - 1]) * share))
                    down[i] = min(limit, max(-limit, (small[i + w] - small[i - w]) * share))
                    detail += across[i] * across[i] + down[i] * down[i]
                }
            }
        }
    }

    /// The details that looked the same over the first few seconds, in 40 areas.
    private struct Steady {
        static let learn = 8, most = 40, least = 10
        let width, height, columns, rows: Int
        private var across, down, power: [Float]
        private(set) var count = 0
        private(set) var areas = [Area]()
        var detail: Float { areas.reduce(0) { $0 + $1.energy } }
        struct Area {
            let x, y: Range<Int>
            let energy: Float
        }
        init(_ edges: Edges) {
            width = edges.width
            height = edges.height
            columns = width >= height ? 8 : 5
            rows = width >= height ? 5 : 8
            across = [Float](repeating: 0, count: width * height)
            down = across
            power = across
        }
        mutating func add(_ edges: Edges) {
            for i in across.indices {
                let a = edges.across[i], b = edges.down[i]
                across[i] += a
                down[i] += b
                power[i] += a * a + b * b
            }
            count += 1
            guard count >= Self.learn else { return }
            areas = []
            let n = Float(count)
            for row in 0..<rows {
                for column in 0..<columns {
                    let xs = (column * width / columns)..<((column + 1) * width / columns)
                    let ys = (row * height / rows)..<((row + 1) * height / rows)
                    var steady: Float = 0, all: Float = 0
                    for y in ys {
                        for i in (y * width + xs.lowerBound)..<(y * width + xs.upperBound) {
                            steady += across[i] * across[i] + down[i] * down[i]
                            all += power[i]
                        }
                    }
                    steady /= n * n
                    all /= n
                    // Moving things average out. Plain areas have nothing to compare.
                    if steady > 900, steady > 0.5 * all { areas.append(Area(x: xs, y: ys, energy: steady)) }
                }
            }
        }
        /// How well each steady area matches with the picture moved by this much. Nil when
        /// too little of an area is still in view.
        func fits(_ edges: Edges, _ dx: Int, _ dy: Int) -> [Float?] {
            across.withUnsafeBufferPointer { a in down.withUnsafeBufferPointer { b in
            edges.across.withUnsafeBufferPointer { c in edges.down.withUnsafeBufferPointer { d in
                areas.map { area in
                    let x0 = max(area.x.lowerBound, -dx), x1 = min(area.x.upperBound, width - dx)
                    let y0 = max(area.y.lowerBound, -dy), y1 = min(area.y.upperBound, height - dy)
                    guard x0 < x1, y0 < y1 else { return nil }
                    var both: Float = 0, mine: Float = 0, theirs: Float = 0
                    for y in y0..<y1 {
                        let row = y * width, shifted = (y + dy) * width + dx
                        for x in x0..<x1 {
                            let p = a[row + x], q = b[row + x], r = c[shifted + x], s = d[shifted + x]
                            both += p * r + q * s
                            mine += p * p + q * q
                            theirs += r * r + s * s
                        }
                    }
                    let n = Float(count)
                    guard mine / (n * n) > 0.5 * area.energy else { return nil }
                    return max(0, both / (mine * theirs + 1e-3).squareRoot())
                }
            }}}}
        }
    }

    private struct Score {
        var mean: Float = -1
        var agree = 0, seen = 0
        init(_ fits: [Float?]) {
            let known = fits.compactMap { $0 }
            seen = known.count
            guard seen > 0 else { return }
            mean = known.reduce(0, +) / Float(seen)
            agree = known.count { $0 > 0.5 }
        }
    }

    /// A look at every shift up to about a sixth of the picture, a few rows per frame so
    /// no frame is held up.
    private struct Search {
        static let reach = 13, side = 2 * reach + 1, rowsPerFrame = 3
        let edges: Edges
        let here: Score
        var scores = [Score]()
        mutating func advance(_ home: Steady) -> Bool {
            for _ in 0..<Self.rowsPerFrame where scores.count < Self.side * Self.side {
                let dy = scores.count / Self.side - Self.reach
                for dx in -Self.reach...Self.reach { scores.append(Score(home.fits(edges, dx, dy))) }
            }
            return scores.count == Self.side * Self.side
        }
        /// The one place most details agree on, in full-size pixels.
        func answer() -> (x: Int, y: Int)? {
            let n = Self.side
            func mean(_ i: Int) -> Float { scores[i].seen >= 6 ? scores[i].mean : -1 }
            guard let best = scores.indices.max(by: { mean($0) < mean($1) }) else { return nil }
            let bx = best % n, by = best / n, top = mean(best)
            let rival = scores.indices.filter { max(abs($0 % n - bx), abs($0 / n - by)) > 2 }.map(mean).max() ?? -1
            guard Double(scores[best].agree) >= 0.6 * Double(scores[best].seen), top - rival > 0.12,
                top - here.mean > 0.2
            else { return nil }
            func between(_ a: Float, _ c: Float) -> Float {
                let bend = a - 2 * top + c
                return min(a, c) < 0 || bend >= 0 ? 0 : max(-0.5, min(0.5, 0.5 * (a - c) / bend))
            }
            let fx = (1..<(n - 1)).contains(bx) ? between(mean(best - 1), mean(best + 1)) : 0
            let fy = (1..<(n - 1)).contains(by) ? between(mean(best - n), mean(best + n)) : 0
            let scale = Float(Edges.scale)
            return (Int((scale * (Float(bx - Self.reach) + fx)).rounded()),
                    Int((scale * (Float(by - Self.reach) + fy)).rounded()))
        }
    }

    /// Look at a picture as the camera sent it. True when the shift changed.
    mutating func follow(_ frame: GrayFrame) -> Bool {
        if let size, size != (frame.width, frame.height) {
            // A turned iPhone is a new view.
            let moved = x != 0 || y != 0
            self = CameraShift()
            self.size = (frame.width, frame.height)
            return moved
        }
        size = (frame.width, frame.height)
        if var running = search, let home {
            guard running.advance(home) else {
                search = running
                return false
            }
            search = nil
            let found = running.answer().map { (x: $0.x + origin.x, y: $0.y + origin.y) }
            defer { candidate = found }
            if found == nil { lost?.searches += 1 }
            guard let found, let candidate, abs(found.x - candidate.x) <= 4, abs(found.y - candidate.y) <= 4 else {
                return false
            }
            // A quarter-size picture can't tell smaller steps apart. The pads' own details can.
            guard max(abs(found.x - x), abs(found.y - y)) >= Edges.scale else { return false }
            return set(found.x, found.y)
        }
        guard frame.time - checked >= (gone ? 1 : 0.24) || frame.time < checked else { return false }
        checked = frame.time
        guard let edges = Edges(frame) else { return false }
        if home == nil {
            checked = frame.time
            home = Steady(edges)
            origin = (x, y)
        }
        guard let steady = home else { return false }
        let learning = steady.count < Steady.most && x == origin.x && y == origin.y
        if steady.areas.count < Steady.least {
            // Too little stayed put, perhaps because the camera was still being aimed. Try again.
            if learning { home?.add(edges) } else { home = nil }
            return false
        }
        let scale = Double(Edges.scale)
        func step(_ pixels: Int) -> Int { Int((Double(pixels) / scale).rounded(.toNearestOrEven)) }
        let here = Score(steady.fits(edges, step(x - origin.x), step(y - origin.y)))
        if here.agree * 2 >= here.seen {
            candidate = nil
            lost = nil
            gone = false
            if learning { home?.add(edges) }
            return false
        }
        let since = lost?.since ?? frame.time
        lost = (since, lost?.searches ?? 0)
        // A turned page or someone leaving takes some details along. A knock leaves nothing in place.
        let knocked = here.agree * 10 <= here.seen
        // A covered lens or a dark room hides everything without a knock.
        let visible = edges.detail > steady.detail / 4
        if knocked, visible, frame.time - since >= 2, lost!.searches >= 3 { gone = true }
        // After a knock the outlines are wrong in the new view, so there is no use learning it.
        if !knocked, !gone, frame.time - since >= 8 {
            home = nil
            lost = nil
            candidate = nil
        } else {
            search = Search(edges: edges, here: here)
        }
        return false
    }

    /// The same view after a pause or an edit. Time in between doesn't count as lost.
    func resumed() -> CameraShift {
        var next = self
        next.lost = nil
        next.search = nil
        next.candidate = nil
        return next
    }

    /// Put the shift somewhere. True when that changed it.
    mutating func set(_ x: Int, _ y: Int) -> Bool {
        candidate = nil
        lost = nil
        guard x != self.x || y != self.y else { return false }
        self.x = x
        self.y = y
        return true
    }

    /// The picture as if the camera hadn't moved. What it can't see repeats the edge.
    func straighten(_ frame: GrayFrame) -> GrayFrame {
        guard x != 0 || y != 0 else { return frame }
        let w = frame.width, h = frame.height
        let pixels = [UInt8](unsafeUninitializedCapacity: w * h) { out, count in
            frame.pixels.withUnsafeBufferPointer { p in
                for row in 0..<h {
                    let from = min(h - 1, max(0, row + y)) * w
                    for column in 0..<w { out[row * w + column] = p[from + min(w - 1, max(0, column + x))] }
                }
            }
            count = w * h
        }
        return GrayFrame(width: w, height: h, pixels: pixels, time: frame.time, hasCaptureTime: frame.hasCaptureTime)
    }
}

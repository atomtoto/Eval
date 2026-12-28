import Foundation

/// Finds the roots of a function of one real variable from 10⁻¹² to 10¹² on both signs, the
/// closest to zero first. A first scan takes its magnitudes in log space, then the function is
/// followed away from zero: closer where it turns, and up to the edges of where it is defined.
/// A sign change is refined with Brent's method, and a turn back to zero gives a double root.
/// The function returns `nil` where it is undefined. The evaluation count stays bounded.
struct RootSearch {
    /// How many times an interval of the first scan is halved, at least and at most.
    private static let levels = 2, maxLevels = 9
    /// 0,2 decade between the points of the first scan: 121 per sign.
    static let pointsPerSign = 121
    static let maxEvaluations = 6_000
    /// Kept for the sign changes of the first scan, when following a wave takes all the others.
    private static let keptEvaluations = 2_000
    /// The roots looked for by a search that collects them: more than are shown.
    private static let wantedRoots = 7
    /// A pole flips the sign too; a root leaves a residual far below the scanned values.
    private static let residualRatio = 1e-4
    /// What is left of the function at a double root, compared with the points around it…
    private static let touchingRatio = 1e-11
    /// …and at a root on the edge of its domain, where a square root enlarges the rounding errors.
    private static let edgeRatio = 1e-6

    struct Outcome {
        /// The smallest positive root and the negative root of smallest magnitude.
        var positive: Double?
        var negative: Double?
        var isZeroRoot = false
        /// There may be more roots, farther from zero.
        var hasMore = false
        /// Whether no root closer to zero may have been missed for lack of evaluations.
        var isThorough = true
        /// Whether rounding errors hide the function around zero.
        var isLost = false
        /// Whether the function is zero wherever it has a value.
        var isAlwaysZero = false
        /// The roots closest to zero, ascending, when the search collects them.
        var roots: [Double] = []
        /// Evaluations that returned a value, and all evaluations.
        var valid = 0
        var evaluations = 0
    }

    private typealias Point = (x: Double, f: Double)

    private struct Sample {
        let x: Double, f: Double?
    }

    /// One side of zero, followed away from it.
    private struct Side {
        let samples: [Sample]
        var last: Sample?
        /// The last two points, as long as the function stays defined.
        var trail: [Point] = []
        /// The first and the last of the points where the function is exactly zero, and the one before them.
        var zeros: (before: Point?, first: Double, last: Double)?
        /// Whether the function has been something else than zero.
        var isDifferent = false
        /// How many times to halve the next interval.
        var levels = RootSearch.levels
        var roots: [Double] = []
        /// Whether its first root is one where the function turns back, as for sin(x) = 1: no change of sign tells the next ones.
        var isTurn = false
        var isDone: Bool { roots.count > (isTurn ? 1 : 0) }
        /// Whether its waves have become too short to be followed.
        var isBlurred = false
    }

    private let function: (Double) throws -> Double?
    private let accepts: (Double) throws -> Bool
    /// Whether the function is hardly more than its rounding errors at a point.
    private let isNoise: (Double) throws -> Bool
    /// Looks for the closest roots to zero instead of the first one on each side.
    private let collectsAll: Bool
    private let pointsPerSign: Int
    private let maxEvaluations: Int
    private(set) var evaluations = 0
    private(set) var valid = 0
    private var hasMore = false
    private var isThorough = true
    private var isLost = false
    /// The parts of the current interval on a wave, for each size, and the closest values to zero where the
    /// smallest parts are still too large to follow it.
    private var waves = [Int](repeating: 0, count: maxLevels + 1)
    private var blurs: [Double] = []
    /// Below it, what is left of the function beside points where it is zero is rounding errors.
    private var noise = 0.0

    /// `accepts` tells the roots of another function, of which this one is a multiple. A `density` of 16
    /// takes 16 times as many points in the first scan.
    init(collectsAll: Bool = false, density: Int = 1, accepts: @escaping (Double) throws -> Bool = { _ in true },
         isNoise: @escaping (Double) throws -> Bool = { _ in false }, _ function: @escaping (Double) throws -> Double?) {
        self.function = function
        self.accepts = accepts
        self.isNoise = isNoise
        self.collectsAll = collectsAll
        pointsPerSign = (Self.pointsPerSign - 1) * density + 1
        maxEvaluations = Self.maxEvaluations + 2 * (pointsPerSign - Self.pointsPerSign)
    }

    mutating func run() throws -> Outcome {
        var outcome = Outcome()
        var sides: [Side] = []
        for sign in [1.0, -1.0] {
            var samples: [Sample] = []
            for step in 0..<pointsPerSign {
                samples.append(try sample(sign * Foundation.pow(10, -12 + 24 * Double(step) / Double(pointsPerSign - 1))))
            }
            sides.append(Side(samples: samples))
        }
        outcome.isAlwaysZero = valid > 0 && sides.allSatisfy { $0.samples.allSatisfy { ($0.f ?? 0) == 0 } }
        if valid > 0, !outcome.isAlwaysZero {
            outcome.isZeroRoot = try value(0) == 0 && accepts(0)
            try follow(&sides, others: outcome.isZeroRoot ? 1 : 0)
        }
        outcome.positive = sides[0].roots.min()
        outcome.negative = sides[1].roots.max()
        if collectsAll {
            for root in (sides.flatMap(\.roots) + (outcome.isZeroRoot ? [0] : [])).sorted()
            where outcome.roots.last.map({ abs(root - $0) > 1e-7 * abs(root) }) ?? true {
                outcome.roots.append(root)
            }
        }
        outcome.hasMore = hasMore
        outcome.isThorough = isThorough
        outcome.isLost = isLost && !outcome.isZeroRoot
        outcome.valid = valid
        outcome.evaluations = evaluations
        return outcome
    }

    private mutating func value(_ x: Double) throws -> Double? {
        evaluations += 1
        let result = try function(x)
        if result != nil { valid += 1 }
        return result
    }

    private mutating func sample(_ x: Double) throws -> Sample { Sample(x: x, f: try value(x)) }

    private mutating func hasBudget(keeping kept: Int = 0) -> Bool {
        let isLeft = evaluations < maxEvaluations - kept
        if !isLeft { isThorough = false }
        return isLeft
    }

    // MARK: Following the function

    /// Follows both sides together, so that the first roots found are the closest to zero.
    private mutating func follow(_ sides: inout [Side], others: Int) throws {
        for step in 0..<pointsPerSign {
            for index in sides.indices {
                if collectsAll || !sides[index].isDone {
                    if step > 0 { try visitInterval(before: step, &sides[index]) }
                    try visit(sides[index].samples[step], &sides[index])
                    if !collectsAll, sides[index].roots.count > 1 { hasMore = true }
                } else if let a = sides[index].samples[step - 1].f, let b = sides[index].samples[step].f, a != 0, b == 0 || (a < 0) != (b < 0) {
                    hasMore = true
                }
            }
            if collectsAll, sides.reduce(others, { $0 + $1.roots.count }) >= Self.wantedRoots {
                hasMore = true
                return
            }
        }
        for index in sides.indices { try leaveZero(&sides[index]) }
    }

    /// Visits the points between two samples of the first scan.
    private mutating func visitInterval(before step: Int, _ side: inout Side) throws {
        var points: [Sample] = []
        for _ in 0..<2 {
            points = []
            blurs = []
            waves = waves.map { _ in 0 }
            try look(between: side.samples[step - 1], side.samples[step], levels: side.levels, into: &points)
            // Points too far apart may seem to follow each other on a wave: the whole interval takes as many
            // levels as where the wave shows most, and the next one starts with more.
            let most = waves.max() ?? 0
            let levels = min((waves.firstIndex(of: most) ?? 0) + Self.levels, Self.maxLevels)
            let isEnough = levels <= side.levels
            side.levels = most == 0 ? levels : levels + 1
            if isEnough { break }
        }
        // On both sides of a corner, as in |x − 2|, there are only two.
        if blurs.filter({ $0 > noise }).count > 2 { (hasMore, isThorough, side.isBlurred) = (true, false, true) }
        for point in points { try visit(point, &side) }
    }

    /// The points between two samples: three or seven, and more where the function goes through zero, or
    /// does not bend four times less over half the distance, as a smooth curve does.
    private mutating func look(between a: Sample, _ b: Sample, levels: Int, depth: Int = 0, bend: Bend? = nil, isOnWave: Bool = false,
                               into points: inout [Sample]) throws {
        guard a.f != nil || b.f != nil, a.f != 0 || b.f != 0, hasBudget(keeping: Self.keptEvaluations) else { return }
        guard depth < Self.maxLevels else {
            if isOnWave, let start = a.f, let end = b.f { blurs.append(min(abs(start), abs(end))) }
            return
        }
        // A function such as √(1 − (x − 5)²) may only have a value on a small part of the interval.
        let levels = (a.f == nil) == (b.f == nil) ? levels : max(levels, 4)
        let middle = try sample((a.x < 0 ? -1 : 1) * (a.x * b.x).squareRoot())
        let half = Bend(a.f, middle.f, b.f)
        let isWave = if let half, let bend { half.mayReachZero && !half.follows(bend) } else { false }
        if isWave { waves[depth] += 1 }
        let goesOn = depth + 1 < levels || isWave || isOnWave || (depth == 1 && half?.isCurved == true) || (depth < 6 && half?.crossesZero == true)
        if goesOn { try look(between: a, middle, levels: levels, depth: depth + 1, bend: half, isOnWave: isWave, into: &points) }
        points.append(middle)
        if goesOn { try look(between: middle, b, levels: levels, depth: depth + 1, bend: half, isOnWave: isWave, into: &points) }
    }

    /// How far a curve is from a straight line in the middle of an interval, and from a power of x.
    private struct Bend {
        /// In the middle, at the closest point to zero, and from one end to the other.
        let value: Double, least: Double, change: Double
        let crossesZero: Bool
        var fromLine: Double
        var fromPower: Double?

        init?(_ start: Double?, _ middle: Double?, _ end: Double?) {
            guard let start, let middle, let end else { return nil }
            value = abs(middle)
            least = min(value, abs(start), abs(end))
            change = abs(end - start)
            crossesZero = start * end < 0
            fromLine = abs(middle - (start + end) / 2)
            guard start * middle > 0, middle * end > 0 else { return }
            fromPower = abs(Foundation.log(value) - (Foundation.log(abs(start)) + Foundation.log(abs(end))) / 2)
        }

        /// Waves far smaller than the function bring it nowhere near zero, unless it goes through it there.
        var mayReachZero: Bool { crossesZero || fromLine >= 0.3 * least }
        /// Something happens there, even if it is only the foot of a narrow peak.
        var isCurved: Bool { fromLine > 1e-6 * value && fromPower.map { $0 > 1e-6 } ?? true }

        func follows(_ whole: Bend) -> Bool {
            if fromLine <= max(0.35 * whole.fromLine, 0.01 * change, 1e-12 * value) { return true }
            guard let fromPower, let power = whole.fromPower else { return false }
            return fromPower <= max(0.35 * power, 1e-12)
        }
    }

    /// Takes the next sample of a side, and the edge of the domain when there is one before it.
    private mutating func visit(_ next: Sample, _ side: inout Side) throws {
        let last = side.last
        side.last = next
        if let f = next.f {
            if let last, last.f == nil { try visitEdge(from: (next.x, f), to: last.x, &side) }
            try advance(to: (next.x, f), &side)
        } else {
            if let last, let f = last.f { try visitEdge(from: (last.x, f), to: next.x, &side) }
            try leaveZero(&side)
            side.trail = []
        }
    }

    private mutating func visitEdge(from point: Point, to outside: Double, _ side: inout Side) throws {
        var (edge, outside) = (point, outside)
        while hasBudget() {
            let middle = edge.x / 2 + outside / 2
            guard middle != edge.x, middle != outside else { break }
            if let f = try value(middle) { edge = (middle, f) } else { outside = middle }
        }
        guard edge.x != point.x else { return }
        if point.f != 0, edge.f * point.f >= 0, abs(edge.f) <= Self.edgeRatio * abs(point.f) {
            // Against its edge, a logarithm is lost in rounding errors: there may be a root just before.
            if edge.f == 0, let root = try crossing(from: point, toward: edge.x, closest: 1e-12) { try add(root, to: &side) }
            try add(edge.x, to: &side)
        } else {
            try advance(to: edge, &side)
        }
    }

    private mutating func advance(to next: Point, _ side: inout Side) throws {
        guard next.f != 0 else {
            if side.zeros == nil { side.zeros = (side.trail.last, next.x, next.x) } else { side.zeros?.last = next.x }
            side.trail = []
            return
        }
        try leaveZero(to: next, &side)
        let trail = side.trail
        side.trail = trail.suffix(1) + [next]
        guard let last = trail.last else { return }
        if (last.f < 0) != (next.f < 0) {
            if var root = try refine(last, next) {
                // Where it is lost in rounding errors, as around a triple root, the root is in their middle.
                if try value(root * (1 + 1e-8)) == 0 {
                    root = try edge(of: root, toward: last.x).inside / 2 + edge(of: root, toward: next.x).inside / 2
                }
                try add(root, to: &side)
            }
        } else if trail.count == 2, !side.isBlurred, abs(last.f) < abs(trail[0].f) * (1 - 1e-12), abs(last.f) <= abs(next.f), (trail[0].f < 0) == (last.f < 0) {
            let isFirst = side.roots.isEmpty
            for root in try turn(trail[0], last, next) { try add(root, to: &side) }
            if isFirst, !side.roots.isEmpty { side.isTurn = true }
        }
    }

    /// After points where the function is exactly zero, the first of them is a root. When it is zero all
    /// along from the start, this is a rounding, as in sin(x) = x, or there is no end of solutions.
    private mutating func leaveZero(to next: Point? = nil, _ side: inout Side) throws {
        defer { side.isDifferent = true }
        guard let zeros = side.zeros else { return }
        side.zeros = nil
        if let before = zeros.before {
            // With |x − 5| = 4, a point may be exactly on one of two close roots.
            if let root = try crossing(from: before, toward: zeros.first) { try add(root, to: &side) }
            try addFirst(from: zeros.first, to: zeros.last, between: before, next, to: &side)
        } else {
            if side.isDifferent || zeros.first == zeros.last { try add(zeros.first, to: &side) }
            if zeros.first != zeros.last, abs(zeros.last) > 1e-3 { (hasMore, isLost) = (true, true) }
        }
        guard let next else { return }
        if zeros.first != zeros.last { noise = max(noise, 100 * abs(next.f)) }
        if let root = try crossing(from: next, toward: zeros.last) { try add(root, to: &side) }
    }

    /// The other root between a point and a root, when the function has the other sign beside that root.
    private mutating func crossing(from point: Point, toward root: Double, closest: Double = 1e-6) throws -> Double? {
        var distance = 1e-6
        while distance >= closest {
            let beside = root + (point.x - root) * distance
            if let f = try value(beside), f != 0, (f < 0) != (point.f < 0) { return try refine(point, (beside, f)) }
            distance *= 1e-3
        }
        return nil
    }

    /// Adds a root where the function is zero, or the first one when it is zero all along, as in floor(x) = 3.
    private mutating func addFirst(from first: Double, to last: Double, between point: Point, _ next: Point?, to side: inout Side) throws {
        guard try value(first - (first - point.x) * 1e-9) == 0 else { return try add(first, to: &side) }
        let start = try edge(of: first, toward: point.x)
        // Reached without a jump, and soon left, these are the rounding errors around a root.
        if let next, try isNoise(start.outside) {
            let end = try edge(of: last, toward: next.x).inside
            if abs(end - start.inside) < 0.2 * abs(end) { return try add(start.inside / 2 + end / 2, to: &side) }
        }
        guard try accepts(start.inside) else { return }
        // With ceil(x) = 3, 2 is only the limit of the solutions.
        let digits = Foundation.pow(10, 12 - Foundation.log10(abs(start.inside)).rounded(.up))
        side.roots.append(try value((start.inside * digits).rounded() / digits) == 0 ? start.inside : first)
        hasMore = true
    }

    /// The last point where the function is still zero on the way from a zero to a point where it is not, and the next one.
    private mutating func edge(of zero: Double, toward point: Double) throws -> (inside: Double, outside: Double) {
        var (inside, outside) = (zero, point)
        while hasBudget() {
            let middle = outside / 2 + inside / 2
            guard middle != outside, middle != inside else { break }
            if try value(middle) == 0 { inside = middle } else { outside = middle }
        }
        return (inside, outside)
    }

    private mutating func add(_ root: Double, to side: inout Side) throws {
        if try accepts(root) { side.roots.append(root) }
    }

    // MARK: Refining

    /// The roots where the function turns back toward where it came from, without a change of sign:
    /// a double one, as for sin(x) = 1, two close ones, or none.
    private mutating func turn(_ first: Point, _ lowest: Point, _ last: Point) throws -> [Double] {
        var (a, m, b) = (first, lowest, last)
        let negligible = Self.touchingRatio * max(abs(a.f), abs(b.f))
        // Between closer points, a smooth function only shows its rounding errors.
        let least = 1e-7 * abs(b.x - a.x)
        var isCentered = false
        var steepest = 0.0
        for step in 0..<150 where abs(m.f) > negligible {
            // From the middle point, the others are at u and v, with the slopes p and q.
            let (u, v) = (a.x - m.x, b.x - m.x)
            let (p, q) = ((a.f - m.f) / u, (b.f - m.f) / v)
            // The line of a side goes below the curve of the other one: past it, the curve may reach zero.
            // A narrow peak, still far from its top, or a logarithm becomes steeper instead.
            let lines = [-m.f / q, -m.f / p].filter { min(u, v) < $0 && $0 < max(u, v) }
            let slope = max(abs(p), abs(q))
            steepest = max(steepest, slope)
            if lines.isEmpty, slope < 0.5 * steepest, min(abs(u), abs(v)) > least { return [] }
            // The vertex of the parabola through the three points, then where a line meets zero, as |x − 2| does.
            let curvature = (q - p) / (v - u)
            let vertex = (curvature * u - p) / (2 * curvature)
            var move = 0.381966 * (abs(u) > abs(v) ? u : v)
            if step % 3 == 0, min(u, v) < vertex, vertex < max(u, v) { move = vertex }
            if step % 3 == 1, let line = step % 2 == 0 ? lines.first : lines.last { move = line }
            if abs(move) < least, !isCentered {
                isCentered = true
                let root = try centered(m.x)
                if root != m.x, let f = try value(root), abs(f) <= negligible { return [root] }
            }
            let x = m.x + move
            guard x != m.x, x != a.x, x != b.x, hasBudget(), let f = try value(x) else {
                if step % 3 == 2 { break } else { continue }
            }
            let isBefore = (x < m.x) == (a.x < m.x)
            if abs(f) > negligible, (f < 0) != (m.f < 0) {
                let roots = isBefore ? [try refine(a, (x, f)), try refine((x, f), m)] : [try refine(m, (x, f)), try refine((x, f), b)]
                return roots.compactMap { $0 }
            }
            switch (abs(f) < abs(m.f), isBefore) {
            case (true, true): (m, b) = ((x, f), m)
            case (true, false): (a, m) = (m, (x, f))
            case (false, true): a = (x, f)
            case (false, false): b = (x, f)
            }
        }
        guard abs(m.f) <= negligible else { return [] }
        // The line of a side meets a simple root exactly: there is another one beside it.
        for point in [a, b] {
            if let root = try crossing(from: point, toward: m.x) { return [m.x, root] }
        }
        return [try centered(m.x)]
    }

    /// A multiple root, from the values around it: at the root itself, too little is left of the function.
    private mutating func centered(_ root: Double) throws -> Double {
        var root = root
        guard let wide = try sizes(around: root, 2e-3), let close = try sizes(around: root, 1e-3) else { return root }
        let multiplicity = Foundation.log2((wide.before + wide.after) / (close.before + close.after)).rounded()
        guard multiplicity.isFinite, multiplicity >= 2 else { return root }
        let distance = multiplicity == 2 ? 1e-5 : 1e-3
        for _ in 0..<2 {
            guard let (before, after) = try sizes(around: root, distance), before + after > 0 else { return root }
            root += distance * root * (before - after) / (multiplicity * (before + after))
        }
        return root
    }

    private mutating func sizes(around root: Double, _ distance: Double) throws -> (before: Double, after: Double)? {
        guard let before = try value(root * (1 - distance)), let after = try value(root * (1 + distance)) else { return nil }
        return (abs(before), abs(after))
    }

    /// Brent's method between two points of opposite signs; `nil` for a pole, a gap or an exhausted budget.
    private mutating func refine(_ start: Point, _ end: Point) throws -> Double? {
        var (a, b, fa, fb) = (start.x, end.x, start.f, end.f)
        var (c, fc) = (b, fb)
        var d = b - a
        var e = d
        let largest = max(abs(fa), abs(fb))
        // Multiple roots make plain Brent crawl; bisect when the bracket stops halving.
        var width = abs(c - b)
        var stalled = 0
        for _ in 0..<150 {
            guard hasBudget() else { hasMore = true; return nil }
            if (fb > 0) == (fc > 0) { (c, fc) = (a, fa); d = b - a; e = d }
            if abs(fc) < abs(fb) { (a, b, c) = (b, c, b); (fa, fb, fc) = (fb, fc, fb) }
            let tolerance = 2 * Double.ulpOfOne * abs(b)
            let half = 0.5 * (c - b)
            if abs(half) <= tolerance || fb == 0 {
                return abs(fb) <= Self.residualRatio * largest ? b : nil
            }
            if abs(c - b) <= width / 2 { width = abs(c - b); stalled = 0 } else { stalled += 1 }
            if abs(e) >= tolerance, abs(fa) > abs(fb), stalled < 3 {
                var p: Double, q: Double
                let s = fb / fa
                if a == c {
                    p = 2 * half * s
                    q = 1 - s
                } else {
                    let ratio = fa / fc, r = fb / fc
                    p = s * (2 * half * ratio * (ratio - r) - (b - a) * (r - 1))
                    q = (ratio - 1) * (r - 1) * (s - 1)
                }
                if p > 0 { q = -q }
                p = abs(p)
                if 2 * p < min(3 * half * q - abs(tolerance * q), abs(e * q)) {
                    e = d
                    d = p / q
                } else {
                    d = half
                    e = d
                }
            } else {
                d = half
                e = d
            }
            (a, fa) = (b, fb)
            b += abs(d) > tolerance ? d : (half > 0 ? tolerance : -tolerance)
            guard let next = try value(b) else { return nil }
            fb = next
        }
        return nil
    }
}

import Foundation

/// A place on the floor plan. Stored as [x, y]. Not called Point, because Apple's own headers have one.
public struct PlanPoint: Codable, Equatable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        x = try list.decode(Double.self)
        y = try list.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var list = encoder.unkeyedContainer()
        try list.encode((x * 10000).rounded() / 10000)
        try list.encode((y * 10000).rounded() / 10000)
    }

    public func distance(to other: PlanPoint) -> Double { hypot(x - other.x, y - other.y) }

    static func + (a: PlanPoint, b: PlanPoint) -> PlanPoint { PlanPoint(a.x + b.x, a.y + b.y) }
    static func - (a: PlanPoint, b: PlanPoint) -> PlanPoint { PlanPoint(a.x - b.x, a.y - b.y) }
    static func * (a: PlanPoint, k: Double) -> PlanPoint { PlanPoint(a.x * k, a.y * k) }
    func dot(_ other: PlanPoint) -> Double { x * other.x + y * other.y }
    func cross(_ other: PlanPoint) -> Double { x * other.y - y * other.x }
}

public struct Wall: Equatable {
    public var start: PlanPoint
    public var end: PlanPoint

    public init(start: PlanPoint, end: PlanPoint) {
        self.start = start
        self.end = end
    }

    public var length: Double { start.distance(to: end) }
    public var middle: PlanPoint { (start + end) * 0.5 }
    var direction: PlanPoint { length > 0 ? (end - start) * (1 / length) : PlanPoint(0, 0) }

    /// How far along the wall the nearest place to a point is, and how far away the point is.
    func nearest(to point: PlanPoint) -> (along: Double, distance: Double) {
        let along = min(max((point - start).dot(direction), 0), length)
        return (along, point.distance(to: at(along)))
    }

    func at(_ along: Double) -> PlanPoint { start + direction * along }
}

/// Positive when the corners run anticlockwise.
public func signedArea(_ corners: [PlanPoint]) -> Double {
    guard corners.count > 2 else { return 0 }
    return corners.indices.reduce(0) { $0 + corners[$1].cross(corners[($1 + 1) % corners.count]) } / 2
}

public func contains(_ corners: [PlanPoint], _ point: PlanPoint) -> Bool {
    var inside = false
    for i in corners.indices {
        let a = corners[i], b = corners[(i + 1) % corners.count]
        if (a.y > point.y) != (b.y > point.y), point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x {
            inside.toggle()
        }
    }
    return inside
}

/// Tidies a room outline: anticlockwise, with no doubled corners and no corners in the middle of a straight wall.
public func tidied(_ corners: [PlanPoint]) -> [PlanPoint] {
    var result = signedArea(corners) < 0 ? corners.reversed() : corners
    var changed = true
    while changed, result.count > 3 {
        changed = false
        for i in result.indices {
            let before = result[(i + result.count - 1) % result.count], after = result[(i + 1) % result.count]
            let line = Wall(start: before, end: after)
            if result[i].distance(to: after) < 0.03 || (line.length > 0.03 && line.nearest(to: result[i]).distance < 0.01) {
                result.remove(at: i)
                changed = true
                break
            }
        }
    }
    return result
}

/// Joins separately measured walls into one outline. Neighbouring walls are extended until they meet, which closes the gaps
/// that furniture leaves in a scan.
public func outline(joining walls: [Wall]) -> [PlanPoint]? {
    var left = walls.filter { $0.length > 0.05 }
    guard left.count > 2 else { return nil }
    var chain = [left.removeFirst()]
    while !left.isEmpty {
        let end = chain.last!.end
        let near = left.indices.min { a, b in
            min(end.distance(to: left[a].start), end.distance(to: left[a].end)) < min(end.distance(to: left[b].start), end.distance(to: left[b].end))
        }!
        var next = left.remove(at: near)
        if end.distance(to: next.end) < end.distance(to: next.start) { next = Wall(start: next.end, end: next.start) }
        chain.append(next)
    }
    var corners: [PlanPoint] = []
    for i in chain.indices {
        let a = chain[i], b = chain[(i + 1) % chain.count]
        let turn = a.direction.cross(b.direction)
        if abs(turn) > 0.2 {
            let meet = a.start + a.direction * ((b.start - a.start).cross(b.direction) / turn)
            if meet.distance(to: a.end) < 1.5, meet.distance(to: b.start) < 1.5 {
                corners.append(meet)
                continue
            }
        }
        corners += [a.end, b.start]
    }
    let result = tidied(corners)
    return result.count > 2 && abs(signedArea(result)) > 0.3 ? result : nil
}

extension RoomShape {
    /// Adds a door or window where it was seen, moved onto the nearest wall. Returns false when no wall is close enough.
    @discardableResult
    public mutating func add(_ kind: Opening.Kind, id: UUID = UUID(), from a: PlanPoint, to b: PlanPoint, bottom: Double, top: Double) -> Bool {
        let middle = (a + b) * 0.5
        let candidates = walls.enumerated().filter { _, wall in
            abs(wall.direction.dot(Wall(start: a, end: b).direction)) > 0.85
        }
        guard let (index, wall) = candidates.min(by: { $0.element.nearest(to: middle).distance < $1.element.nearest(to: middle).distance }),
              wall.nearest(to: middle).distance < 0.4 else { return false }
        var ends = [wall.nearest(to: a).along, wall.nearest(to: b).along].sorted()
        // A sliver of wall stays beside every opening, so a corner is never cut away.
        ends = [max(ends[0], 0.02), min(ends[1], wall.length - 0.02)]
        // Openings in one wall never overlap.
        for other in openings where other.wall == index {
            let taken = [wall.nearest(to: other.start).along, wall.nearest(to: other.end).along]
            if ends[0] < taken[1], ends[1] > taken[0] {
                if (ends[0] + ends[1]) > (taken[0] + taken[1]) { ends[0] = max(ends[0], taken[1] + 0.02) } else { ends[1] = min(ends[1], taken[0] - 0.02) }
            }
        }
        // Doors reach the floor, and nothing reaches the ceiling.
        let low = kind == .window ? max(bottom, floor) : (bottom - floor < 0.25 ? floor : bottom)
        let high = min(top, ceiling - 0.02)
        guard ends[1] - ends[0] > 0.2, high - low > 0.2 else { return false }
        openings.append(Opening(id: id, kind: kind, wall: index, start: wall.at(ends[0]), end: wall.at(ends[1]), bottom: low, top: high))
        return true
    }
}

import Foundation

/// Measures a room on a phone without LiDAR. The person points the middle of the screen at each corner of the floor, then at
/// the top of one corner, then at opposite corners of every door and window.
public struct CornerTrace {
    public enum Step: Equatable {
        case corners, ceiling, openings
    }

    public enum Problem: Error, Equatable {
        case pointAtFloor, tooClose, wallsCross, tooSmall, pointAtCorner, oddHeight, pointAtWall, otherWall, badOpening
    }

    public let floor: Double
    public private(set) var step = Step.corners
    public private(set) var corners: [PlanPoint] = []
    public private(set) var shape: RoomShape?
    /// The first corner of a door or window that still needs its second.
    public private(set) var firstMark: (wall: Int, point: PlanPoint, height: Double)?

    public init(floor: Double) { self.floor = floor }

    /// Whether marking now would join up with the first corner.
    public func closes(_ ray: Ray) -> Bool {
        guard step == .corners, corners.count > 2, let point = ray.hitsFloor(at: floor) else { return false }
        return point.distance(to: corners[0]) < 0.3
    }

    /// Marks whatever the ray points at.
    public mutating func mark(_ ray: Ray, as kind: Opening.Kind = .door) throws {
        switch step {
        case .corners:
            if closes(ray) { return try close() }
            guard let point = ray.hitsFloor(at: floor) else { throw Problem.pointAtFloor }
            if let last = corners.last {
                guard point.distance(to: last) > 0.1 else { throw Problem.tooClose }
                guard !crosses(from: last, to: point, skippingFirst: false) else { throw Problem.wallsCross }
            }
            corners.append(point)
        case .ceiling:
            let eye = PlanPoint(ray.from.x, ray.from.y), way = PlanPoint(ray.way.x, ray.way.y)
            let off = { (corner: PlanPoint) in abs(atan2(way.cross(corner - eye), way.dot(corner - eye))) }
            guard let corner = shape?.outline.min(by: { off($0) < off($1) }), off(corner) < 0.12, let height = ray.height(above: corner) else {
                throw Problem.pointAtCorner
            }
            guard (1.8 ... 7).contains(height - floor) else { throw Problem.oddHeight }
            shape?.ceiling = height
            step = .openings
        case .openings:
            guard let shape, let hit = ray.hits(shape), hit.height > floor - 0.2, hit.height < shape.ceiling + 0.2 else { throw Problem.pointAtWall }
            guard let first = firstMark else {
                firstMark = hit
                return
            }
            guard first.wall == hit.wall else { throw Problem.otherWall }
            firstMark = nil
            let added = self.shape!.add(kind, from: first.point, to: hit.point, bottom: min(first.height, hit.height), top: max(first.height, hit.height))
            if !added { throw Problem.badOpening }
        }
    }

    public mutating func undo() {
        switch step {
        case .corners:
            if !corners.isEmpty { corners.removeLast() }
        case .ceiling:
            shape = nil
            step = .corners
        case .openings:
            if firstMark != nil {
                firstMark = nil
            } else if shape?.openings.isEmpty == false {
                shape?.openings.removeLast()
            } else {
                step = .ceiling
            }
        }
    }

    private mutating func close() throws {
        guard !crosses(from: corners.last!, to: corners[0], skippingFirst: true) else { throw Problem.wallsCross }
        let room = tidied(corners)
        guard room.count > 2, signedArea(room) > 0.3 else { throw Problem.tooSmall }
        shape = RoomShape(method: .corners, outline: room, floor: floor, ceiling: floor + 2.5)
        step = .ceiling
    }

    private func crosses(from a: PlanPoint, to b: PlanPoint, skippingFirst: Bool) -> Bool {
        let walls = zip(corners, corners.dropFirst()).dropLast().dropFirst(skippingFirst ? 1 : 0)
        return walls.contains { c, d in
            (b - a).cross(c - a) * (b - a).cross(d - a) < 0 && (d - c).cross(a - c) * (d - c).cross(b - c) < 0
        }
    }
}

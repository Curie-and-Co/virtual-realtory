import Foundation

public typealias Vector = SIMD3<Double>

func dot(_ a: Vector, _ b: Vector) -> Double { (a * b).sum() }
func length(_ a: Vector) -> Double { dot(a, a).squareRoot() }

/// Where the phone was and which way it looked. Stored as 16 numbers, column by column. The camera looks along its own -z,
/// with x to the right and y up in the picture as it is stored.
public struct CameraPose: Codable, Equatable {
    public var right: Vector
    public var up: Vector
    public var back: Vector
    public var position: Vector

    public init(right: Vector, up: Vector, back: Vector, position: Vector) {
        self.right = right
        self.up = up
        self.back = back
        self.position = position
    }

    public init(position: Vector, looking way: Vector) {
        let forward = way / length(way)
        let flat = (forward.x * forward.x + forward.y * forward.y).squareRoot()
        right = flat > 1e-6 ? Vector(forward.y / flat, -forward.x / flat, 0) : Vector(1, 0, 0)
        back = -forward
        up = Vector(right.y * forward.z - right.z * forward.y, right.z * forward.x - right.x * forward.z, right.x * forward.y - right.y * forward.x)
        self.position = position
    }

    public var forward: Vector { -back }
    public var ray: Ray { Ray(from: position, way: forward) }

    public init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        var n: [Double] = []
        while !list.isAtEnd { n.append(try list.decode(Double.self)) }
        guard n.count == 16 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "A camera needs 16 numbers"))
        }
        right = Vector(n[0], n[1], n[2])
        up = Vector(n[4], n[5], n[6])
        back = Vector(n[8], n[9], n[10])
        position = Vector(n[12], n[13], n[14])
    }

    public func encode(to encoder: Encoder) throws {
        var list = encoder.unkeyedContainer()
        for (column, last) in [(right, 0.0), (up, 0), (back, 0), (position, 1)] {
            for value in [column.x, column.y, column.z, last] { try list.encode((value * 1e6).rounded() / 1e6) }
        }
    }
}

/// The line through the middle of the screen, used to point at corners and doors on phones without LiDAR.
public struct Ray {
    public var from: Vector
    public var way: Vector

    public init(from: Vector, way: Vector) {
        self.from = from
        self.way = way / length(way)
    }

    /// Where it meets the floor. Nothing beyond 12 metres, where a small tilt moves the point too far.
    public func hitsFloor(at height: Double) -> PlanPoint? {
        guard way.z < -0.02 else { return nil }
        let reach = (height - from.z) / way.z
        guard reach > 0, reach < 12 else { return nil }
        return PlanPoint(from.x + way.x * reach, from.y + way.y * reach)
    }

    /// The wall it hits first, and where.
    public func hits(_ shape: RoomShape) -> (wall: Int, point: PlanPoint, height: Double)? {
        let eye = PlanPoint(from.x, from.y), along = PlanPoint(way.x, way.y)
        var best: (wall: Int, point: PlanPoint, height: Double)?
        var nearest = Double.infinity
        for (index, wall) in shape.walls.enumerated() {
            let across = wall.end - wall.start
            let turn = along.cross(across)
            guard abs(turn) > 1e-9 else { continue }
            let reach = (wall.start - eye).cross(across) / turn
            let share = (wall.start - eye).cross(along) / turn
            if reach > 0.05, reach < nearest, share >= 0, share <= 1 {
                nearest = reach
                best = (index, eye + along * reach, from.z + way.z * reach)
            }
        }
        return best
    }

    /// The height at which it passes a corner, for measuring the ceiling by pointing where the wall meets it.
    public func height(above corner: PlanPoint) -> Double? {
        let along = PlanPoint(way.x, way.y), flat = along.dot(along)
        guard flat > 0.01 else { return nil }
        let reach = (corner - PlanPoint(from.x, from.y)).dot(along) / flat
        return reach > 0 ? from.z + way.z * reach : nil
    }
}

/// Decides which camera frames are worth keeping: sharp ones, from new places or in new directions.
public struct PhotoPicker {
    public static let most = 80

    private var kept: [CameraPose]
    private var last: (pose: CameraPose, time: Double)?
    private var lastKept = -Double.infinity

    public init(kept: [CameraPose] = []) { self.kept = kept }

    /// Call often, with the time in seconds. True means: save this frame.
    public mutating func wants(_ pose: CameraPose, at time: Double) -> Bool {
        defer { last = (pose, time) }
        guard let last, time > last.time, kept.count < Self.most else { return false }
        let seconds = time - last.time
        // Moving or turning faster than this smears an indoor photo.
        guard angle(pose, last.pose) / seconds < 35, length(pose.position - last.pose.position) / seconds < 0.6 else { return false }
        guard time - lastKept > 0.6 else { return false }
        guard kept.allSatisfy({ length($0.position - pose.position) > 0.6 || angle($0, pose) > 22 }) else { return false }
        kept.append(pose)
        lastKept = time
        return true
    }

    private func angle(_ a: CameraPose, _ b: CameraPose) -> Double {
        acos(min(1, max(-1, dot(a.forward, b.forward)))) * 180 / .pi
    }
}

extension RoomShape {
    /// Walls that no photo shows well. The render needs a photo of each to know its colours and finishes.
    public func wallsWithoutPhoto(_ photos: [Photo]) -> [Int] {
        walls.indices.filter { index in
            let wall = walls[index]
            guard wall.length > 0.6 else { return false }
            return !photos.contains { photo in
                let eye = PlanPoint(photo.camera.position.x, photo.camera.position.y)
                let middle = Vector(wall.middle.x, wall.middle.y, (floor + ceiling) / 2)
                let way = middle - photo.camera.position
                // The camera must stand on the room's side of the wall and have its middle in view.
                guard wall.direction.cross(eye - wall.start) > 0.2, dot(way, photo.camera.forward) > 0 else { return false }
                let depth = dot(way, photo.camera.forward)
                let x = photo.lens[0] * dot(way, photo.camera.right) / depth, y = photo.lens[1] * dot(way, photo.camera.up) / depth
                guard abs(x) < Double(photo.width) * 0.5, abs(y) < Double(photo.height) * 0.5 else { return false }
                return Ray(from: photo.camera.position, way: way).hits(self)?.wall == index
            }
        }
    }
}

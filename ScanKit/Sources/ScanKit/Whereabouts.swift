import Foundation

/// Notices when the phone stops knowing where it is between two rooms. ARKit does not say so afterwards: it carries on from a
/// wrong place, and the next room then lands on top of the last one.
public struct PlaceWatch {
    public enum Loss: String, Codable {
        /// The camera stopped, for example for a phone call.
        case interrupted
        /// The camera saw too little to follow for a while, for example inside a pocket.
        case blind
        /// The phone moved further than anyone can walk.
        case jumped
    }

    public private(set) var loss: Loss?
    private var last: (time: Double, position: Vector)?
    private var unsureSince: Double?

    public init() {}

    /// Call a few times a second. `now` and `frame` are in seconds on the same clock, `frame` being when the picture was taken.
    /// `sure` is whether ARKit trusts the position. Pass `patient` while a room is scanned, when plain walls fill the picture.
    public mutating func saw(now: Double, frame: Double, position: Vector, sure: Bool, patient: Bool = false) {
        guard loss == nil else { return }
        if now - frame > 1 { return lose(.interrupted) }
        guard sure else {
            let since = unsureSince ?? frame
            unsureSince = since
            if !patient, frame - since > 1.5 { lose(.blind) }
            return
        }
        unsureSince = nil
        if let last, frame > last.time {
            let moved = length(position - last.position)
            if moved > 0.7, moved / (frame - last.time) > 4 { return lose(.jumped) }
        }
        last = (frame, position)
    }

    public mutating func interrupted() {
        if loss == nil { lose(.interrupted) }
    }

    private mutating func lose(_ reason: Loss) { loss = reason }
}

/// Where the phone was at one moment. A scan keeps these so that a plan that went wrong can be explained.
public struct TrackNote: Codable, Equatable {
    public var time: Date
    public var state: String
    public var position: [Double]
    /// The room being scanned. Left out between rooms.
    public var room: UUID?

    public init(time: Date, state: String, position: Vector, room: UUID?) {
        self.time = time
        self.state = state
        self.position = [position.x, position.y, position.z].map { ($0 * 100).rounded() / 100 }
        self.room = room
    }
}

extension HomeScan {
    /// The scanned room a place is well inside of. When someone is about to scan another room, that means the phone is lost.
    public func room(around place: Vector, except id: UUID) -> Room? {
        rooms.first { room in
            guard room.id != id, let shape = room.shape, (shape.floor ... shape.ceiling).contains(place.z) else { return false }
            let spot = PlanPoint(place.x, place.y)
            return contains(shape.outline, spot) && shape.walls.allSatisfy { $0.nearest(to: spot).distance > 0.4 }
        }
    }

    /// The scanned room that a shape covers the most of, if it is too much for two real rooms.
    public func room(under shape: RoomShape, except id: UUID) -> Room? {
        rooms.compactMap { room -> (room: Room, area: Double)? in
            guard room.id != id, let other = room.shape, min(shape.ceiling, other.ceiling) - max(shape.floor, other.floor) > 1 else { return nil }
            let area = shape.sharedArea(with: other)
            return area > max(0.5, 0.15 * min(shape.area, other.area)) ? (room, area) : nil
        }.max { $0.area < $1.area }?.room
    }

    /// Pairs of rooms that lie on top of each other, the one scanned later first.
    public var overlaps: [(room: Room, under: Room)] {
        let taken = Dictionary(photos.map { ($0.room, $0.takenAt) }, uniquingKeysWith: min)
        let order = rooms.indices.filter { rooms[$0].shape != nil }
            .sorted { (taken[rooms[$0].id] ?? .distantPast, $0) < (taken[rooms[$1].id] ?? .distantPast, $1) }
            .map { rooms[$0] }
        return order.indices.compactMap { index in
            var earlier = self
            earlier.rooms = Array(order[..<index])
            return earlier.room(under: order[index].shape!, except: order[index].id).map { (order[index], $0) }
        }
    }
}

extension RoomShape {
    /// Floor area that two rooms both cover, to about a tenth of a metre.
    func sharedArea(with other: RoomShape) -> Double {
        let step = 0.1
        let x0 = max(outline.map(\.x).min()!, other.outline.map(\.x).min()!), x1 = min(outline.map(\.x).max()!, other.outline.map(\.x).max()!)
        let y0 = max(outline.map(\.y).min()!, other.outline.map(\.y).min()!), y1 = min(outline.map(\.y).max()!, other.outline.map(\.y).max()!)
        guard x1 > x0, y1 > y0 else { return 0 }
        var count = 0
        for x in stride(from: x0 + step / 2, to: x1, by: step) {
            for y in stride(from: y0 + step / 2, to: y1, by: step) {
                let spot = PlanPoint(x, y)
                if contains(outline, spot), contains(other.outline, spot) { count += 1 }
            }
        }
        return Double(count) * step * step
    }
}

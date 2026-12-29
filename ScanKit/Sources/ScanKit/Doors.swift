import Foundation

/// A door seen from one room.
public struct Door: Equatable, Identifiable {
    public var room: Room
    public var opening: Opening
    public var id: UUID { opening.id }
}

extension HomeScan {
    /// Doors and doorways that lead to no scanned room, in the order the rooms were scanned.
    public var doorsToNowhere: [Door] {
        rooms.flatMap { room in
            (room.shape?.openings ?? []).filter { $0.kind != .window && !leadsSomewhere($0, from: room) }.map { Door(room: room, opening: $0) }
        }
    }

    /// The ones nobody has decided to leave closed.
    public var uncheckedDoors: [Door] { doorsToNowhere.filter { $0.opening.closed != true } }

    public mutating func leave(_ door: UUID, closed: Bool) {
        for room in rooms.indices {
            guard let index = rooms[room].shape?.openings.firstIndex(where: { $0.id == door }) else { continue }
            rooms[room].shape!.openings[index].closed = closed ? true : nil
        }
    }

    private func leadsSomewhere(_ opening: Opening, from room: Room) -> Bool {
        let line = Wall(start: opening.start, end: opening.end)
        // Outlines run anticlockwise, so the outside is to the right of each wall.
        let out = PlanPoint(line.direction.y, -line.direction.x)
        return rooms.contains { other in
            guard other.id != room.id, let shape = other.shape, shape.story == room.shape?.story else { return false }
            // Either a step through the door is inside the other room, or that room has a door in the same place. The second
            // covers thick walls, the first a door that was only noticed from one side.
            if [0.35, 0.6].contains(where: { contains(shape.outline, line.middle + out * $0) }) { return true }
            return shape.openings.contains { there in
                guard there.kind != .window else { return false }
                let step = (there.start + there.end) * 0.5 - line.middle
                return abs(step.dot(line.direction)) < 0.5 && (-0.25 ... 0.8).contains(step.dot(out))
            }
        }
    }
}

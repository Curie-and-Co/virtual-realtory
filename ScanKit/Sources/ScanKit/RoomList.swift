import Foundation

extension RoomKind {
    public var title: String {
        switch self {
        case .living: "Living room"
        case .kitchen: "Kitchen"
        case .dining: "Dining room"
        case .bedroom: "Bedroom"
        case .bathroom: "Bathroom"
        case .office: "Office"
        case .hall: "Hallway"
        case .stairs: "Stairs"
        case .laundry: "Laundry"
        case .closet: "Closet"
        case .garage: "Garage"
        case .outdoor: "Outdoor space"
        case .other: "Other room"
        }
    }
}

extension RoomShape {
    /// The kind of room this looks like: what RoomPlan calls it, or else what stands in it.
    public var guess: RoomKind {
        let names: [(String, RoomKind)] = [
            ("livingRoom", .living), ("kitchen", .kitchen), ("diningRoom", .dining), ("bedroom", .bedroom), ("bathroom", .bathroom),
        ]
        if let labels, let match = names.first(where: { labels.contains($0.0) }) { return match.1 }
        let signs: [(String, RoomKind)] = [
            ("toilet", .bathroom), ("bathtub", .bathroom), ("bed", .bedroom), ("stove", .kitchen), ("refrigerator", .kitchen),
            ("sofa", .living), ("washerDryer", .laundry), ("stairs", .stairs),
        ]
        if let match = signs.first(where: { sign, _ in objects.contains { $0.kind == sign } }) { return match.1 }
        // A hallway is mostly doors.
        return openings.filter { $0.kind != .window }.count > 2 && objects.isEmpty ? .hall : .other
    }
}

extension HomeScan {
    /// A name no other room has, such as `Bedroom 2`.
    public func freeName(for kind: RoomKind, except id: UUID? = nil) -> String {
        let taken = Set(rooms.filter { $0.id != id }.map(\.name))
        return (1...).lazy.map { $0 == 1 ? kind.title : "\(kind.title) \($0)" }.first { !taken.contains($0) }!
    }

    /// Changes what kind of room it is. Its name follows, unless someone chose one.
    public mutating func label(_ room: UUID, as kind: RoomKind) {
        guard let index = rooms.firstIndex(where: { $0.id == room }), rooms[index].kind != kind else { return }
        let title = rooms[index].kind.title, name = rooms[index].name
        let automatic = name == title || (name.hasPrefix(title + " ") && Int(name.dropFirst(title.count + 1)) != nil)
        if automatic { rooms[index].name = freeName(for: kind, except: room) }
        rooms[index].kind = kind
    }
}

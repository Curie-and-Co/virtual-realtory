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

/// The list a scan has to balance against, made before anyone starts scanning.
public func roomList(_ counts: [RoomKind: Int]) -> [Room] {
    RoomKind.allCases.flatMap { kind -> [Room] in
        let count = max(0, counts[kind] ?? 0)
        return (0 ..< count).map { Room(name: count > 1 ? "\(kind.title) \($0 + 1)" : kind.title, kind: kind) }
    }
}

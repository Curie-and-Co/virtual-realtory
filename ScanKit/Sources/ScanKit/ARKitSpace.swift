import Foundation

/// ARKit points y up. The scan, like Blender, points z up. A quarter turn about x takes one to the other.
public func fromARKit(_ v: Vector) -> Vector { Vector(v.x, -v.z, v.y) }

extension CameraPose {
    /// From the columns of `ARCamera.transform`.
    public init(arkit right: Vector, _ up: Vector, _ back: Vector, _ position: Vector) {
        self.init(right: fromARKit(right), up: fromARKit(up), back: fromARKit(back), position: fromARKit(position))
    }
}

/// A flat surface or a box as RoomPlan places it: its middle, its own axes, and its size along them.
public struct PlacedBox {
    public var x: Vector
    public var y: Vector
    public var z: Vector
    public var middle: Vector
    public var size: Vector

    /// From the columns of a RoomPlan `transform` and its `dimensions`.
    public init(arkit x: Vector, _ y: Vector, _ z: Vector, _ middle: Vector, size: Vector) {
        self.x = fromARKit(x)
        self.y = fromARKit(y)
        self.z = fromARKit(z)
        self.middle = fromARKit(middle)
        self.size = size
    }

    /// A place given in the box's own axes.
    func at(_ p: Vector) -> Vector { middle + x * p.x + y * p.y + z * p.z }

    var wall: Wall {
        let a = at(Vector(-size.x / 2, 0, 0)), b = at(Vector(size.x / 2, 0, 0))
        return Wall(start: PlanPoint(a.x, a.y), end: PlanPoint(b.x, b.y))
    }

    var bottom: Double { middle.z - size.y / 2 }
    var top: Double { middle.z + size.y / 2 }
}

/// What RoomPlan found in one room.
public struct RoomPlanFindings {
    public var walls: [PlacedBox] = []
    /// Each floor with the corners of its outline, in its own axes.
    public var floors: [(box: PlacedBox, corners: [Vector])] = []
    public var openings: [(id: UUID, kind: Opening.Kind, box: PlacedBox)] = []
    public var objects: [(id: UUID, kind: String, box: PlacedBox)] = []

    /// RoomPlan's names for the parts of the room.
    public var labels: [String] = []

    public init() {}

    /// The room in our own terms, or nil when the scan has no closed outline.
    public func shape() -> RoomShape? {
        let traced = floors.map { floor in tidied(floor.corners.map { let p = floor.box.at($0); return PlanPoint(p.x, p.y) }) }
            .filter { $0.count > 2 }
            .max { abs(signedArea($0)) < abs(signedArea($1)) }
        guard let corners = traced ?? outline(joining: walls.map(\.wall)), abs(signedArea(corners)) > 0.3, !walls.isEmpty else { return nil }
        // Low walls, such as a kitchen island's, say nothing about the ceiling.
        let floor = walls.map(\.bottom).sorted()[walls.count / 2]
        let tallest = walls.map(\.top).max()!
        var shape = RoomShape(method: .lidar, outline: corners, floor: floor, ceiling: tallest)
        for opening in openings {
            let line = opening.box.wall
            shape.add(opening.kind, id: opening.id, from: line.start, to: line.end, bottom: opening.box.bottom, top: opening.box.top)
        }
        shape.objects = objects.map { object in
            // RoomPlan's fronts face the box's own +z, which is -y here when it is not turned.
            Furnishing(
                id: object.id, kind: object.kind,
                center: [object.box.middle.x, object.box.middle.y, object.box.middle.z],
                size: [object.box.size.x, object.box.size.z, object.box.size.y],
                turn: atan2(object.box.x.y, object.box.x.x) * 180 / .pi
            )
        }
        shape.labels = labels.isEmpty ? nil : labels
        return shape
    }
}

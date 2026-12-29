import Foundation

/// One home as the phone measured it. This is `scan.json`, described in docs/scan-format.md.
/// Lengths are metres and z points up.
public struct HomeScan: Codable, Equatable, Identifiable {
    public static let currentVersion = 1

    public var format = "home-scan"
    public var version = HomeScan.currentVersion
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var device: Device?
    public var rooms: [Room]
    public var photos: [Photo]
    /// ARKit's memory of the home. Another app can load it to find the same walls again.
    public var worldMap: String?

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date(), rooms: [Room] = []) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.rooms = rooms
        photos = []
    }
}

public struct Device: Codable, Equatable {
    public var model: String
    public var system: String
    public var lidar: Bool

    public init(model: String, system: String, lidar: Bool) {
        self.model = model
        self.system = system
        self.lidar = lidar
    }
}

public struct Room: Codable, Equatable, Identifiable {
    public enum Status: String, Codable {
        /// Still has to be scanned, or knowingly left out.
        case waiting
        case scanned
        /// Buyers see a closed door with the room's name.
        case closed
    }

    public enum Method: String, Codable {
        case lidar, corners
    }

    public var id: UUID
    public var name: String
    public var kind: RoomKind
    public var status: Status
    public var shape: RoomShape?

    public init(id: UUID = UUID(), name: String, kind: RoomKind, status: Status = .waiting, shape: RoomShape? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.status = status
        self.shape = shape
    }
}

public enum RoomKind: String, Codable, CaseIterable {
    case living, kitchen, dining, bedroom, bathroom, office, hall, stairs, laundry, closet, garage, outdoor, other
}

/// What was measured in a room that was scanned.
public struct RoomShape: Codable, Equatable {
    public var method: Room.Method
    /// 0 is the lowest floor that was scanned.
    public var story = 0
    /// Corners in order, anticlockwise from above. Wall n runs from corner n to corner n + 1.
    public var outline: [PlanPoint]
    public var floor: Double
    public var ceiling: Double
    public var openings: [Opening]
    public var objects: [Furnishing]
    /// RoomPlan's own record of the room, kept so it can be processed again.
    public var source: String?
    /// What RoomPlan takes the room for, such as `bedroom`. An open-plan space can have several.
    public var labels: [String]?

    public init(method: Room.Method, outline: [PlanPoint], floor: Double, ceiling: Double, openings: [Opening] = [], objects: [Furnishing] = []) {
        self.method = method
        self.outline = outline
        self.floor = floor
        self.ceiling = ceiling
        self.openings = openings
        self.objects = objects
    }

    public var walls: [Wall] {
        outline.indices.map { Wall(start: outline[$0], end: outline[($0 + 1) % outline.count]) }
    }

    public var area: Double { abs(signedArea(outline)) }
}

/// A door, window or doorway. Both ends lie exactly on the wall it belongs to.
public struct Opening: Codable, Equatable, Identifiable {
    public enum Kind: String, Codable, CaseIterable {
        case door, window, opening
    }

    public var id: UUID
    public var kind: Kind
    /// Which wall of the outline it is in.
    public var wall: Int
    public var start: PlanPoint
    public var end: PlanPoint
    public var bottom: Double
    public var top: Double
    /// Set when someone said that this door stays shut, because it leads to no scanned room.
    public var closed: Bool?

    public init(id: UUID = UUID(), kind: Kind, wall: Int, start: PlanPoint, end: PlanPoint, bottom: Double, top: Double) {
        self.id = id
        self.kind = kind
        self.wall = wall
        self.start = start
        self.end = end
        self.bottom = bottom
        self.top = top
    }
}

public struct Furnishing: Codable, Equatable, Identifiable {
    public var id: UUID
    /// RoomPlan's name for it, such as `sofa` or `refrigerator`.
    public var kind: String
    /// The middle of the box around it.
    public var center: [Double]
    /// Width, depth and height.
    public var size: [Double]
    /// Degrees anticlockwise from above. At 0 the width runs along x and the front faces -y.
    public var turn: Double

    public init(id: UUID = UUID(), kind: String, center: [Double], size: [Double], turn: Double) {
        self.id = id
        self.kind = kind
        self.center = center
        self.size = size
        self.turn = turn
    }
}

public struct Photo: Codable, Equatable, Identifiable {
    public var id: UUID
    public var file: String
    public var room: UUID
    public var takenAt: Date
    public var width: Int
    public var height: Int
    /// Focal lengths and centre in pixels: fx, fy, cx, cy.
    public var lens: [Double]
    public var camera: CameraPose
    /// Distances in millimetres as a 16-bit PNG that covers the same view, from phones with LiDAR.
    public var depth: String?

    public init(id: UUID = UUID(), file: String, room: UUID, takenAt: Date, width: Int, height: Int, lens: [Double], camera: CameraPose, depth: String? = nil) {
        self.id = id
        self.file = file
        self.room = room
        self.takenAt = takenAt
        self.width = width
        self.height = height
        self.lens = lens
        self.camera = camera
        self.depth = depth
    }
}

extension HomeScan {
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public func room(_ id: UUID) -> Room? { rooms.first { $0.id == id } }

    public func photos(of room: UUID) -> [Photo] { photos.filter { $0.room == room } }

    /// Rooms on the list that nobody has scanned or left out yet. A scan is only sent when there are none.
    public var waiting: [Room] { rooms.filter { $0.status == .waiting } }

    /// Every door is accounted for as well, because a door to nowhere is how a forgotten room shows.
    public var isComplete: Bool { waiting.isEmpty && rooms.contains { $0.status == .scanned } && uncheckedDoors.isEmpty }

    /// Stores what was measured in a room, replacing an earlier scan of it.
    public mutating func finish(_ room: UUID, shape: RoomShape, photos taken: [Photo]) {
        guard let index = rooms.firstIndex(where: { $0.id == room }) else { return }
        rooms[index].shape = shape
        rooms[index].status = .scanned
        photos.removeAll { $0.room == room }
        photos += taken
        numberStories()
    }

    /// Forgets what was measured in a room.
    public mutating func reset(_ room: UUID, to status: Room.Status) {
        guard let index = rooms.firstIndex(where: { $0.id == room }) else { return }
        rooms[index].shape = nil
        rooms[index].status = status
        photos.removeAll { $0.room == room }
        numberStories()
    }

    /// Rooms whose floors are within a flight of steps of each other share a story, so a sunken living room does not
    /// count as a basement.
    mutating func numberStories() {
        let scanned = rooms.indices.filter { rooms[$0].shape != nil }.sorted { rooms[$0].shape!.floor < rooms[$1].shape!.floor }
        var story = 0
        var base = scanned.first.map { rooms[$0].shape!.floor } ?? 0
        for index in scanned {
            let floor = rooms[index].shape!.floor
            if floor - base > 1.8 {
                story += 1
                base = floor
            }
            rooms[index].shape!.story = story
        }
    }
}

import XCTest
@testable import ScanKit

final class HomeScanTests: XCTestCase {
    func shape(floor: Double) -> RoomShape {
        RoomShape(method: .lidar, outline: [PlanPoint(0, 0), PlanPoint(4, 0), PlanPoint(4, 3), PlanPoint(0, 3)], floor: floor, ceiling: floor + 2.5)
    }

    func testRoomListNumbersRepeatedRooms() {
        let rooms = roomList([.bedroom: 2, .kitchen: 1, .bathroom: 0])
        XCTAssertEqual(rooms.map(\.name), ["Kitchen", "Bedroom 1", "Bedroom 2"])
    }

    func testEveryRoomMustBeAccountedFor() {
        var home = HomeScan(name: "Test", rooms: roomList([.kitchen: 1, .laundry: 1]))
        XCTAssertFalse(home.isComplete)
        home.finish(home.rooms[0].id, shape: shape(floor: 0), photos: [])
        XCTAssertEqual(home.waiting.map(\.name), ["Laundry"])
        home.reset(home.rooms[1].id, to: .closed)
        XCTAssertTrue(home.isComplete)
        home.reset(home.rooms[0].id, to: .closed)
        XCTAssertFalse(home.isComplete, "A home with nothing scanned is not a scan")
    }

    func testScanningAgainReplacesPhotos() {
        var home = HomeScan(name: "Test", rooms: roomList([.kitchen: 1, .hall: 1]))
        let pose = CameraPose(position: Vector(0, 0, 1), looking: Vector(1, 0, 0))
        let take = { (room: UUID, file: String) in Photo(file: file, room: room, takenAt: Date(), width: 4, height: 3, lens: [1, 1, 2, 1.5], camera: pose) }
        let (kitchen, hall) = (home.rooms[0].id, home.rooms[1].id)
        home.finish(kitchen, shape: shape(floor: 0), photos: [take(kitchen, "1.jpg")])
        home.finish(hall, shape: shape(floor: 0), photos: [take(hall, "2.jpg")])
        home.finish(kitchen, shape: shape(floor: 0), photos: [take(kitchen, "3.jpg")])
        XCTAssertEqual(home.photos.map(\.file), ["2.jpg", "3.jpg"])
    }

    func testStoriesIgnoreAStepDown() {
        var home = HomeScan(name: "Test", rooms: roomList([.living: 1, .kitchen: 1, .bedroom: 1]))
        for (room, floor) in zip(home.rooms, [-1.8, -1.4, 1.5]) { home.finish(room.id, shape: shape(floor: floor), photos: []) }
        XCTAssertEqual(home.rooms.map { $0.shape!.story }, [0, 0, 1])
    }

    func testTheSampleHomeReadsAndSurvivesARoundTrip() throws {
        let file = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../Samples/garden-flat/scan.json").standardized
        let home = try HomeScan.decoder.decode(HomeScan.self, from: Data(contentsOf: file))
        XCTAssertTrue(home.isComplete)
        XCTAssertEqual(try HomeScan.decoder.decode(HomeScan.self, from: HomeScan.encoder.encode(home)), home)
        for shape in home.rooms.compactMap(\.shape) {
            XCTAssertEqual(tidied(shape.outline), shape.outline)
            for opening in shape.openings {
                let wall = shape.walls[opening.wall]
                XCTAssertLessThan(wall.nearest(to: opening.start).distance, 0.001)
                XCTAssertLessThan(wall.nearest(to: opening.end).distance, 0.001)
            }
        }
    }
}

import XCTest
@testable import ScanKit

final class DoorsTests: XCTestCase {
    private func box(_ x: Double, _ width: Double, doors: [(Double, Double, Double, Double)], floor: Double = 0) -> RoomShape {
        var shape = RoomShape(
            method: .lidar, outline: [PlanPoint(x, 0), PlanPoint(x + width, 0), PlanPoint(x + width, 3), PlanPoint(x, 3)], floor: floor, ceiling: floor + 2.5
        )
        for door in doors { XCTAssertTrue(shape.add(.door, from: PlanPoint(door.0, door.1), to: PlanPoint(door.2, door.3), bottom: floor, top: floor + 2)) }
        return shape
    }

    func testOnlyDoorsToNowhereAreAskedAbout() {
        var home = HomeScan(name: "Test", rooms: roomList([.bedroom: 2]))
        // The first room has a door on the right, to the second room, and one below that leads nowhere.
        home.finish(home.rooms[0].id, shape: box(0, 4, doors: [(4, 1, 4, 1.9), (1, 0, 1.9, 0)]), photos: [])
        XCTAssertEqual(home.uncheckedDoors.count, 2)
        home.finish(home.rooms[1].id, shape: box(4.15, 3, doors: [(4.15, 1.9, 4.15, 1)]), photos: [])
        XCTAssertEqual(home.uncheckedDoors.map(\.opening.start.y), [0])
        XCTAssertFalse(home.isComplete)

        home.leave(home.uncheckedDoors[0].id, closed: true)
        XCTAssertTrue(home.isComplete)
        home.leave(home.doorsToNowhere[0].id, closed: false)
        XCTAssertFalse(home.isComplete, "The answer can be taken back")
    }

    func testADoorNoticedFromOneSideOnly() {
        var home = HomeScan(name: "Test", rooms: roomList([.bedroom: 2]))
        home.finish(home.rooms[0].id, shape: box(0, 4, doors: [(4, 1, 4, 1.9)]), photos: [])
        home.finish(home.rooms[1].id, shape: box(4.15, 3, doors: []), photos: [])
        XCTAssertTrue(home.uncheckedDoors.isEmpty)
    }

    func testAThickWall() {
        var home = HomeScan(name: "Test", rooms: roomList([.bedroom: 2]))
        home.finish(home.rooms[0].id, shape: box(0, 4, doors: [(4, 1, 4, 1.9)]), photos: [])
        home.finish(home.rooms[1].id, shape: box(4.7, 3, doors: [(4.7, 1.9, 4.7, 1)]), photos: [])
        XCTAssertTrue(home.uncheckedDoors.isEmpty)
    }

    func testRoomsUpstairsDoNotCount() {
        var home = HomeScan(name: "Test", rooms: roomList([.bedroom: 2]))
        home.finish(home.rooms[0].id, shape: box(0, 4, doors: [(4, 1, 4, 1.9)]), photos: [])
        home.finish(home.rooms[1].id, shape: box(4.15, 3, doors: [], floor: 2.8), photos: [])
        XCTAssertEqual(home.uncheckedDoors.count, 1)
    }
}

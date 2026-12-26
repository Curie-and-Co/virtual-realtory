import XCTest
@testable import ScanKit

final class GeometryTests: XCTestCase {
    let square = [Point(0, 0), Point(4, 0), Point(4, 3), Point(0, 3)]

    func testTidyingTurnsAnticlockwiseAndDropsUselessCorners() {
        let messy = [Point(0, 0), Point(0, 3), Point(4, 3), Point(4, 1.5), Point(4, 0.01), Point(4, 0)]
        let clean = tidied(messy)
        XCTAssertEqual(clean.count, 4)
        XCTAssertEqual(signedArea(clean), 12, accuracy: 0.1)
    }

    func testWallsWithGapsInAnyOrderBecomeARoom() throws {
        // An L-shaped room. A wardrobe hid part of one corner, and walls run in both directions.
        let walls = [
            Wall(start: Point(0, 0), end: Point(4.98, 0)), Wall(start: Point(2, 4), end: Point(2.01, 2.2)),
            Wall(start: Point(5, 2), end: Point(5, 0.6)), Wall(start: Point(5, 2), end: Point(2, 2)),
            Wall(start: Point(0, 4), end: Point(0, 0.02)), Wall(start: Point(0.1, 4), end: Point(2, 4)),
        ]
        let room = try XCTUnwrap(outline(joining: walls))
        XCTAssertEqual(room.count, 6)
        XCTAssertEqual(signedArea(room), 14, accuracy: 0.15)
    }

    func testTooFewWallsAreNotARoom() {
        XCTAssertNil(outline(joining: [Wall(start: Point(0, 0), end: Point(4, 0)), Wall(start: Point(4, 0), end: Point(4, 3))]))
    }

    func testOpeningsLandOnTheirWall() throws {
        var room = RoomShape(method: .lidar, outline: square, floor: 0, ceiling: 2.6)
        XCTAssertTrue(room.add(.door, from: Point(1.9, 0.08), to: Point(1.0, 0.05), bottom: 0.04, top: 2.05))
        let door = try XCTUnwrap(room.openings.first)
        XCTAssertEqual(door.wall, 0)
        XCTAssertEqual(door.start.y, 0, accuracy: 1e-9)
        XCTAssertEqual(door.start.x, 1.0, accuracy: 1e-6)
        XCTAssertEqual(door.end.x, 1.9, accuracy: 1e-6)
        XCTAssertEqual(door.bottom, 0)
    }

    func testOpeningsStayInsideTheWallAndApart() {
        var room = RoomShape(method: .lidar, outline: square, floor: 0, ceiling: 2.6)
        XCTAssertTrue(room.add(.window, from: Point(4, -0.3), to: Point(4, 1.2), bottom: 0.9, top: 2.9))
        XCTAssertTrue(room.add(.window, from: Point(4, 1.1), to: Point(4, 2), bottom: 0.9, top: 2.1))
        XCTAssertGreaterThan(room.openings[0].start.y, 0)
        XCTAssertLessThan(room.openings[0].top, 2.6)
        XCTAssertGreaterThan(room.openings[1].start.y, room.openings[0].end.y)
        XCTAssertFalse(room.add(.window, from: Point(4, 0.2), to: Point(4, 1), bottom: 0.9, top: 2.1), "It is inside the first one")
        XCTAssertFalse(room.add(.door, from: Point(2, 1.4), to: Point(2.9, 1.4), bottom: 0, top: 2), "It is in the middle of the room")
    }
}

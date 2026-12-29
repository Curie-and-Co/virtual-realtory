import XCTest
@testable import ScanKit

final class WhereaboutsTests: XCTestCase {
    /// Walks at a normal pace, five looks a second.
    private func walk(_ watch: inout PlaceWatch, from start: Double, seconds: Double, sure: Bool = true, patient: Bool = false) {
        for i in 0 ..< Int(seconds * 5) {
            let time = start + Double(i) / 5
            watch.saw(now: time + 0.02, frame: time, position: Vector(time * 1.2, 0, 0), sure: sure, patient: patient)
        }
    }

    func testAnOrdinaryWalkKeepsThePlace() {
        var watch = PlaceWatch()
        walk(&watch, from: 0, seconds: 20)
        walk(&watch, from: 20, seconds: 1, sure: false)
        walk(&watch, from: 21, seconds: 5)
        XCTAssertNil(watch.loss)
    }

    func testACoveredCameraLosesThePlace() {
        var watch = PlaceWatch()
        walk(&watch, from: 0, seconds: 2)
        walk(&watch, from: 2, seconds: 2.5, sure: false)
        XCTAssertEqual(watch.loss, .blind)
        walk(&watch, from: 5, seconds: 5)
        XCTAssertEqual(watch.loss, .blind, "Seeing again does not mean the place is right again")
    }

    func testAPlainWallIsFineWhileScanning() {
        var watch = PlaceWatch()
        walk(&watch, from: 0, seconds: 5, sure: false, patient: true)
        XCTAssertNil(watch.loss)
    }

    func testAJumpAndAStoppedCameraLoseThePlace() {
        var watch = PlaceWatch()
        watch.saw(now: 1, frame: 1, position: Vector(0, 0, 0), sure: true)
        watch.saw(now: 1.2, frame: 1.2, position: Vector(2, 0, 0), sure: true)
        XCTAssertEqual(watch.loss, .jumped)

        watch = PlaceWatch()
        watch.saw(now: 1, frame: 1, position: Vector(0, 0, 0), sure: true)
        watch.saw(now: 2.5, frame: 1, position: Vector(0, 0, 0), sure: true)
        XCTAssertEqual(watch.loss, .interrupted)
    }

    private func box(_ x: Double, _ y: Double, _ width: Double, _ depth: Double, floor: Double = 0) -> RoomShape {
        RoomShape(
            method: .lidar, outline: [PlanPoint(x, y), PlanPoint(x + width, y), PlanPoint(x + width, y + depth), PlanPoint(x, y + depth)],
            floor: floor, ceiling: floor + 2.5
        )
    }

    func testStartingTheNextRoomInsideTheLastOne() {
        var home = HomeScan(name: "Test", rooms: roomList([.bedroom: 2]))
        let (first, second) = (home.rooms[0].id, home.rooms[1].id)
        home.finish(first, shape: box(0, 0, 4, 5), photos: [])
        XCTAssertEqual(home.room(around: Vector(2, 2, 1.4), except: second)?.id, first)
        XCTAssertNil(home.room(around: Vector(3.8, 2, 1.4), except: second), "In the doorway")
        XCTAssertNil(home.room(around: Vector(5, 2, 1.4), except: second), "Next door")
        XCTAssertNil(home.room(around: Vector(2, 2, 4.2), except: second), "Upstairs")
        XCTAssertNil(home.room(around: Vector(2, 2, 1.4), except: first), "Scanning the same room again")
    }

    func testRoomsOnTopOfEachOther() {
        var home = HomeScan(name: "Test", rooms: roomList([.bedroom: 3]))
        let ids = home.rooms.map(\.id)
        home.finish(ids[0], shape: box(0, 0, 4, 5), photos: [])
        XCTAssertNil(home.room(under: box(4.1, 0, 4, 5), except: ids[1]))
        XCTAssertNil(home.room(under: box(3.8, 0, 4, 5), except: ids[1]), "A little is only measuring error")
        XCTAssertNil(home.room(under: box(0, 0, 4, 5, floor: 2.8), except: ids[1]), "The floor above")
        XCTAssertEqual(home.room(under: box(2, 1, 5, 4), except: ids[1])?.id, ids[0])

        home.finish(ids[1], shape: box(4.1, 0, 4, 5), photos: [])
        XCTAssertTrue(home.overlaps.isEmpty)
        home.finish(ids[2], shape: box(5, 1, 4, 4), photos: [])
        XCTAssertEqual(home.overlaps.map(\.room.id), [ids[2]])
        XCTAssertEqual(home.overlaps.map(\.under.id), [ids[1]])
    }
}

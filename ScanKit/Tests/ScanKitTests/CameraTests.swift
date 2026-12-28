import XCTest
@testable import ScanKit

final class CameraTests: XCTestCase {
    let room = RoomShape(method: .corners, outline: [PlanPoint(0, 0), PlanPoint(4, 0), PlanPoint(4, 3), PlanPoint(0, 3)], floor: 0, ceiling: 2.5)

    func testPointingAtTheFloorFindsACorner() throws {
        let hit = try XCTUnwrap(Ray(from: Vector(1, 1, 1.5), way: Vector(3, 2, -1.5)).hitsFloor(at: 0))
        XCTAssertEqual(hit.distance(to: PlanPoint(4, 3)), 0, accuracy: 1e-9)
        XCTAssertNil(Ray(from: Vector(1, 1, 1.5), way: Vector(1, 0, 0.2)).hitsFloor(at: 0), "It points up")
        XCTAssertNil(Ray(from: Vector(1, 1, 1.5), way: Vector(1, 0, -0.05)).hitsFloor(at: 0), "It is too far to be exact")
    }

    func testPointingAtAWallFindsTheNearestOne() throws {
        let hit = try XCTUnwrap(Ray(from: Vector(1, 1, 1.5), way: Vector(1, 0, -0.1)).hits(room))
        XCTAssertEqual(hit.wall, 1)
        XCTAssertEqual(hit.point.x, 4, accuracy: 1e-9)
        XCTAssertEqual(hit.height, 1.2, accuracy: 1e-9)
    }

    func testCeilingHeightFromACorner() throws {
        let height = try XCTUnwrap(Ray(from: Vector(1, 1, 1.5), way: Vector(3, 2, 1)).height(above: PlanPoint(4, 3)))
        XCTAssertEqual(height, 2.5, accuracy: 1e-9)
    }

    func testPickerKeepsSharpNewViewsOnly() {
        var picker = PhotoPicker()
        let ahead = CameraPose(position: Vector(1, 1, 1.5), looking: Vector(1, 0, 0))
        XCTAssertFalse(picker.wants(ahead, at: 0), "Speed is not known yet")
        XCTAssertTrue(picker.wants(ahead, at: 0.2))
        XCTAssertFalse(picker.wants(ahead, at: 2), "It already has this view")
        let whipped = CameraPose(position: Vector(1, 1, 1.5), looking: Vector(0, 1, 0))
        XCTAssertFalse(picker.wants(whipped, at: 2.2), "Turned too fast to be sharp")
        XCTAssertTrue(picker.wants(whipped, at: 2.4))
        let stepped = CameraPose(position: Vector(1.8, 1, 1.5), looking: Vector(0, 1, 0))
        XCTAssertFalse(picker.wants(stepped, at: 2.6), "Moved too fast to be sharp")
        XCTAssertTrue(picker.wants(stepped, at: 3.4))
    }

    func testWallsWithoutAPhoto() {
        let pose = CameraPose(position: Vector(0.6, 1.5, 1.5), looking: Vector(1, 0, -0.1))
        let photo = Photo(file: "a.jpg", room: UUID(), takenAt: Date(), width: 1920, height: 1440, lens: [1400, 1400, 960, 720], camera: pose)
        XCTAssertEqual(room.wallsWithoutPhoto([]), [0, 1, 2, 3])
        XCTAssertEqual(room.wallsWithoutPhoto([photo]), [0, 2, 3])
    }

    func testPoseIsAProperTurn() {
        let pose = CameraPose(position: Vector(0, 0, 0), looking: Vector(0, 1, 0))
        XCTAssertEqual(pose.right, Vector(1, 0, 0))
        XCTAssertEqual(pose.up, Vector(0, 0, 1))
        // ARKit's own untouched camera looks along -z with y up, which is north here.
        let arkit = CameraPose(arkit: Vector(1, 0, 0), Vector(0, 1, 0), Vector(0, 0, 1), Vector(0, 0, 0))
        XCTAssertEqual(length(arkit.forward - pose.forward), 0, accuracy: 1e-12)
        XCTAssertEqual(length(arkit.up - pose.up), 0, accuracy: 1e-12)
    }
}

import XCTest
@testable import ScanKit

final class RoomPlanTests: XCTestCase {
    /// A wall, door or window between two places on the plan, as RoomPlan would report it in ARKit's space.
    func upright(_ a: PlanPoint, _ b: PlanPoint, _ low: Double, _ high: Double) -> PlacedBox {
        let wide = a.distance(to: b), x = Vector((b.x - a.x) / wide, 0, -(b.y - a.y) / wide)
        return PlacedBox(arkit: x, Vector(0, 1, 0), Vector(-x.z, 0, x.x), Vector((a.x + b.x) / 2, (low + high) / 2, -(a.y + b.y) / 2), size: Vector(wide, high - low, 0))
    }

    /// Scanned with the phone held 1.4 m above the floor, where ARKit puts its origin.
    func findings() -> RoomPlanFindings {
        let c = [PlanPoint(0, 0), PlanPoint(4, 0), PlanPoint(4, 3), PlanPoint(0, 3)]
        var found = RoomPlanFindings()
        found.walls = (0 ..< 4).map { upright(c[$0], c[($0 + 1) % 4], -1.4, 1.2) }
        found.openings = [(UUID(), .door, upright(PlanPoint(1, 0), PlanPoint(1.9, 0), -1.4, 0.65)), (UUID(), .window, upright(PlanPoint(4, 1), PlanPoint(4, 2.4), -0.5, 0.8))]
        let turned = PlacedBox(arkit: Vector(0, 0, -1), Vector(0, 1, 0), Vector(1, 0, 0), Vector(0.5, -1, -1.5), size: Vector(2, 0.8, 0.9))
        found.objects = [(UUID(), "sofa", turned)]
        return found
    }

    func testWallsOnly() throws {
        let room = try XCTUnwrap(findings().shape())
        XCTAssertEqual(room.area, 12, accuracy: 0.01)
        XCTAssertEqual(room.floor, -1.4, accuracy: 1e-9)
        XCTAssertEqual(room.ceiling, 1.2, accuracy: 1e-9)
        XCTAssertEqual(room.openings.map(\.kind), [.door, .window])
        let sofa = try XCTUnwrap(room.objects.first)
        XCTAssertEqual(sofa.size, [2, 0.9, 0.8])
        XCTAssertEqual(sofa.turn, 90, accuracy: 1e-9)
        XCTAssertEqual(sofa.center[1], 1.5, accuracy: 1e-9)
    }

    func testTheTracedFloorWins() throws {
        var found = findings()
        // Lying flat: its own z points up.
        let flat = PlacedBox(arkit: Vector(1, 0, 0), Vector(0, 0, -1), Vector(0, 1, 0), Vector(2, -1.4, -1.5), size: Vector(4, 3, 0))
        found.floors = [(flat, [Vector(-2, -1.5, 0), Vector(2, -1.5, 0), Vector(2, 1.5, 0), Vector(0, 1.5, 0), Vector(0, 0.5, 0), Vector(-2, 0.5, 0)])]
        let room = try XCTUnwrap(found.shape())
        XCTAssertEqual(room.outline.count, 6)
        XCTAssertEqual(room.area, 10, accuracy: 0.01)
    }

    func testNothingFound() {
        XCTAssertNil(RoomPlanFindings().shape())
    }
}

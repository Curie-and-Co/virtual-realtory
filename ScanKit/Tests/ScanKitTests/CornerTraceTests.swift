import XCTest
@testable import ScanKit

final class CornerTraceTests: XCTestCase {
    let eye = Vector(2, 1.5, 0.1)  // held 1.5 m above a floor at -1.4

    func toward(_ x: Double, _ y: Double, _ z: Double) -> Ray { Ray(from: eye, way: Vector(x, y, z) - eye) }

    func traced(_ corners: [(Double, Double)]) throws -> CornerTrace {
        var trace = CornerTrace(floor: -1.4)
        for (x, y) in corners { try trace.mark(toward(x, y, -1.4)) }
        return trace
    }

    func testAWholeRoom() throws {
        // Clockwise on purpose. People walk either way.
        var trace = try traced([(0, 0), (0, 3), (4, 3), (4, 0)])
        XCTAssertTrue(trace.closes(toward(0.1, 0.1, -1.4)))
        try trace.mark(toward(0.1, 0.1, -1.4))
        XCTAssertEqual(trace.step, .ceiling)
        try trace.mark(toward(4, 3, 1.2))
        XCTAssertEqual(trace.step, .openings)
        try trace.mark(toward(1, 0, -1.35), as: .door)
        try trace.mark(toward(1.9, 0, 0.65), as: .door)
        try trace.mark(toward(4, 1, 0.8), as: .window)
        try trace.mark(toward(4, 2, -0.5), as: .window)
        let room = try XCTUnwrap(trace.shape)
        XCTAssertEqual(room.area, 12, accuracy: 0.001)
        XCTAssertEqual(room.ceiling, 1.2, accuracy: 0.001)
        XCTAssertEqual(room.openings.map(\.kind), [.door, .window])
        XCTAssertEqual(room.openings[0].bottom, -1.4)
        XCTAssertEqual(room.openings[1].top, 0.8, accuracy: 0.001)
    }

    func testMistakesAreExplained() throws {
        var trace = try traced([(0, 0), (4, 0), (4, 3)])
        XCTAssertThrowsError(try trace.mark(toward(4, 3, 1))) { XCTAssertEqual($0 as? CornerTrace.Problem, .pointAtFloor) }
        XCTAssertThrowsError(try trace.mark(toward(4, 2.95, -1.4))) { XCTAssertEqual($0 as? CornerTrace.Problem, .tooClose) }
        XCTAssertThrowsError(try trace.mark(toward(2, -1, -1.4))) { XCTAssertEqual($0 as? CornerTrace.Problem, .wallsCross) }
        try trace.mark(toward(0, 3, -1.4))
        try trace.mark(toward(0, 0, -1.4))
        XCTAssertThrowsError(try trace.mark(toward(2, 0, 1))) { XCTAssertEqual($0 as? CornerTrace.Problem, .pointAtCorner) }
        XCTAssertThrowsError(try trace.mark(toward(0, 0, -0.5))) { XCTAssertEqual($0 as? CornerTrace.Problem, .oddHeight) }
        try trace.mark(toward(0, 0, 1.1))
        try trace.mark(toward(1, 0, -1.3))
        XCTAssertThrowsError(try trace.mark(toward(4, 1, 0.5))) { XCTAssertEqual($0 as? CornerTrace.Problem, .otherWall) }
    }

    func testUndoGoesAllTheWayBack() throws {
        var trace = try traced([(0, 0), (4, 0), (4, 3), (0, 3), (0, 0)])
        try trace.mark(toward(4, 3, 1.2))
        try trace.mark(toward(1, 0, -1.35))
        for _ in 0 ..< 7 { trace.undo() }
        XCTAssertEqual(trace.step, .corners)
        XCTAssertTrue(trace.corners.isEmpty)
    }
}

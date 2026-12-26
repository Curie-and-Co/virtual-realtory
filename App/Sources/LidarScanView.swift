import ScanKit
import SwiftUI

#if !targetEnvironment(simulator)
import RoomPlan
import simd

/// Scans a room with Apple's RoomPlan. Walls appear as the person looks around.
struct LidarScanView: View {
    @ObservedObject var session: ScanSession
    let room: Room
    let folder: URL
    let done: (RoomShape) -> Void

    @State private var stopping = false
    @State private var problem: String?
    @State private var attempt = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            RoomCapture(session: session, folder: folder, stopping: stopping) { result in
                switch result {
                case let .success(shape): done(shape)
                case let .failure(error): problem = message(for: error)
                }
            }
            .id(attempt)
            .ignoresSafeArea()
            VStack(spacing: 12) {
                PhotoCount(count: session.photos.count)
                Button(stopping ? "Finishing…" : "Finish room") { stopping = true }
                    .buttonStyle(.main)
                    .disabled(stopping || session.photos.isEmpty)
            }
            .padding()
        }
        .onAppear { session.beginPhotos(of: room.id) }
        .alert("This room needs another try", isPresented: .constant(problem != nil), presenting: problem) { _ in
            Button("Scan again") {
                problem = nil
                stopping = false
                session.discardPhotos()
                session.beginPhotos(of: room.id)
                attempt += 1
            }
        } message: { Text($0) }
    }

    private func message(for error: Error) -> String {
        switch error as? RoomCaptureSession.CaptureError {
        case .exceedSceneSizeLimit: "It is too large to measure in one go. Scan it in parts, each as its own room."
        case .deviceTooHot: "Your phone is too warm. Let it cool down for a few minutes first."
        case .worldTrackingFailure: "The phone lost its place. Move slowly and keep walls and furniture in view."
        default: "Walk along the walls and look at each one from floor to ceiling, including the corners."
        }
    }
}

private struct RoomCapture: UIViewRepresentable {
    let session: ScanSession
    let folder: URL
    let stopping: Bool
    let finished: (Result<RoomShape, Error>) -> Void

    func makeCoordinator() -> RoomCaptureCoordinator { RoomCaptureCoordinator() }

    func makeUIView(context: Context) -> RoomCaptureView {
        let view = RoomCaptureView(frame: .zero, arSession: session.ar)
        context.coordinator.finished = finished
        context.coordinator.record = folder.appendingPathComponent("roomplan/\(UUID().uuidString).json")
        view.delegate = context.coordinator
        view.captureSession.run(configuration: RoomCaptureSession.Configuration())
        return view
    }

    func updateUIView(_ view: RoomCaptureView, context: Context) {
        context.coordinator.finished = finished
        if stopping, !context.coordinator.stopped {
            context.coordinator.stopped = true
            // The AR session goes on, or the next room would not line up with this one.
            view.captureSession.stop(pauseARSession: false)
        }
    }

    static func dismantleUIView(_ view: RoomCaptureView, coordinator: RoomCaptureCoordinator) {
        coordinator.finished = nil
        if !coordinator.stopped { view.captureSession.stop(pauseARSession: false) }
    }
}

@objc(RoomCaptureCoordinator)
final class RoomCaptureCoordinator: NSObject, RoomCaptureViewDelegate {
    var finished: ((Result<RoomShape, Error>) -> Void)?
    var record: URL?
    var stopped = false

    override init() { super.init() }
    // RoomPlan's delegate has to be NSCoding, though nothing here is ever stored.
    required init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) {}

    func captureView(shouldPresent data: CapturedRoomData, error: Error?) -> Bool {
        if let error {
            report(.failure(error))
            return false
        }
        return true
    }

    func captureView(didPresent room: CapturedRoom, error: Error?) {
        if let error { return report(.failure(error)) }
        guard var shape = RoomPlanFindings(room).shape() else { return report(.failure(CocoaError(.coderInvalidValue))) }
        if let record, let data = try? JSONEncoder().encode(room) {
            try? FileManager.default.createDirectory(at: record.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? data.write(to: record, options: [.atomic, .completeFileProtection])) != nil { shape.source = "roomplan/\(record.lastPathComponent)" }
        }
        report(.success(shape))
    }

    private func report(_ result: Result<RoomShape, Error>) {
        DispatchQueue.main.async { [self] in
            finished?(result)
            finished = nil
        }
    }
}

extension RoomPlanFindings {
    init(_ room: CapturedRoom) {
        self.init()
        walls = room.walls.map { PlacedBox($0.transform, $0.dimensions) }
        floors = room.floors.map { floor in
            (PlacedBox(floor.transform, floor.dimensions), floor.polygonCorners.map { Vector(Double($0.x), Double($0.y), Double($0.z)) })
        }
        openings = room.doors.map { ($0.identifier, .door, PlacedBox($0.transform, $0.dimensions)) }
            + room.windows.map { ($0.identifier, .window, PlacedBox($0.transform, $0.dimensions)) }
            + room.openings.map { ($0.identifier, .opening, PlacedBox($0.transform, $0.dimensions)) }
        objects = room.objects.map { ($0.identifier, String(describing: $0.category), PlacedBox($0.transform, $0.dimensions)) }
    }
}

extension PlacedBox {
    init(_ t: simd_float4x4, _ size: simd_float3) {
        self.init(arkit: Vector(t.columns.0), Vector(t.columns.1), Vector(t.columns.2), Vector(t.columns.3), size: Vector(Double(size.x), Double(size.y), Double(size.z)))
    }
}
#endif

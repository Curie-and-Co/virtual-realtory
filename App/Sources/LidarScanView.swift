import ScanKit
import SwiftUI

#if !targetEnvironment(simulator)
import ARKit
import RoomPlan
import simd

/// Scans a room with Apple's RoomPlan, whose picture lies behind this one in `ScannerLayer`.
struct LidarScanView: View {
    @ObservedObject var session: ScanSession
    let room: Room
    let folder: URL
    let done: (RoomShape) -> Void

    @State private var stopping = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            PhotoCount(count: session.photos.count)
            Button(stopping ? "Finishing…" : "Finish room") {
                stopping = true
                session.scanner.finish()
            }
            .buttonStyle(.main)
            .disabled(stopping || session.photos.isEmpty)
        }
        .padding()
        .onAppear(perform: begin)
        .onDisappear { session.scanner.cancel() }
        .alert("This room needs another try", isPresented: .constant(problem != nil), presenting: problem) { _ in
            Button("Scan again") {
                problem = nil
                stopping = false
                session.discardPhotos()
                begin()
            }
        } message: { Text($0) }
    }

    private func begin() {
        session.beginPhotos(of: room.id)
        session.scanner.begin(record: folder.appendingPathComponent("roomplan/\(UUID().uuidString).json")) { result in
            switch result {
            case let .success(shape): done(shape)
            case let .failure(error): problem = message(for: error)
            }
        }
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

/// RoomPlan's own picture of the scan. It has to stay on screen, if only behind other things, for as long as the home is open.
struct ScannerLayer: UIViewRepresentable {
    let session: ScanSession

    func makeUIView(context: Context) -> RoomCaptureView { session.scanner.view }
    func updateUIView(_ view: RoomCaptureView, context: Context) {}
}

/// One RoomPlan view for the whole home. Since iOS 17.4, taking it off the screen resets the AR session's place, and the next
/// room then lands on top of the last one. So it is made once and each room runs on it in turn, as Apple's guide does.
@MainActor
final class RoomScanner {
    let view: RoomCaptureView
    private let listener = RoomCaptureListener()
    private var scanning = false

    init(_ ar: ARSession) {
        view = RoomCaptureView(frame: UIScreen.main.bounds, arSession: ar)
        view.delegate = listener
    }

    func begin(record: URL, finished: @escaping (Result<RoomShape, Error>) -> Void) {
        listener.record = record
        listener.finished = { [weak self] result in
            self?.scanning = false
            finished(result)
        }
        scanning = true
        view.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    func finish() {
        listener.ignored = 0
        // The AR session goes on, or the next room would not line up with this one.
        view.captureSession.stop(pauseARSession: false)
    }

    func cancel() {
        guard scanning else { return }
        scanning = false
        listener.finished = nil
        listener.ignored += 1
        view.captureSession.stop(pauseARSession: false)
    }
}

@objc(RoomCaptureListener)
final class RoomCaptureListener: NSObject, RoomCaptureViewDelegate {
    var finished: ((Result<RoomShape, Error>) -> Void)?
    var record: URL?
    /// Scans that were given up, whose results may still arrive.
    var ignored = 0

    override init() { super.init() }
    // RoomPlan's delegate has to be NSCoding, though nothing here is ever stored.
    required init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) {}

    func captureView(shouldPresent data: CapturedRoomData, error: Error?) -> Bool {
        if ignored > 0 {
            ignored -= 1
            return false
        }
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
            let tell = finished
            finished = nil
            tell?(result)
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
        labels = room.sections.map { String(describing: $0.label) }
        objects = room.objects.map { ($0.identifier, String(describing: $0.category), PlacedBox($0.transform, $0.dimensions)) }
    }
}

extension PlacedBox {
    init(_ t: simd_float4x4, _ size: simd_float3) {
        self.init(arkit: Vector(t.columns.0), Vector(t.columns.1), Vector(t.columns.2), Vector(t.columns.3), size: Vector(Double(size.x), Double(size.y), Double(size.z)))
    }
}
#endif

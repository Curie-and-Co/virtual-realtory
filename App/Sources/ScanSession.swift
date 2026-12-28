import ARKit
import CoreImage
import ImageIO
import ScanKit
import UniformTypeIdentifiers

/// The one AR session a home is scanned with. Rooms only line up while it keeps running, so it lives as long as the home's
/// screen and finds its place again from the saved map after an interruption.
@MainActor
final class ScanSession: NSObject, ObservableObject {
    enum Tracking: Equatable {
        case starting
        case good
        /// Looking for a room it already knows.
        case finding
        case poor(String)
    }

    nonisolated static let hasLidar = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)

    @Published private(set) var tracking = Tracking.starting
    @Published private(set) var photos: [Photo] = []
    /// The height of the floor the phone stands over, in scan coordinates.
    @Published private(set) var floor: Double?

    let ar = ARSession()
    private(set) var running = false
    private var folder: URL?
    private var room: UUID?
    private var picker = PhotoPicker()
    private let writer = PhotoWriter()

    func start(in folder: URL, map: String?) {
        guard !running else { return }
        self.folder = folder
        let setup = ARWorldTrackingConfiguration()
        setup.planeDetection = [.horizontal]
        if Self.hasLidar, ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) { setup.frameSemantics = .sceneDepth }
        if let map, let data = try? Data(contentsOf: folder.appendingPathComponent(map)) {
            setup.initialWorldMap = try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: data)
        }
        tracking = setup.initialWorldMap == nil ? .starting : .finding
        ar.delegate = self
        ar.run(setup)
        running = true
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            Task { @MainActor in self.look() }
        }
    }

    /// Which way the middle of the screen points now.
    var ray: Ray? { ar.currentFrame.map { CameraPose($0.camera).ray } }

    // MARK: Photos

    func beginPhotos(of room: UUID) {
        photos = []
        picker = PhotoPicker()
        self.room = room
    }

    /// Stops taking photos and hands over the ones that were saved.
    func endPhotos() async -> [Photo] {
        room = nil
        let saved = await writer.finish()
        let taken = photos.filter { saved.contains($0.id) }
        photos = []
        return taken
    }

    func discardPhotos() {
        room = nil
        let taken = photos
        photos = []
        guard let folder else { return }
        Task {
            _ = await writer.finish()
            for file in taken.flatMap({ [$0.file, $0.depth] }).compactMap({ $0 }) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
            }
        }
    }

    /// Saves what the session remembers, so the next room can be scanned after the app was closed. Returns the file's name.
    func saveMap() async -> String? {
        guard let folder, let map = try? await ar.currentWorldMap(),
              let data = try? NSKeyedArchiver.archivedData(withRootObject: map, requiringSecureCoding: true) else { return nil }
        let name = "world.arworldmap"
        do {
            try data.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
            return name
        } catch {
            return nil
        }
    }

    // MARK: Watching the camera

    private func look() {
        guard let frame = ar.currentFrame else { return }
        update(frame.camera.trackingState)
        if floor == nil || room == nil { findFloor(in: frame) }
        guard tracking == .good, let room, let folder else { return }
        let pose = CameraPose(frame.camera)
        guard picker.wants(pose, at: frame.timestamp) else { return }
        let id = UUID()
        let lens = frame.camera.intrinsics
        let photo = Photo(
            id: id, file: "photos/\(id.uuidString).jpg", room: room, takenAt: Date(),
            width: CVPixelBufferGetWidth(frame.capturedImage), height: CVPixelBufferGetHeight(frame.capturedImage),
            lens: [lens[0][0], lens[1][1], lens[2][0], lens[2][1]].map(Double.init), camera: pose,
            depth: frame.sceneDepth == nil ? nil : "photos/\(id.uuidString)-depth.png"
        )
        photos.append(photo)
        writer.write(photo, picture: frame.capturedImage, depth: frame.sceneDepth?.depthMap, in: folder)
    }

    private func update(_ state: ARCamera.TrackingState) {
        let next: Tracking = switch state {
        case .normal: .good
        case .notAvailable: tracking == .finding ? .finding : .starting
        case .limited(.relocalizing): .finding
        case .limited(.initializing): tracking == .finding ? .finding : .starting
        case .limited(.excessiveMotion): .poor("Move more slowly")
        case .limited(.insufficientFeatures): .poor("Turn on more lights, or point at something with more detail")
        case .limited: .poor("Hold still for a moment")
        }
        if next != tracking { tracking = next }
    }

    private func findFloor(in frame: ARFrame) {
        let camera = Double(frame.camera.transform.columns.3.y)
        let levels = frame.anchors.compactMap { $0 as? ARPlaneAnchor }
            .filter { $0.alignment == .horizontal && $0.planeExtent.width * $0.planeExtent.height > 0.25 }
            .map { Double($0.transform.columns.3.y + $0.center.y) }
            // Tables are too near the phone, and the floor below a landing is too far.
            .filter { (0.9 ... 2.2).contains(camera - $0) }
        if let lowest = levels.min(), floor.map({ abs($0 - lowest) > 0.005 }) ?? true { floor = lowest }
    }
}

extension ScanSession: ARSessionDelegate {
    nonisolated func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool { true }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        let refused = (error as? ARError)?.code == .cameraUnauthorized
        Task { @MainActor in
            tracking = .poor(refused ? "Allow the camera for Home Scan in Settings" : "The camera stopped. Go back and open this room again")
        }
    }
}

extension ARSession {
    func currentWorldMap() async throws -> ARWorldMap {
        try await withCheckedThrowingContinuation { done in
            getCurrentWorldMap { map, error in
                if let map { done.resume(returning: map) } else { done.resume(throwing: error ?? ARError(.worldTrackingFailed)) }
            }
        }
    }
}

extension CameraPose {
    init(_ camera: ARCamera) {
        let t = camera.transform
        self.init(arkit: Vector(t.columns.0), Vector(t.columns.1), Vector(t.columns.2), Vector(t.columns.3))
    }
}

extension Vector {
    init(_ column: SIMD4<Float>) { self.init(Double(column.x), Double(column.y), Double(column.z)) }
}

/// Writes pictures one after another, away from the main thread.
final class PhotoWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "photos", qos: .userInitiated)
    private let context = CIContext()
    private var saved: Set<UUID> = []

    func write(_ photo: Photo, picture: CVPixelBuffer, depth: CVPixelBuffer?, in folder: URL) {
        queue.async { [self] in
            do {
                try FileManager.default.createDirectory(at: folder.appendingPathComponent("photos"), withIntermediateDirectories: true)
                try context.writeJPEGRepresentation(
                    of: CIImage(cvPixelBuffer: picture), to: folder.appendingPathComponent(photo.file), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                    options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.88]
                )
                if let depth, let file = photo.depth { try write(depth, to: folder.appendingPathComponent(file)) }
                saved.insert(photo.id)
            } catch {
                // Left out of `saved`, so the scan never lists a photo that is not there.
            }
        }
    }

    /// Waits for the last picture, then says which ones were saved.
    func finish() async -> Set<UUID> {
        await withCheckedContinuation { done in
            queue.async { [self] in
                done.resume(returning: saved)
                saved = []
            }
        }
    }

    private func write(_ depth: CVPixelBuffer, to file: URL) throws {
        CVPixelBufferLockBaseAddress(depth, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depth, .readOnly) }
        let width = CVPixelBufferGetWidth(depth), height = CVPixelBufferGetHeight(depth)
        guard CVPixelBufferGetPixelFormatType(depth) == kCVPixelFormatType_DepthFloat32, let base = CVPixelBufferGetBaseAddress(depth) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var millimetres = [UInt16](repeating: 0, count: width * height)
        for y in 0 ..< height {
            let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(depth)).assumingMemoryBound(to: Float32.self)
            for x in 0 ..< width where row[x].isFinite { millimetres[y * width + x] = UInt16(min(max(row[x] * 1000, 0), 65535)) }
        }
        let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue).union(.byteOrder16Little)
        guard let provider = CGDataProvider(data: millimetres.withUnsafeBytes { Data($0) } as CFData),
              let image = CGImage(
                  width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 16, bytesPerRow: width * 2, space: CGColorSpace(name: CGColorSpace.linearGray)!,
                  bitmapInfo: layout, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let out = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(out, image, nil)
        guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
    }
}

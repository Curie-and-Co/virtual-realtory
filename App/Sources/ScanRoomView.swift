import ARKit
import ScanKit
import SwiftUI

/// Scans one room, then shows what came out before it is kept.
struct ScanRoomView: View {
    @ObservedObject var session: ScanSession
    let home: HomeScan
    let room: Room

    @EnvironmentObject private var store: HomeStore
    @Environment(\.dismiss) private var dismiss
    @State private var result: (shape: RoomShape, photos: [Photo])?
    @State private var located = false
    @State private var saving = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !ARWorldTrackingConfiguration.isSupported {
                ContentUnavailableView("Scanning needs a newer phone", systemImage: "iphone.slash", description: Text("This phone cannot measure rooms with its camera."))
            } else if let result {
                review(result.shape, result.photos)
            } else if located {
                capture
                if case let .poor(advice) = session.tracking { banner(advice) }
                if session.tracking == .finding { finding }
            } else {
                finding
            }
            if result == nil {
                Button("Close", systemImage: "xmark") {
                    session.discardPhotos()
                    dismiss()
                }
                .labelStyle(.iconOnly)
                .font(.headline)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
                .padding()
            }
        }
        .statusBarHidden(result == nil)
        .interactiveDismissDisabled()
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            let folder = store.folder(of: home.id)
            // Without a scanned room there is nothing to line up with, so an old map would only get in the way.
            session.start(in: folder, map: home.rooms.contains { $0.shape != nil } ? home.worldMap : nil)
            if session.tracking == .good { located = true }
        }
        .onChange(of: session.tracking) { _, state in
            if state == .good { located = true }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private var capture: some View {
        #if targetEnvironment(simulator)
        CornerScanView(session: session, room: room, done: finish)
        #else
        if ScanSession.hasLidar {
            LidarScanView(session: session, room: room, folder: store.folder(of: home.id), done: finish)
        } else {
            CornerScanView(session: session, room: room, done: finish)
        }
        #endif
    }

    /// Waiting for the phone to know where it is.
    private var finding: some View {
        let known = home.rooms.last { $0.shape != nil }
        let returning = session.tracking == .finding && known != nil
        return ContentUnavailableView {
            Label(returning ? "Go back to the \(known!.name.lowercased())" : "Look around slowly", systemImage: "iphone.gen3.radiowaves.left.and.right")
        } description: {
            if case let .poor(advice) = session.tracking {
                Text(advice)
            } else {
                Text(returning ? "PlanPoint your phone where you scanned before, so the next room lines up with it." : "Your phone is finding its place. This takes a few seconds.")
            }
        }
        .background(.background)
    }

    private func banner(_ advice: String) -> some View {
        Text(advice)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .frame(maxWidth: .infinity)
            .padding(.top, 70)
    }

    private func review(_ shape: RoomShape, _ photos: [Photo]) -> some View {
        let missing = shape.wallsWithoutPhoto(photos)
        return NavigationStack {
            VStack(spacing: 16) {
                PlanView(rooms: [Room(name: room.name, kind: room.kind, shape: shape)], marked: missing)
                Text(shape.sizeText).font(.title2.weight(.semibold))
                Text("\(photos.count) photos · \(shape.openings.count) doors and windows").foregroundStyle(.secondary)
                if !missing.isEmpty {
                    Label("The orange walls have no clear photo, so we would have to guess how they look.", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
                Button(saving ? "Saving…" : "Keep this scan") { keep(shape, photos) }
                    .buttonStyle(.main)
                    .disabled(saving)
                Button("Scan again") {
                    remove(photos)
                    result = nil
                }
                .frame(minHeight: 44)
                .disabled(saving)
            }
            .padding()
            .navigationTitle(room.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func finish(_ shape: RoomShape) {
        Task { result = (shape, await session.endPhotos()) }
    }

    private func keep(_ shape: RoomShape, _ photos: [Photo]) {
        saving = true
        Task {
            let map = await session.saveMap()
            store.change(home.id) { home in
                home.finish(room.id, shape: shape, photos: photos)
                home.device = .current
                if let map { home.worldMap = map }
            }
            dismiss()
        }
    }

    private func remove(_ photos: [Photo]) {
        let folder = store.folder(of: home.id)
        for file in photos.flatMap({ [$0.file, $0.depth] }).compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }
}

extension Device {
    static var current: Device {
        var info = utsname()
        uname(&info)
        let model = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return Device(model: model, system: "iOS \(UIDevice.current.systemVersion)", lidar: ScanSession.hasLidar)
    }
}

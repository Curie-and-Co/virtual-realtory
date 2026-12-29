import ARKit
import ScanKit
import SwiftUI

/// Scans one room: walk there, scan it, then see what came out before it is kept.
struct ScanRoomView: View {
    @ObservedObject var session: ScanSession
    let home: HomeScan
    let room: Room
    let close: () -> Void

    @EnvironmentObject private var store: HomeStore
    @State private var scanning = false
    @State private var result: (shape: RoomShape, photos: [Photo])?
    /// Why the result may not line up with the other rooms.
    @State private var doubt: String?
    /// The room the phone thinks it is still in.
    @State private var stuckIn: Room?
    @State private var saving = false
    /// What kind of room this is, guessed from the scan until someone corrects it.
    @State private var kind = RoomKind.other

    /// Rooms join the home when their scan is kept, so a new one has no name yet.
    private var isNew: Bool { !home.rooms.contains { $0.id == room.id } }
    private var name: String { isNew ? home.freeName(for: kind) : room.name }
    /// Rooms that this one has to line up with.
    private var others: [Room] { home.rooms.filter { $0.shape != nil && $0.id != room.id } }
    private var mustFind: Bool { session.tracking == .finding || (session.lost && !others.isEmpty && session.canFindAgain) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !ARWorldTrackingConfiguration.isSupported {
                ContentUnavailableView("Scanning needs a newer phone", systemImage: "iphone.slash", description: Text("This phone cannot measure rooms with its camera."))
                    .background(.background)
            } else if let result {
                review(result.shape, result.photos)
            } else if scanning {
                capture
                if case let .poor(advice) = session.tracking { banner(advice) }
                if session.tracking == .finding { finding }
            } else if mustFind {
                finding
            } else {
                walking
            }
            if result == nil {
                Button("Close", systemImage: "xmark") {
                    session.discardPhotos()
                    close()
                }
                .labelStyle(.iconOnly)
                .font(.headline)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
                .padding()
            }
        }
        .statusBarHidden(result == nil)
        .onAppear {
            guard ARWorldTrackingConfiguration.isSupported else { return }
            // Without another room there is nothing to line up with, so an old map would only get in the way.
            session.start(in: store.folder(of: home.id), map: others.isEmpty ? nil : home.worldMap)
            findIfLost()
        }
        .onChange(of: session.lost) { findIfLost() }
        .alert("Your phone thinks it is still in the \(stuckIn?.name.lowercased() ?? "last room")", isPresented: .constant(stuckIn != nil)) {
            Button("Line it up") {
                stuckIn = nil
                session.findAgain()
            }
            Button("Scan here anyway") {
                stuckIn = nil
                begin()
            }
        } message: {
            Text("It lost its place on the way. If you scan now, this room will land on top of that one.")
        }
    }

    // MARK: Before scanning

    private var walking: some View {
        ZStack(alignment: .bottom) {
            CameraPreview(ar: session.ar).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("\(others.isEmpty ? "Go" : "Walk") to the \(isNew ? others.isEmpty ? "first room" : "next room" : room.name.lowercased())").font(.title2.weight(.semibold))
                if !others.isEmpty { tip("iphone.gen3", "Hold the phone up all the way there, so it can see where you go.") }
                tip("figure.walk", "Step right inside before you start.")
                tip("door.left.hand.closed", "Shut the doors to other rooms, so they stay out of this scan.")
                tip("checkmark.circle", "Stay in the room until you tap Finish room.")
                if case let .poor(advice) = session.tracking {
                    Label(advice, systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                }
                Button(session.tracking == .starting ? "Finding your place…" : "I'm inside, start scanning", action: start)
                    .buttonStyle(.main)
                    .disabled(session.tracking != .good)
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .padding()
        }
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: icon).foregroundStyle(Color.accentColor) }
            .font(.subheadline)
    }

    /// Shown while the phone looks for a room it knows.
    private var finding: some View {
        let known = (others.last ?? room).name.lowercased()
        return ZStack(alignment: .bottom) {
            CameraPreview(ar: session.ar).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 10) {
                Text("Go back to the \(known)").font(.title2.weight(.semibold))
                Text("Your phone lost its place. Point it slowly around the \(known) until this message goes away. Then walk to the next room with the phone held up.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if case let .poor(advice) = session.tracking { Text(advice).font(.subheadline.weight(.semibold)) }
                ProgressView().frame(maxWidth: .infinity)
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .padding()
        }
    }

    private func findIfLost() {
        if session.lost, !scanning, result == nil, !others.isEmpty, session.canFindAgain { session.findAgain() }
    }

    private func start() {
        if others.isEmpty { session.trustPlace() }
        if session.canFindAgain, let place = session.place, let around = home.room(around: place, except: room.id) {
            stuckIn = around
        } else {
            begin()
        }
    }

    private func begin() {
        doubt = nil
        scanning = true
    }

    // MARK: Scanning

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

    private func banner(_ advice: String) -> some View {
        Text(advice)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .frame(maxWidth: .infinity)
            .padding(.top, 70)
    }

    // MARK: Afterwards

    private func review(_ shape: RoomShape, _ photos: [Photo]) -> some View {
        let missing = shape.wallsWithoutPhoto(photos)
        return VStack(spacing: 16) {
            Text(name).font(.headline)
            if isNew {
                HStack {
                    Text("What room is this?")
                    Picker("What room is this?", selection: $kind) {
                        ForEach(RoomKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
            PlanView(rooms: [Room(name: name, kind: kind, shape: shape)], marked: missing)
            Text(shape.sizeText).font(.title2.weight(.semibold))
            Text("\(photos.count) photos · \(shape.openings.count) doors and windows").foregroundStyle(.secondary)
            if let doubt {
                warning(doubt)
            } else if !missing.isEmpty {
                warning("The orange walls have no clear photo, so we would have to guess how they look.")
            }
            if doubt == nil {
                Button(saving ? "Saving…" : "Keep this scan") { keep(shape, photos) }.buttonStyle(.main).disabled(saving)
                Button("Scan again") { again(photos) }.frame(minHeight: 44).disabled(saving)
            } else {
                Button("Line up and scan again") { again(photos) }.buttonStyle(.main).disabled(saving)
                Button("Keep it anyway") { keep(shape, photos) }.frame(minHeight: 44).disabled(saving)
            }
        }
        .padding()
        .background(.background)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.orange)
    }

    private func finish(_ shape: RoomShape) {
        kind = shape.guess
        if let under = home.room(under: shape, except: room.id) {
            doubt = "This room landed on top of the \(under.name.lowercased()). The phone lost its place on the way here."
        } else if session.lost, !others.isEmpty {
            doubt = "The phone lost its place during this scan, so the room may not line up with the others."
        }
        Task {
            // Straight away, while the phone still knows where it is. A room that landed wrong is no place to line up with.
            if doubt == nil { await session.remember() }
            result = (shape, await session.endPhotos())
            scanning = false
        }
    }

    private func again(_ photos: [Photo]) {
        let folder = store.folder(of: home.id)
        for file in photos.flatMap({ [$0.file, $0.depth] }).compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
        let find = doubt != nil && session.canFindAgain
        doubt = nil
        result = nil
        if find { session.findAgain() }
    }

    private func keep(_ shape: RoomShape, _ photos: [Photo]) {
        saving = true
        let map = session.saveMap()
        let new = isNew ? Room(id: room.id, name: name, kind: kind) : nil
        store.change(home.id) { home in
            if let new { home.rooms.append(new) }
            home.finish(room.id, shape: shape, photos: photos)
            home.device = .current
            if let map { home.worldMap = map }
        }
        close()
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

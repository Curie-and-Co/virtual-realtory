import ARKit
import ScanKit
import SwiftUI

/// One home: its plan so far, every room that has to be scanned, and sending it when none are left.
struct HomeView: View {
    let id: UUID

    @EnvironmentObject private var store: HomeStore
    @StateObject private var session = ScanSession()
    @State private var scanning: Room?
    @State private var chosen: Room?
    /// Waits for the room's sheet to close, since two screens cannot open at once.
    @State private var next: Room?
    @State private var archive: URL?
    @State private var packing = false
    @State private var failed = false
    @State private var adding = false

    var body: some View {
        if let home = store.home(id) {
            ZStack {
                #if !targetEnvironment(simulator)
                // Behind everything from the first scan on. See RoomScanner.
                if session.running, ScanSession.hasLidar { ScannerLayer(session: session).ignoresSafeArea() }
                #endif
                overview(home)
                    .opacity(scanning == nil ? 1 : 0)
                    .allowsHitTesting(scanning == nil)
                    .accessibilityHidden(scanning != nil)
                // Not a full-screen cover, which would take the scanner's view off the screen.
                if let room = scanning {
                    ScanRoomView(session: session, home: home, room: room) { scanning = nil }.id(room.id)
                }
            }
            .navigationTitle(home.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(scanning == nil ? .visible : .hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(scanning != nil)
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }

    private func overview(_ home: HomeScan) -> some View {
        List {
            if home.rooms.contains(where: { $0.shape != nil }) { plans(home) }
            Section {
                ForEach(home.rooms) { room in
                    Button { chosen = room } label: { RoomRow(room: room, photos: home.photos(of: room.id)) }
                        .foregroundStyle(.primary)
                }
                Button("Add a room", systemImage: "plus") { adding = true }
            } header: {
                Text("Rooms")
            } footer: {
                if !home.waiting.isEmpty, home.rooms.contains(where: { $0.shape != nil }) {
                    Text("Tap the next room before you leave this one, and hold the phone up as you walk there. That is how the rooms line up.")
                } else if !home.isComplete {
                    Text("Scan every room, or leave its door closed, before you send the scan.")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { actions(home).padding().background(.bar) }
        .sheet(item: $chosen, onDismiss: {
            scanning = next
            next = nil
        }) { room in
            RoomSheet(home: id, room: room) { next = $0 }
        }
        .sheet(isPresented: Binding(get: { archive != nil }, set: { if !$0 { archive = nil } })) {
            if let archive { ShareSheet(file: archive) }
        }
        .confirmationDialog("Which room?", isPresented: $adding, titleVisibility: .visible) {
            ForEach(RoomKind.allCases, id: \.self) { kind in
                Button(kind.title) { add(kind) }
            }
        }
        .alert("The scan could not be packed", isPresented: $failed) {} message: { Text("Check that your phone has free space, then try again.") }
    }

    @ViewBuilder private func plans(_ home: HomeScan) -> some View {
        let stories = Dictionary(grouping: home.rooms.filter { $0.shape != nil }) { $0.shape!.story }
        ForEach(stories.keys.sorted(), id: \.self) { story in
            Section {
                PlanView(rooms: stories[story]!).frame(height: 240)
            } header: {
                Text(stories.count > 1 ? "Floor \(story + 1)" : "Floor plan")
            } footer: {
                if let wrong = home.overlaps.first(where: { $0.room.shape?.story == story }) {
                    Label("The \(wrong.room.name.lowercased()) lies on top of the \(wrong.under.name.lowercased()). Scan it again to line it up.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    @ViewBuilder private func actions(_ home: HomeScan) -> some View {
        if let next = home.waiting.first {
            Button("Scan \(next.name.prefix(1).lowercased() + next.name.dropFirst())") { scanning = next }
                .buttonStyle(.main)
        } else {
            Button(packing ? "Packing…" : "Send scan") { send(home) }
                .buttonStyle(.main)
                .disabled(packing || !home.isComplete)
        }
    }

    private func add(_ kind: RoomKind) {
        store.change(id) { home in
            let count = home.rooms.filter { $0.kind == kind }.count
            home.rooms.append(Room(name: count > 0 ? "\(kind.title) \(count + 1)" : kind.title, kind: kind))
        }
    }

    private func send(_ home: HomeScan) {
        packing = true
        Task {
            do { archive = try await store.archive(home) } catch { failed = true }
            packing = false
        }
    }
}

private struct RoomRow: View {
    let room: Room
    let photos: [Photo]

    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundStyle(room.status == .waiting ? Color.secondary : .accentColor)
                .imageScale(.large)
            VStack(alignment: .leading, spacing: 2) {
                Text(room.name)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch room.status {
        case .waiting: "circle"
        case .scanned: "checkmark.circle.fill"
        case .closed: "door.left.hand.closed"
        }
    }

    private var detail: String {
        switch room.status {
        case .waiting: "Not scanned yet"
        case .closed: "Door stays closed"
        case .scanned: "\(room.shape?.sizeText ?? "")\(photos.isEmpty ? "" : " · \(photos.count) photos")"
        }
    }
}

/// What can be done with one room.
private struct RoomSheet: View {
    let home: UUID
    let room: Room
    let scan: (Room) -> Void

    @EnvironmentObject private var store: HomeStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                if let shape = room.shape {
                    Section {
                        PlanView(rooms: [room]).frame(height: 200)
                        LabeledContent("Size", value: shape.sizeText)
                        LabeledContent("Doors and windows", value: "\(shape.openings.count)")
                    }
                }
                Section {
                    Button(room.shape == nil ? "Scan this room" : "Scan again", systemImage: "viewfinder") {
                        scan(room)
                        dismiss()
                    }
                    if room.status != .closed {
                        Button("Leave the door closed", systemImage: "door.left.hand.closed") { finish { $0.reset(room.id, to: .closed) } }
                    }
                    Button("Remove from the list", systemImage: "trash", role: .destructive) {
                        finish { home in
                            home.reset(room.id, to: .waiting)
                            home.rooms.removeAll { $0.id == room.id }
                        }
                    }
                } footer: {
                    Text("With the door closed, buyers see the room's name but cannot walk in.")
                }
                Section("Name") { TextField("Name", text: $name) }
            }
            .navigationTitle(room.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents(room.shape == nil ? [.medium, .large] : [.large])
        .onAppear { name = room.name }
        .onDisappear {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed != room.name else { return }
            store.change(home) { home in
                if let index = home.rooms.firstIndex(where: { $0.id == room.id }) { home.rooms[index].name = trimmed }
            }
        }
    }

    private func finish(_ edit: (inout HomeScan) -> Void) {
        store.change(home, edit)
        dismiss()
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let file: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [file], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

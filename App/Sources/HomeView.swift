import ARKit
import ScanKit
import SwiftUI

/// One home: its plan so far, the rooms in it, and sending it once every door is accounted for.
struct HomeView: View {
    let id: UUID
    /// Opens the scanner right away, for a home that was just made.
    var startsScanning = false

    @EnvironmentObject private var store: HomeStore
    @State private var started = false
    @StateObject private var session = ScanSession()
    @State private var scanning: Room?
    @State private var chosen: Room?
    /// Waits for the room's sheet to close, since two screens cannot open at once.
    @State private var next: Room?
    @State private var archive: URL?
    @State private var packing = false
    @State private var failed = false
    @State private var checking = false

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
            .onAppear {
                if startsScanning, !started, home.rooms.isEmpty { scanning = .new }
                started = true
            }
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
                if home.rooms.isEmpty { Text("No rooms yet").foregroundStyle(.secondary) }
            } header: {
                Text("Rooms")
            } footer: {
                if home.rooms.isEmpty {
                    Text("Start in any room, then go from one to the next.")
                } else if !home.isComplete {
                    Text("Start the next room before you leave this one, and hold the phone up as you walk there. That is how the rooms line up.")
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
        .sheet(isPresented: $checking, onDismiss: {
            scanning = next
            next = nil
        }) { DoorCheck(home: id) { next = .new } }
        .sheet(isPresented: Binding(get: { archive != nil }, set: { if !$0 { archive = nil } })) {
            if let archive { ShareSheet(file: archive) }
        }
        .alert("The scan could not be packed", isPresented: $failed) {} message: { Text("Check that your phone has free space, then try again.") }
    }

    @ViewBuilder private func plans(_ home: HomeScan) -> some View {
        let stories = Dictionary(grouping: home.rooms.filter { $0.shape != nil }) { $0.shape!.story }
        ForEach(stories.keys.sorted(), id: \.self) { story in
            Section {
                PlanView(rooms: stories[story]!) { chosen = $0 }.frame(height: 240).accessibilityIdentifier("Floor plan")
            } header: {
                Text(stories.count > 1 ? "Floor \(story + 1)" : "Floor plan")
            } footer: {
                if let wrong = home.overlaps.first(where: { $0.room.shape?.story == story }) {
                    Label("The \(wrong.room.name.lowercased()) lies on top of the \(wrong.under.name.lowercased()). Scan it again to line it up.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else {
                    Text("Tap a room to name it.")
                }
            }
        }
    }

    @ViewBuilder private func actions(_ home: HomeScan) -> some View {
        if let next = home.waiting.first {
            Button("Scan \(next.name.prefix(1).lowercased() + next.name.dropFirst())") { scanning = next }
                .buttonStyle(.main)
        } else if home.isComplete {
            VStack(spacing: 8) {
                Button(packing ? "Packing…" : "Send scan") { send(home) }.buttonStyle(.main)
                Button("Scan another room") { scanning = .new }.frame(minHeight: 44)
            }
            .disabled(packing)
        } else if home.rooms.contains(where: { $0.shape != nil }) {
            VStack(spacing: 8) {
                Button("Scan the next room") { scanning = .new }.buttonStyle(.main)
                Button("That was every room") { checking = true }.frame(minHeight: 44)
            }
        } else {
            Button("Scan the first room") { scanning = .new }.buttonStyle(.main)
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

private extension Room {
    /// A room that is only added to the home once its scan is kept.
    static var new: Room { Room(name: "Room", kind: .other) }
}

/// Goes through the doors that lead to no scanned room, which is how a forgotten room shows.
private struct DoorCheck: View {
    let home: UUID
    let scan: () -> Void

    @EnvironmentObject private var store: HomeStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            if let scan = store.home(home), let door = scan.uncheckedDoors.first { ask(about: door, in: scan) }
        }
        .onChange(of: store.home(home)?.uncheckedDoors.isEmpty) { _, done in
            if done == true { dismiss() }
        }
    }

    private func ask(about door: Door, in home: HomeScan) -> some View {
        let left = home.uncheckedDoors.count
        return VStack(spacing: 16) {
            PlanView(rooms: home.rooms.filter { $0.shape != nil && $0.shape?.story == door.room.shape?.story }, door: door.id)
            Text("Is there a room behind this door?").font(.title2.weight(.semibold))
            Text("The orange door in the \(door.room.name.lowercased()) leads to nothing you scanned. Leave it closed if it goes outside, or if buyers don't need to see what is behind it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Scan it") {
                scan()
                dismiss()
            }
            .buttonStyle(.main)
            Button("Leave it closed") { store.change(self.home) { $0.leave(door.id, closed: true) } }.frame(minHeight: 44)
        }
        .multilineTextAlignment(.center)
        .padding()
        .navigationTitle(left == 1 ? "Last door" : "\(left) doors to check")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } } }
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
    @State private var name: String
    @State private var kind: RoomKind

    init(home: UUID, room: Room, scan: @escaping (Room) -> Void) {
        self.home = home
        self.room = room
        self.scan = scan
        _name = State(initialValue: room.name)
        _kind = State(initialValue: room.kind)
    }

    private var closedDoors: [Door] {
        store.home(home)?.doorsToNowhere.filter { $0.room.id == room.id && $0.opening.closed == true } ?? []
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Room type", selection: $kind) {
                        ForEach(RoomKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    TextField("Name", text: $name).accessibilityLabel("Name")
                }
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
                    if !closedDoors.isEmpty {
                        Button("Check its closed doors again", systemImage: "door.left.hand.open") {
                            finish { home in closedDoors.forEach { home.leave($0.id, closed: false) } }
                        }
                    }
                    if room.status == .waiting {
                        Button("Leave the door closed", systemImage: "door.left.hand.closed") { finish { $0.reset(room.id, to: .closed) } }
                    }
                    Button("Remove this room", systemImage: "trash", role: .destructive) {
                        finish { home in
                            home.reset(room.id, to: .waiting)
                            home.rooms.removeAll { $0.id == room.id }
                        }
                    }
                } footer: {
                    if room.status == .waiting { Text("With the door closed, buyers see the room's name but cannot walk in.") }
                }
            }
            .navigationTitle(saved?.name ?? room.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents(room.shape == nil ? [.medium, .large] : [.large])
        .onChange(of: kind) {
            // A name someone typed first is kept, because it no longer matches the old type.
            saveName()
            store.change(home) { $0.label(room.id, as: kind) }
            name = saved?.name ?? name
        }
        .onDisappear(perform: saveName)
    }

    private var saved: Room? { store.home(home)?.rooms.first { $0.id == room.id } }

    private func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard let saved, !trimmed.isEmpty, trimmed != saved.name else { return }
        store.change(home) { home in
            if let index = home.rooms.firstIndex(where: { $0.id == room.id }) { home.rooms[index].name = trimmed }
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

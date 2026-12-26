import ScanKit
import SwiftUI

struct HomesView: View {
    @EnvironmentObject private var store: HomeStore
    @State private var path: [UUID] = []
    @State private var adding = false
    @State private var deleting: HomeScan?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(store.homes) { home in
                    NavigationLink(value: home.id) { HomeRow(home: home) }
                        .swipeActions { Button("Delete", systemImage: "trash") { deleting = home }.tint(.red) }
                }
            }
            .overlay {
                if store.homes.isEmpty {
                    ContentUnavailableView {
                        Label("Scan your first home", systemImage: "viewfinder")
                    } description: {
                        Text("Walk through each room with your phone. We turn the scan into a 3D tour buyers can explore.")
                    } actions: {
                        Button("New home") { adding = true }
                            .buttonStyle(.main)
                            .frame(maxWidth: 280)
                    }
                }
            }
            .navigationTitle("Homes")
            .toolbar {
                if !store.homes.isEmpty {
                    Button("New home", systemImage: "plus") { adding = true }
                }
            }
            .navigationDestination(for: UUID.self) { HomeView(id: $0) }
            .sheet(isPresented: $adding) {
                NewHomeView { home in
                    store.save(home)
                    path = [home.id]
                }
            }
            .confirmationDialog("Delete this scan and its photos?", isPresented: .constant(deleting != nil), titleVisibility: .visible, presenting: deleting) { home in
                Button("Delete \(home.name)", role: .destructive) {
                    store.delete(home)
                    deleting = nil
                }
                Button("Cancel", role: .cancel) { deleting = nil }
            }
            .alert("Not saved", isPresented: .constant(store.problem != nil), presenting: store.problem) { _ in
                Button("OK") { store.problem = nil }
            } message: { Text($0) }
        }
    }
}

private struct HomeRow: View {
    let home: HomeScan

    var body: some View {
        HStack(spacing: 14) {
            PlanView(rooms: home.rooms)
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(home.name).font(.headline)
                Text(home.isComplete ? "Ready to send" : "\(home.rooms.count - home.waiting.count) of \(home.rooms.count) rooms done")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Names the home and lists its rooms before scanning starts, so a missing one shows up while someone is still there.
struct NewHomeView: View {
    let create: (HomeScan) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var counts: [RoomKind: Int] = [.living: 1, .kitchen: 1, .bedroom: 1, .bathroom: 1, .hall: 1]

    var body: some View {
        NavigationStack {
            Form {
                Section("Address or name") {
                    TextField("12 Oak Street", text: $name)
                        .textContentType(.fullStreetAddress)
                }
                Section {
                    ForEach(RoomKind.allCases, id: \.self) { kind in
                        Stepper(value: Binding(get: { counts[kind] ?? 0 }, set: { counts[kind] = $0 }), in: 0 ... 12) {
                            LabeledContent(kind.title, value: "\(counts[kind] ?? 0)")
                        }
                    }
                } header: {
                    Text("Rooms")
                } footer: {
                    Text("Count every space a buyer would walk into, including closets, laundry and stairs. You can change this later.")
                }
            }
            .navigationTitle("New home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        create(HomeScan(name: name.trimmingCharacters(in: .whitespaces), rooms: roomList(counts)))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || roomList(counts).isEmpty)
                }
            }
        }
    }
}

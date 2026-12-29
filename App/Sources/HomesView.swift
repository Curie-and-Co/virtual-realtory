import ScanKit
import SwiftUI

struct HomesView: View {
    @EnvironmentObject private var store: HomeStore
    @State private var path: [UUID] = []
    @State private var adding = false
    /// The home that was just made, which opens with the scanner.
    @State private var new: UUID?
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
            .navigationDestination(for: UUID.self) { HomeView(id: $0, startsScanning: $0 == new) }
            .sheet(isPresented: $adding) {
                NewHomeView { home in
                    store.save(home)
                    new = home.id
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
                Text(progress)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var progress: String {
        let done = home.rooms.filter { $0.shape != nil }.count
        return home.isComplete ? "Ready to send" : done == 0 ? "Not scanned yet" : "\(done) \(done == 1 ? "room" : "rooms") scanned"
    }
}

/// Names the home, then goes straight to scanning.
struct NewHomeView: View {
    let create: (HomeScan) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("12 Oak Street", text: $name)
                        .textContentType(.fullStreetAddress)
                } header: {
                    Text("Address or name")
                } footer: {
                    Text("Next you scan one room after another. You can name the rooms afterwards.")
                }
            }
            .navigationTitle("New home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start scanning") {
                        create(HomeScan(name: name.trimmingCharacters(in: .whitespaces)))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

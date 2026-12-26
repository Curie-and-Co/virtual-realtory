import SwiftUI

@main
struct HomeScanApp: App {
    @StateObject private var store = HomeStore()

    var body: some Scene {
        WindowGroup {
            HomesView()
                .environmentObject(store)
        }
    }
}

import SwiftUI

@main
struct iPhoneScannerApp: App {
    @StateObject private var sessionManager = ARSessionManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(sessionManager)
        }
    }
}

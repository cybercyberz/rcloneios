import SwiftUI

@main
struct rcloneIosApp: App {
    @StateObject private var rcloneService = RcloneService.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(rcloneService)
                .task {
                    // Initialize connection to rclone server
                    await rcloneService.initialize()
                }
        }
    }
}

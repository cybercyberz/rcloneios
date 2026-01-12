import Foundation
import Combine

@MainActor
class RemotesViewModel: ObservableObject {
    @Published var remotes: [Remote] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var showAddRemote = false

    private let rcloneService = RcloneService.shared
    private var cancellables = Set<AnyCancellable>()

    init() {
        // Observe changes from RcloneService using Combine
        rcloneService.$remotes
            .receive(on: DispatchQueue.main)
            .sink { [weak self] remotes in
                self?.remotes = remotes
            }
            .store(in: &cancellables)
    }

    func loadRemotes() async {
        isLoading = true
        error = nil

        await rcloneService.refreshRemotes()

        if let serviceError = rcloneService.error {
            error = serviceError.localizedDescription
        }

        isLoading = false
    }

    func deleteRemote(_ remote: Remote) async {
        do {
            try await rcloneService.deleteRemote(name: remote.name)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refresh() async {
        await loadRemotes()
    }
}

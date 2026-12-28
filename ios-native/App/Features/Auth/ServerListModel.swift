import Foundation
import SubsTrackerCore

@MainActor
final class ServerListModel: ObservableObject {
    @Published var profiles: [ServerProfile]
    @Published var isLoading: Bool = false
    @Published var pendingRemoval: ServerProfile?
    @Published var isBusy = false

    init(initialProfiles: [ServerProfile] = []) {
        self.profiles = initialProfiles
    }

    func refresh(from coordinator: SessionCoordinator) async {
        if profiles.isEmpty {
            isLoading = true
        }
        profiles = await coordinator.currentProfiles()
        isLoading = false
    }
}

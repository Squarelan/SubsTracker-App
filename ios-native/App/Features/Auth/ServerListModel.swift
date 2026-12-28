import Foundation
import SubsTrackerCore

@MainActor
final class ServerListModel: ObservableObject {
    @Published var profiles: [ServerProfile] = []
    @Published var pendingRemoval: ServerProfile?
    @Published var isBusy = false

    func refresh(from coordinator: SessionCoordinator) async {
        profiles = await coordinator.currentProfiles()
    }
}

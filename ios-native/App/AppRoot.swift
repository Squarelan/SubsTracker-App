import SwiftUI
import SubsTrackerShared

struct AppRoot: View {
    private let identity = AppIdentity.current

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 48))
                    .foregroundStyle(.tint)
                Text("SubsTracker 原生端")
                    .font(.title2.weight(.semibold))
                Text("P0 工程基线已就绪 · 未连接实例")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(identity.bundleIdentifier)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("p0_bundle_id")
            }
            .padding()
            .navigationTitle("SubsTracker")
        }
        .navigationViewStyle(.stack)
    }
}

import SwiftUI

/// Compatibility wrapper using `NavigationStack` on iOS 16+ and `NavigationView` on iOS 15.
/// Never leaks iOS 16-only types into public signatures.
struct LegacyNavigationHost<Content: View, Destination: View>: View {
    @Binding var path: [AppRoute]
    let content: () -> Content
    let destination: (AppRoute) -> Destination

    init(
        path: Binding<[AppRoute]>,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder destination: @escaping (AppRoute) -> Destination
    ) {
        self._path = path
        self.content = content
        self.destination = destination
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack(path: $path) {
                content()
                    .navigationDestination(for: AppRoute.self) { route in
                        destination(route)
                    }
            }
        } else {
            NavigationView {
                ZStack {
                    content()
                    if let last = path.last {
                        NavigationLink(
                            destination: destination(last),
                            isActive: Binding(
                                get: { !path.isEmpty },
                                set: { active in if !active { path = [] } }
                            ),
                            label: { EmptyView() }
                        )
                        .hidden()
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
    }
}

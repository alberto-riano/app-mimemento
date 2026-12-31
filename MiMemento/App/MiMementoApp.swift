import SwiftData
import SwiftUI

@main
struct MiMementoApp: App {
    init() {
        // Las portadas se descargan con AsyncImage: una caché mayor evita volver a bajarlas al hacer scroll.
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.locale, Format.locale)
        }
        .modelContainer(AppDatabase.shared)
    }
}

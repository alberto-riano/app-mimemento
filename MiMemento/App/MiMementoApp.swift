import CloudKit
import SwiftData
import SwiftUI

@main
struct MiMementoApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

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

/// Solo para poner `SceneDelegate`: SwiftUI no avisa de otra forma de que se ha abierto una invitación de iCloud.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Con la app cerrada, la invitación llega aquí y no en `userDidAcceptCloudKitShareWith`.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata { PairStore.shared.receive(metadata) }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        PairStore.shared.receive(metadata)
    }
}

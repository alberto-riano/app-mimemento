import Foundation

/// Clave de TMDB. La escrita en Ajustes manda sobre la que llega en el Info.plist desde Config/Secrets.xcconfig.
enum AppSettings {
    static let tmdbKeyDefaultsKey = "tmdbAPIKey"

    static var userTMDBKey: String {
        get { UserDefaults.standard.string(forKey: tmdbKeyDefaultsKey) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: tmdbKeyDefaultsKey) }
    }

    static var bundledTMDBKey: String {
        let value = (Bundle.main.object(forInfoDictionaryKey: "TMDBAPIKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Sin Secrets.xcconfig la variable queda vacía, o sin sustituir si se usa otro Info.plist.
        if value.isEmpty || value.hasPrefix("$(") || value == "pon_aqui_tu_clave" { return "" }
        return value
    }

    static var tmdbKey: String {
        let user = userTMDBKey
        return user.isEmpty ? bundledTMDBKey : user
    }
}

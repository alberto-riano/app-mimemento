import AuthenticationServices
import CryptoKit
import Foundation
import Observation

/// Tu cuenta, que es opcional: sin ella la app funciona igual y no habla con el servidor.
@MainActor
@Observable
final class AccountStore {
    static let shared: AccountStore = {
        #if DEBUG
        // Para probar contra un servidor en el Mac, sin cuenta de Apple en el simulador.
        let environment = ProcessInfo.processInfo.environment
        if let base = environment["MIMEMENTO_API"].flatMap(URL.init(string:)) {
            let api = HTTPAPI(base: base)
            api.token = environment["MIMEMENTO_TOKEN"]
            return AccountStore(api: api)
        }
        #endif
        return AccountStore(api: HTTPAPI(), storage: .device)
    }()

    private(set) var isSignedIn: Bool
    /// `nil` recién reinstalada la app, hasta hablar con el servidor.
    private(set) var me: Me? {
        didSet { storage?.saveMe(me) }
    }

    @ObservationIgnored let api: API
    @ObservationIgnored private let storage: AccountStorage?
    @ObservationIgnored private var nonce = ""

    init(api: API, storage: AccountStorage? = nil) {
        self.api = api
        self.storage = storage
        if let storage { api.token = storage.loadToken() }
        isSignedIn = api.token != nil
        me = api.token == nil ? nil : storage?.loadMe()
    }

    var name: String { me?.name ?? "" }

    // MARK: Entrar con Apple

    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        nonce = UUID().uuidString + UUID().uuidString
        request.requestedScopes = [.fullName]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// `false` si se ha cancelado.
    func finish(_ result: Result<ASAuthorization, Error>) async throws -> Bool {
        let authorization: ASAuthorization
        do {
            authorization = try result.get()
        } catch let error as ASAuthorizationError where error.code == .canceled {
            return false
        }
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else { throw APIError.appleRejected }
        try await signIn(SignInRequest(
            identityToken: token,
            nonce: nonce,
            authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) },
            name: String((credential.fullName?.givenName ?? "").prefix(40))
        ))
        return true
    }

    func signIn(_ request: SignInRequest) async throws {
        let response = try await api.signIn(request)
        api.token = response.token
        storage?.saveToken(response.token)
        me = response.me
        isSignedIn = true
    }

    // MARK: Cuenta

    @discardableResult
    func refresh() async throws -> Me {
        let new = try await api.me()
        if new != me { me = new }
        return new
    }

    func update(_ new: Me) { me = new }

    func rename(_ name: String) async throws { me = try await api.rename(name) }

    /// Aunque no haya conexión, en este iPhone se sale.
    func signOut() async {
        try? await api.signOut()
        forget()
    }

    func delete() async throws {
        try await api.deleteAccount()
        forget()
    }

    func forget() {
        api.token = nil
        storage?.saveToken(nil)
        me = nil
        isSignedIn = false
    }
}

/// La sesión va en el llavero, que sobrevive a reinstalar la app.
struct AccountStorage {
    static let device = AccountStorage()

    private static let meKey = "account.me"
    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.albertoriano.mimemento.session", kSecAttrAccount: "session"]
    }

    func loadToken() -> String? {
        var result: CFTypeRef?
        let search = query.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func saveToken(_ token: String?) {
        SecItemDelete(query as CFDictionary)
        guard let token else { return }
        let item = query.merging([kSecValueData: Data(token.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]) { $1 }
        SecItemAdd(item as CFDictionary, nil)
    }

    func loadMe() -> Me? {
        UserDefaults.standard.data(forKey: Self.meKey).flatMap { try? JSONDecoder().decode(Me.self, from: $0) }
    }

    func saveMe(_ me: Me?) {
        UserDefaults.standard.set(me.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.meKey)
    }
}

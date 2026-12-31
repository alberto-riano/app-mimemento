import Foundation

/// Tu cuenta, tal como la ve el servidor.
struct Me: Codable, Equatable, Sendable {
    struct Pair: Codable, Equatable, Sendable {
        var id: String
        var role: PairRole
        var partnerName: String
    }

    var id: String
    var name: String
    var pair: Pair?
}

struct SignInRequest: Encodable, Sendable {
    var identityToken: String
    var nonce: String
    var authorizationCode: String?
    var name: String
}

struct SignInResponse: Decodable, Sendable {
    var token: String
    var me: Me
}

/// Lo que se ha cambiado aquí y, desde `cursor`, lo que falta por recibir.
struct SyncRequest: Encodable, Sendable {
    struct Save: Encodable, Sendable {
        var name: String
        var item: String
        var stamp: Int
        /// La última versión que teníamos, o `nil` si es nuevo.
        var version: Int?
    }

    var pair: String
    var cursor: Int
    var saves: [Save] = []
    var deletes: [String] = []
}

struct SyncResponse: Decodable, Sendable {
    struct Saved: Decodable, Sendable {
        var name: String
        var version: Int
    }

    struct Record: Decodable, Sendable {
        var name: String
        var item: String
        var version: Int
    }

    var saved: [Saved] = []
    /// La otra persona lo ha cambiado después.
    var conflicts: [Record] = []
    /// Ya no están: los ha quitado la otra persona.
    var missing: [String] = []
    var changes: [Record] = []
    var deleted: [String] = []
    var cursor: Int
    var more = false
}

/// El servidor de MiMemento. En los tests se cambia por uno de mentira.
@MainActor
protocol API: AnyObject {
    var token: String? { get set }
    func signIn(_ request: SignInRequest) async throws -> SignInResponse
    func signOut() async throws
    func me() async throws -> Me
    func rename(_ name: String) async throws -> Me
    func deleteAccount() async throws
    /// Código para vincular a tu pareja. Mientras valga, siempre es el mismo.
    func invite() async throws -> String
    func cancelInvite() async throws
    /// El nombre de quien invita.
    func inviter(code: String) async throws -> String
    func accept(code: String) async throws -> Me
    func unlink() async throws
    func sync(_ request: SyncRequest) async throws -> SyncResponse
}

enum APIError: LocalizedError, Equatable {
    case offline, signedOut, noPair, noInvitation, ownInvitation, alreadyPaired, appleRejected, tooMany, server

    init(status: Int, code: String?) {
        self = switch code {
        case "signed_out": .signedOut
        case "no_pair": .noPair
        case "no_invitation": .noInvitation
        case "own_invitation": .ownInvitation
        case "already_paired": .alreadyPaired
        case "bad_apple_token": .appleRejected
        default: status == 429 ? .tooMany : .server
        }
    }

    var errorDescription: String? {
        switch self {
        case .offline: "No hay conexión. Prueba cuando vuelvas a tener internet."
        case .signedOut: "Tu sesión ha caducado. Vuelve a entrar en Ajustes > Cuenta y pareja."
        case .noPair: "Ya no estáis vinculados."
        case .noInvitation: "Ese código no existe o ha caducado. Pide otro."
        case .ownInvitation: "Es tu propia invitación: tiene que abrirla la otra persona."
        case .alreadyPaired: "Uno de los dos ya está vinculado con otra persona."
        case .appleRejected: "Apple no ha confirmado tu cuenta. Prueba otra vez."
        case .tooMany: "Demasiados intentos seguidos. Espera un minuto."
        case .server: "El servidor no responde bien ahora mismo. Prueba en un rato."
        }
    }
}

@MainActor
final class HTTPAPI: API {
    nonisolated static let site = URL(string: "https://mimemento.trackaria.com")!

    var token: String?
    private let base: URL
    private let session: URLSession

    init(base: URL = HTTPAPI.site) {
        self.base = base
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    private struct Empty: Codable {}
    private struct Failure: Decodable { var error: String }
    private struct Name: Encodable { var name: String }
    private struct Code: Decodable { var code: String }
    private struct Inviter: Decodable { var inviter: String }

    func signIn(_ request: SignInRequest) async throws -> SignInResponse { try await send("POST", "v1/auth/apple", request) }
    func signOut() async throws { let _: Empty = try await send("DELETE", "v1/session") }
    func me() async throws -> Me { try await send("GET", "v1/me") }
    func rename(_ name: String) async throws -> Me { try await send("PATCH", "v1/me", Name(name: name)) }
    func deleteAccount() async throws { let _: Empty = try await send("DELETE", "v1/me") }
    func invite() async throws -> String { (try await send("POST", "v1/invites") as Code).code }
    func cancelInvite() async throws { let _: Empty = try await send("DELETE", "v1/invites") }
    func inviter(code: String) async throws -> String { (try await send("GET", "v1/invites/\(code)") as Inviter).inviter }
    func accept(code: String) async throws -> Me { try await send("POST", "v1/invites/\(code)/accept") }
    func unlink() async throws { let _: Empty = try await send("DELETE", "v1/pair") }
    func sync(_ request: SyncRequest) async throws -> SyncResponse { try await send("POST", "v1/pair/sync", request) }

    private func send<Response: Decodable>(_ method: String, _ path: String, _ body: (any Encodable)? = nil) async throws -> Response {
        var request = URLRequest(url: base.appending(path: path))
        request.httpMethod = method
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is URLError {
            throw APIError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw APIError(status: status, code: (try? JSONDecoder().decode(Failure.self, from: data))?.error)
        }
        do { return try JSONDecoder().decode(Response.self, from: data) } catch { throw APIError.server }
    }
}

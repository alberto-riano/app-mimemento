import Foundation

/// Tu cuenta, tal como la ve el servidor.
struct Me: Codable, Equatable, Sendable {
    struct Pair: Codable, Equatable, Sendable {
        var id: String
        var role: PairRole
        var partnerName: String
    }

    /// Lo que ven tus amigos. `nil` si no has creado un @usuario, que es opcional.
    struct Profile: Codable, Equatable, Sendable {
        var username: String
        var sharesBooks: Bool
        var sharesScreen: Bool
        /// La versión de lo que hay en el servidor. `nil` si no hay nada.
        var shelf: String?
        var followers = 0
        /// Solicitudes sin contestar.
        var requests = 0
    }

    var id: String
    var name: String
    var pair: Pair?
    var profile: Profile?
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

struct ProfileRequest: Encodable, Equatable, Sendable {
    var username: String
    var sharesBooks: Bool
    var sharesScreen: Bool
}

/// Alguien con @usuario y lo que hay entre vosotros.
struct Person: Codable, Hashable, Identifiable, Sendable {
    enum Follow: String, Codable, Sendable { case requested, accepted }

    var id: String
    var username: String
    var name: String
    /// Si le sigues.
    var following: Follow?
    /// Si te sigue.
    var follower: Follow?

    var displayName: String { name.isEmpty ? "@\(username)" : name }
}

struct People: Codable, Equatable, Sendable {
    var following: [Person] = []
    var requests: [Person] = []
    var followers: [Person] = []
    var blocked: [Person] = []
}

/// Lo que ha cambiado de lo que enseñas a tus amigos.
struct ShelfRequest: Encodable, Sendable {
    struct Save: Encodable, Sendable {
        var id: String
        var section: String
        var item: String
    }

    /// La versión que teníamos. Con `reset` da igual: se empieza de cero.
    var base: String?
    var reset = false
    var saves: [Save] = []
    var deletes: [String] = []
}

/// Una página de lo que enseña alguien a quien sigues.
struct ShelfPage: Decodable, Sendable {
    var sharesBooks: Bool
    var sharesScreen: Bool
    var items: [String]
    var next: String?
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

    // Amigos
    func saveProfile(_ request: ProfileRequest) async throws -> Me
    func deleteProfile() async throws -> Me
    func search(_ query: String) async throws -> [Person]
    func people() async throws -> People
    func follow(_ id: String) async throws
    /// Dejar de seguir o retirar la solicitud.
    func unfollow(_ id: String) async throws
    func acceptFollower(_ id: String) async throws
    /// Rechazar la solicitud o quitar a quien ya te seguía.
    func removeFollower(_ id: String) async throws
    func block(_ id: String) async throws
    func unblock(_ id: String) async throws
    /// Devuelve la versión nueva.
    func saveShelf(_ request: ShelfRequest) async throws -> String
    func shelf(of id: String, after: String?) async throws -> ShelfPage
}

enum APIError: LocalizedError, Equatable {
    case offline, signedOut, noPair, noInvitation, ownInvitation, alreadyPaired, appleRejected, tooMany, server
    case usernameTaken, badUsername, noPerson, tooManyRequests, staleShelf

    init(status: Int, code: String?) {
        self = switch code {
        case "signed_out": .signedOut
        case "no_pair": .noPair
        case "no_invitation": .noInvitation
        case "own_invitation": .ownInvitation
        case "already_paired": .alreadyPaired
        case "bad_apple_token": .appleRejected
        case "username_taken": .usernameTaken
        case "bad_username": .badUsername
        case "no_person", "no_request": .noPerson
        case "too_many_requests": .tooManyRequests
        case "stale_shelf", "no_followers", "no_profile": .staleShelf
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
        case .usernameTaken: "Ese @usuario ya está cogido. Prueba con otro."
        case .badUsername: "El @usuario tiene que empezar por una letra y llevar de 3 a 20 letras sin tildes, números o guiones bajos."
        case .noPerson: "Ya no está disponible. Actualiza la lista."
        case .tooManyRequests: "Tienes demasiadas solicitudes sin contestar. Espera a que te acepten alguna o retíralas."
        case .staleShelf: "Algo ha cambiado en tu cuenta. Prueba otra vez."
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
    private struct Query: Encodable { var query: String }
    private struct Found: Decodable { var people: [Person] }
    private struct After: Encodable { var after: String }
    private struct Shelf: Decodable { var shelf: String }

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

    func saveProfile(_ request: ProfileRequest) async throws -> Me { try await send("PUT", "v1/profile", request) }
    func deleteProfile() async throws -> Me { try await send("DELETE", "v1/profile") }
    func search(_ query: String) async throws -> [Person] { (try await send("POST", "v1/search", Query(query: query)) as Found).people }
    func people() async throws -> People { try await send("GET", "v1/people") }
    func follow(_ id: String) async throws { let _: Empty = try await send("PUT", "v1/people/\(id)/follow") }
    func unfollow(_ id: String) async throws { let _: Empty = try await send("DELETE", "v1/people/\(id)/follow") }
    func acceptFollower(_ id: String) async throws { let _: Empty = try await send("PUT", "v1/people/\(id)/follower") }
    func removeFollower(_ id: String) async throws { let _: Empty = try await send("DELETE", "v1/people/\(id)/follower") }
    func block(_ id: String) async throws { let _: Empty = try await send("PUT", "v1/people/\(id)/block") }
    func unblock(_ id: String) async throws { let _: Empty = try await send("DELETE", "v1/people/\(id)/block") }
    func saveShelf(_ request: ShelfRequest) async throws -> String { (try await send("POST", "v1/shelf", request) as Shelf).shelf }
    func shelf(of id: String, after: String?) async throws -> ShelfPage {
        try await send("POST", "v1/people/\(id)/shelf", After(after: after ?? ""))
    }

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

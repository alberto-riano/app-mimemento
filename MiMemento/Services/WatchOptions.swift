import Foundation
import Observation

/// Dónde se puede ver una película o una serie en España. Los datos son de JustWatch y llegan a través de TMDB, que exige citar la fuente.
struct WatchOptions: Equatable, Sendable {
    struct Provider: Identifiable, Equatable, Sendable {
        let id: Int
        let name: String
        let logoURL: URL?
    }

    /// Con suscripción, gratis o con anuncios.
    let included: [Provider]
    /// Alquiler o compra.
    let paid: [Provider]
    /// Página de TMDB con los enlaces a cada plataforma.
    let link: URL?

    private struct Response: Decodable {
        struct Country: Decodable {
            let link: String?
            let flatrate: [Item]?
            let free: [Item]?
            let ads: [Item]?
            let rent: [Item]?
            let buy: [Item]?
        }
        struct Item: Decodable {
            let provider_id: Int
            let provider_name: String
            let logo_path: String?
        }
        let results: [String: Country]
    }

    static func parse(_ data: Data, country: String = "ES") throws -> WatchOptions? {
        guard let options = try JSONDecoder().decode(Response.self, from: data).results[country] else { return nil }
        let included = unique([options.flatrate, options.free, options.ads])
        let paid = unique([options.rent, options.buy])
        guard !included.isEmpty || !paid.isEmpty else { return nil }
        return WatchOptions(included: included, paid: paid, link: options.link.flatMap(URL.init(string:)))
    }

    /// Junta las listas sin repetir plataformas ni sus variantes («Netflix Standard with Ads», «HBO Max Amazon Channel»).
    private static func unique(_ lists: [[Response.Item]?]) -> [Provider] {
        var result: [Provider] = []
        for item in lists.compactMap({ $0 }).joined() {
            let name = item.provider_name.trimmingCharacters(in: .whitespaces)
            let isVariant = result.contains { name.hasPrefix($0.name + " ") }
            guard !isVariant, !result.contains(where: { $0.id == item.provider_id }) else { continue }
            result.append(Provider(id: item.provider_id, name: name, logoURL: TMDBClient.imageURL(item.logo_path, size: "w92")))
        }
        return result
    }
}

/// Consulta las plataformas y las recuerda unas horas, porque cambian a menudo.
@MainActor
@Observable
final class WatchGuide {
    static let shared = WatchGuide()

    enum Answer: Equatable {
        case available(WatchOptions)
        case unavailable
        case failed
    }

    private var answers: [String: Answer] = [:]
    @ObservationIgnored private var askedAt: [String: Date] = [:]

    /// Solo las obras que vienen de TMDB se pueden consultar.
    static func key(_ entry: Entry) -> String? {
        guard entry.kind == .movie || entry.kind == .series, entry.externalSource == TMDBClient.source, let id = entry.externalID else { return nil }
        return "\(entry.kindRaw):\(id)"
    }

    func answer(for entry: Entry) -> Answer? { Self.key(entry).flatMap { answers[$0] } }

    func load(_ entry: Entry, now: Date = .now) async {
        guard let key = Self.key(entry), let id = entry.externalID else { return }
        if let last = askedAt[key], now.timeIntervalSince(last) < 6 * 3600 { return }
        askedAt[key] = now
        do {
            let options = try await TMDBClient(apiKey: AppSettings.tmdbKey).watchOptions(kind: entry.kind, id: id)
            answers[key] = options.map(Answer.available) ?? .unavailable
        } catch {
            // Se vuelve a intentar la próxima vez. Si ya había respuesta, se conserva.
            askedAt[key] = nil
            if answers[key] == nil, !Task.isCancelled { answers[key] = .failed }
        }
    }
}

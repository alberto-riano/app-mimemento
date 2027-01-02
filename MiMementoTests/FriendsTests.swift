import Foundation
import SwiftData
import Testing
@testable import MiMemento

private func finished(_ title: String, kind: MediaKind = .book, rating: Int? = 8, creator: String = "Carmen Laforet", id: String? = nil) -> Entry {
    let entry = Entry(kind: kind, title: title, status: .finished, year: 1945, creator: creator, externalSource: id == nil ? nil : "tmdb", externalID: id)
    entry.rating = rating
    entry.review = "Mi reseña secreta"
    return entry
}

/// Alguien con @usuario y un seguidor aceptado.
@MainActor
private struct Sharer {
    let server = FakeServer()
    let container: ModelContainer
    let account: AccountStore
    let friends: FriendsStore

    init(followers: Int = 1, sharesBooks: Bool = true, sharesScreen: Bool = true) async throws {
        container = try AppDatabase.inMemory()
        account = AccountStore(api: server.client())
        friends = FriendsStore(context: container.mainContext, account: account, file: nil)
        try await account.signIn(SignInRequest(identityToken: "a", nonce: "", name: "Alberto"))
        try await friends.saveProfile(ProfileRequest(username: "alberto", sharesBooks: sharesBooks, sharesScreen: sharesScreen))
        server.users["a"]?.profile?.followers = followers
        try await account.refresh()
    }

    func insert(_ entries: Entry...) { entries.forEach { container.mainContext.insert($0) } }

    var shared: [ShelfItem] {
        (server.shelves["a"] ?? [:]).values.compactMap { try? JSONDecoder().decode(ShelfItem.self, from: Data($0.utf8)) }.sorted { $0.title < $1.title }
    }
}

@MainActor
struct FriendsSharingTests {
    @Test func onlyFinishedThingsLeaveTheLibraryAndWithoutTheReview() async throws {
        let sharer = try await Sharer()
        sharer.insert(finished("Nada"), finished("Dune", kind: .movie, rating: nil))
        for status in [WatchStatus.pending, .inProgress, .abandoned] { sharer.insert(Entry(kind: .book, title: status.rawValue, status: status)) }
        await sharer.friends.sync()
        #expect(sharer.shared.map(\.title) == ["Dune", "Nada"])
        #expect(sharer.shared.map(\.rating) == [nil, 8])
        let raw = try #require(sharer.server.shelves["a"]).values.joined()
        #expect(!raw.contains("secreta") && !raw.contains("finishedAt"))
    }

    @Test func nothingIsUploadedWithoutFollowers() async throws {
        let sharer = try await Sharer(followers: 0)
        sharer.insert(finished("Nada"))
        await sharer.friends.sync()
        #expect(sharer.server.shelfRequests.isEmpty)
    }

    @Test func respectsWhatYouChoseToShare() async throws {
        let sharer = try await Sharer(sharesScreen: false)
        sharer.insert(finished("Nada"), finished("Dune", kind: .movie))
        await sharer.friends.sync()
        #expect(sharer.shared.map(\.title) == ["Nada"])
        try await sharer.friends.saveProfile(ProfileRequest(username: "alberto", sharesBooks: false, sharesScreen: true))
        #expect(sharer.shared.map(\.title) == ["Dune"])
    }

    @Test func laterOnlySendsWhatChanged() async throws {
        let sharer = try await Sharer()
        let first = finished("Nada"), second = finished("Patria")
        sharer.insert(first, second)
        await sharer.friends.sync()
        await sharer.friends.sync()
        #expect(sharer.server.shelfRequests.count == 1)

        first.rate(3)
        second.setStatus(.abandoned)
        await sharer.friends.sync()
        let last = try #require(sharer.server.shelfRequests.last)
        #expect(!last.reset && last.saves.map(\.id) == [first.id.uuidString] && last.deletes == [second.id.uuidString])
        #expect(sharer.shared.map(\.rating) == [3])
    }

    @Test func bigLibrariesGoInBatches() async throws {
        let sharer = try await Sharer()
        for number in 0..<250 { sharer.insert(finished("Libro \(number)")) }
        await sharer.friends.sync()
        #expect(sharer.server.shelfRequests.map(\.reset) == [true, false, false])
        #expect(sharer.shared.count == 250)
    }

    @Test func startsOverWhenTheServerHasSomethingElse() async throws {
        let sharer = try await Sharer()
        sharer.insert(finished("Nada"))
        await sharer.friends.sync()
        // Otro iPhone ha subido lo suyo y este aún no lo sabe.
        sharer.server.shelves["a"] = ["otro": "{}"]
        sharer.server.users["a"]?.profile?.shelf = "otra"
        sharer.insert(finished("Patria"))
        await sharer.friends.sync()
        #expect(sharer.server.shelves["a"]?.count == 2)
        #expect(sharer.shared.map(\.title) == ["Nada", "Patria"])
    }
}

@MainActor
struct FriendsReadingTests {
    @Test func putsBothScoresTogetherOnlyForTheSameThing() throws {
        let nada = finished("Nada", rating: 9), dune = finished("Dune", kind: .movie, id: "438631")
        let pending = Entry(kind: .book, title: "Patria", creator: "Fernando Aramburu")
        let matcher = FriendMatcher([nada, dune, pending])
        func match(_ entry: Entry) throws -> Entry? { matcher.entry(for: try #require(ShelfItem(entry))) }
        #expect(try match(finished("NADA", creator: "Laforet, Carmen")) === nada)
        #expect(try match(finished("Nada", creator: "Otra Persona")) == nil)
        #expect(try match(finished("Dune: otro título", kind: .movie, id: "438631")) === dune)
        #expect(try match(finished("Dune", kind: .movie, id: "841")) == nil)
        #expect(try match(finished("Patria", creator: "Fernando Aramburu")) == nil)
    }

    @Test func coversOnlyComeFromTheCatalogs() throws {
        func cover(_ url: String) throws -> URL? {
            let entry = finished("Nada")
            entry.coverURL = URL(string: url)
            return try #require(ShelfItem(entry)).trustedCoverURL
        }
        for good in ["https://image.tmdb.org/t/p/w342/a.jpg", "https://is1-ssl.mzstatic.com/a.jpg", "https://covers.openlibrary.org/b/id/1-L.jpg"] { #expect(try cover(good) != nil) }
        for bad in ["https://espia.example/a.jpg", "http://image.tmdb.org/a.jpg", "https://mzstatic.com.espia.example/a.jpg"] { #expect(try cover(bad) == nil) }
    }

    @Test func bestRatedFirst() throws {
        let shelf = FriendShelf(items: [finished("B", rating: nil), finished("C", rating: 7), finished("A", rating: 9), finished("Peli", kind: .movie)].compactMap(ShelfItem.init))
        #expect(shelf.items(in: .books).map(\.title) == ["A", "C", "B"])
    }

    /// La app que ya está en TestFlight y la nueva hablan con el mismo servidor: sin perfil también se entiende.
    @Test func accountsWithoutAProfileAreUnderstood() throws {
        let me = try JSONDecoder().decode(Me.self, from: Data(#"{"id":"1","name":"Ana","pair":null}"#.utf8))
        #expect(me.profile == nil)
    }

    /// Contra el servidor de verdad, en el Mac. Se lanza con `server/test/app.sh`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MIMEMENTO_E2E"] != nil))
    func realServer() async throws {
        let parts = try #require(ProcessInfo.processInfo.environment["MIMEMENTO_E2E"]).split(separator: "|").map(String.init)
        try #require(parts.count == 5)
        func person(_ token: String, _ username: String) async throws -> (friends: FriendsStore, account: AccountStore, container: ModelContainer) {
            let api = HTTPAPI(base: try #require(URL(string: parts[0])))
            api.token = token
            let container = try AppDatabase.inMemory(), account = AccountStore(api: api)
            let friends = FriendsStore(context: container.mainContext, account: account, file: nil)
            try await friends.saveProfile(ProfileRequest(username: username, sharesBooks: true, sharesScreen: true))
            return (friends, account, container)
        }
        let leo = try await person(parts[3], "leo_lee"), eva = try await person(parts[4], "eva_ve")
        await #expect(throws: APIError.usernameTaken) { try await eva.friends.saveProfile(ProfileRequest(username: "leo_lee", sharesBooks: true, sharesScreen: true)) }
        await #expect(throws: APIError.badUsername) { try await eva.friends.saveProfile(ProfileRequest(username: "ñu", sharesBooks: true, sharesScreen: true)) }
        for number in 0..<620 { leo.container.mainContext.insert(finished("Libro \(number)")) }

        let found = try #require(try await eva.friends.search("@leo").first)
        #expect(found.username == "leo_lee" && found.following == nil)
        try await eva.friends.change { try await $0.follow(found.id) }
        #expect(eva.friends.people?.following.first?.following == .requested)
        await #expect(throws: APIError.noPerson) { try await eva.friends.shelf(of: found) }

        try await leo.friends.refresh()
        #expect(leo.friends.requestCount == 1)
        let asking = try #require(leo.friends.people?.requests.first)
        try await leo.friends.change { try await $0.acceptFollower(asking.id) }
        #expect(leo.friends.requestCount == 0)
        #expect(try await eva.friends.shelf(of: found).items.count == 620)

        try await leo.friends.change { try await $0.block(asking.id) }
        await #expect(throws: APIError.noPerson) { try await eva.friends.shelf(of: found) }
        #expect(try await eva.friends.search("leo").isEmpty)
        try await leo.friends.deleteProfile()
        try await eva.friends.deleteProfile()
        #expect(eva.friends.profile == nil)
    }
}

import Foundation
import SwiftData
import Testing
@testable import MiMemento

/// El servidor, en memoria y con las mismas reglas que `server/src/store.js`.
@MainActor
final class FakeServer {
    struct Row { var item: String; var stamp: Int; var version: Int; var isDeleted = false }

    var users: [String: Me] = [:]
    var invites: [String: String] = [:]
    var rows: [String: Row] = [:]
    var version = 0
    var isDown = false
    /// Lo que enseña cada uno a sus amigos. Quién sigue a quién lo prueban los tests del servidor.
    var shelves: [String: [String: String]] = [:]
    var shelfRequests: [ShelfRequest] = []
    /// Cuántos registros caben en cada respuesta.
    var pageSize = 500

    func partner(of id: String) -> String? {
        guard let pair = users[id]?.pair else { return nil }
        return users.values.first { $0.id != id && $0.pair?.id == pair.id }?.id
    }

    func unlink(_ id: String) {
        if let other = partner(of: id) { users[other]?.pair = nil }
        users[id]?.pair = nil
        rows = [:]
    }

    func client() -> FakeAPI { FakeAPI(self) }
}

@MainActor
final class FakeAPI: API {
    var token: String?
    private let server: FakeServer
    init(_ server: FakeServer) { self.server = server }

    private func user() throws -> Me {
        if server.isDown { throw APIError.offline }
        guard let token, var me = server.users[token] else { throw APIError.signedOut }
        if let other = server.partner(of: me.id) { me.pair?.partnerName = server.users[other]?.name ?? "" }
        return me
    }

    /// El identificador de Apple hace también de cuenta y de sesión.
    func signIn(_ request: SignInRequest) async throws -> SignInResponse {
        let id = request.identityToken
        if server.users[id] == nil { server.users[id] = Me(id: id, name: request.name) }
        token = id
        return SignInResponse(token: id, me: try user())
    }

    func signOut() async throws { _ = try user() }
    func me() async throws -> Me { try user() }

    func rename(_ name: String) async throws -> Me {
        server.users[try user().id]?.name = name
        return try user()
    }

    func deleteAccount() async throws {
        let id = try user().id
        server.unlink(id)
        server.users[id] = nil
    }

    func invite() async throws -> String {
        let code = "ABCDEFG2"
        server.invites[code] = try user().id
        return code
    }

    func cancelInvite() async throws { server.invites = [:] }

    func inviter(code: String) async throws -> String {
        guard let id = server.invites[code] else { throw APIError.noInvitation }
        return server.users[id]?.name ?? ""
    }

    func accept(code: String) async throws -> Me {
        let me = try user()
        guard let id = server.invites.removeValue(forKey: code) else { throw APIError.noInvitation }
        guard id != me.id else { throw APIError.ownInvitation }
        let pair = UUID().uuidString
        server.users[id]?.pair = .init(id: pair, role: .owner, partnerName: "")
        server.users[me.id]?.pair = .init(id: pair, role: .guest, partnerName: "")
        return try user()
    }

    func unlink() async throws { server.unlink(try user().id) }

    func saveProfile(_ request: ProfileRequest) async throws -> Me {
        let id = try user().id
        let old = server.users[id]?.profile
        server.users[id]?.profile = .init(
            username: request.username, sharesBooks: request.sharesBooks, sharesScreen: request.sharesScreen,
            shelf: old?.shelf, followers: old?.followers ?? 0, requests: old?.requests ?? 0
        )
        return try user()
    }

    func deleteProfile() async throws -> Me {
        let id = try user().id
        server.users[id]?.profile = nil
        server.shelves[id] = nil
        return try user()
    }

    func saveShelf(_ request: ShelfRequest) async throws -> String {
        let me = try user()
        guard let profile = me.profile, profile.followers > 0, request.reset || request.base == profile.shelf else { throw APIError.staleShelf }
        server.shelfRequests.append(request)
        var shelf = request.reset ? [:] : server.shelves[me.id] ?? [:]
        for save in request.saves { shelf[save.id] = save.item }
        for id in request.deletes { shelf[id] = nil }
        server.shelves[me.id] = shelf
        let version = UUID().uuidString
        server.users[me.id]?.profile?.shelf = version
        return version
    }

    func shelf(of id: String, after: String?) async throws -> ShelfPage {
        _ = try user()
        return ShelfPage(sharesBooks: true, sharesScreen: true, items: Array((server.shelves[id] ?? [:]).values))
    }

    func search(_ query: String) async throws -> [Person] { [] }
    func people() async throws -> People { People() }
    func follow(_ id: String) async throws {}
    func unfollow(_ id: String) async throws {}
    func acceptFollower(_ id: String) async throws {}
    func removeFollower(_ id: String) async throws {}
    func block(_ id: String) async throws {}
    func unblock(_ id: String) async throws {}

    func sync(_ request: SyncRequest) async throws -> SyncResponse {
        guard try user().pair?.id == request.pair else { throw APIError.noPair }
        var response = SyncResponse(cursor: 0)
        var own: Set<String> = []
        for save in request.saves {
            if let row = server.rows[save.name], !row.isDeleted {
                if row.stamp > save.stamp {
                    response.conflicts.append(.init(name: save.name, item: row.item, version: row.version))
                    continue
                }
            } else if save.version != nil {
                response.missing.append(save.name)
                continue
            }
            server.version += 1
            server.rows[save.name] = .init(item: save.item, stamp: save.stamp, version: server.version)
            response.saved.append(.init(name: save.name, version: server.version))
            own.insert(save.name)
        }
        for name in request.deletes where server.rows[name]?.isDeleted == false {
            server.version += 1
            server.rows[name] = .init(item: "", stamp: 0, version: server.version, isDeleted: true)
            own.insert(name)
        }
        let page = server.rows.filter { $0.value.version > request.cursor }.sorted { $0.value.version < $1.value.version }.prefix(server.pageSize)
        for (name, row) in page where !own.contains(name) {
            if row.isDeleted { response.deleted.append(name) } else { response.changes.append(.init(name: name, item: row.item, version: row.version)) }
        }
        response.more = page.count == server.pageSize
        response.cursor = response.more ? page.last!.value.version : server.version
        return response
    }
}

/// Dos iPhones con su cuenta y ya vinculados. Los cambios viajan con `sync`.
@MainActor
private struct Couple {
    let server = FakeServer()
    let ownerContainer: ModelContainer
    let guestContainer: ModelContainer
    let ownerAccount: AccountStore
    let guestAccount: AccountStore
    let owner: PairStore
    let guest: PairStore

    /// Con `apis`, contra un servidor de verdad.
    init(apis: (API, API)? = nil) async throws {
        ownerContainer = try AppDatabase.inMemory()
        guestContainer = try AppDatabase.inMemory()
        ownerAccount = AccountStore(api: apis?.0 ?? server.client())
        guestAccount = AccountStore(api: apis?.1 ?? server.client())
        if apis == nil {
            try await ownerAccount.signIn(SignInRequest(identityToken: "a", nonce: "", name: "Alberto"))
            try await guestAccount.signIn(SignInRequest(identityToken: "b", nonce: "", name: "Ana"))
        }
        owner = PairStore(context: ownerContainer.mainContext, account: ownerAccount, file: nil)
        guest = PairStore(context: guestContainer.mainContext, account: guestAccount, file: nil)
        UserDefaults.standard.set(true, forKey: PairStore.sharesBooksKey)
        try await guest.accept(try await ownerAccount.api.invite(), sharesBooks: true)
        await sync()
    }

    func sync() async {
        for _ in 0..<2 {
            await owner.refresh()
            await guest.refresh()
        }
    }

    func add(_ entry: Entry, to container: ModelContainer) throws {
        container.mainContext.insert(entry)
        try container.mainContext.save()
        (container === ownerContainer ? owner : guest).publish()
    }

    func library(_ container: ModelContainer) throws -> [Entry] { try container.mainContext.fetch(FetchDescriptor<Entry>()) }
}

private func movie(_ title: String = "Vidas pasadas", id: String? = "666277", status: WatchStatus = .pending) -> Entry {
    Entry(kind: .movie, title: title, status: status, year: 2023, externalSource: id == nil ? nil : "tmdb", externalID: id)
}

private func book(titled title: String = "Nada", _ status: WatchStatus, rating: Int? = nil) -> Entry {
    let entry = Entry(kind: .book, title: title, status: status, creator: "Carmen Laforet", length: 304)
    entry.rating = rating
    return entry
}

private let day = Date(timeIntervalSince1970: 1_790_000_000)

@MainActor
struct PairListTests {
    @Test func bothAddToTheSameListWithoutTouchingTheLibraries() async throws {
        let couple = try await Couple()
        couple.owner.add(movie())
        couple.guest.add(movie("Aftersun", id: "965150"))
        await couple.sync()
        #expect(Set(couple.owner.state!.pendingTitles.map(\.title)) == ["Vidas pasadas", "Aftersun"])
        #expect(Set(couple.guest.state!.pendingTitles.map(\.title)) == ["Vidas pasadas", "Aftersun"])
        #expect(try couple.library(couple.ownerContainer).isEmpty)
        #expect(try couple.library(couple.guestContainer).isEmpty)
    }

    @Test func addingTheSameFilmAtOnceDoesNotRepeatIt() async throws {
        let couple = try await Couple()
        couple.owner.add(movie())
        couple.guest.add(movie())
        await couple.sync()
        #expect(couple.owner.state!.titles.count == 1)
        #expect(couple.guest.state!.titles.count == 1)
    }

    @Test func removingReachesTheOther() async throws {
        let couple = try await Couple()
        couple.owner.add(movie())
        await couple.sync()
        couple.guest.remove(couple.guest.state!.titles[0])
        await couple.sync()
        #expect(couple.owner.state!.titles.isEmpty)
        #expect(couple.guest.state!.pendingDeletes.isEmpty)
    }

    @Test func watchedTogetherGoesToBothLibrariesWithEachRating() async throws {
        let couple = try await Couple()
        try couple.add(movie(), to: couple.guestContainer) // Ella la tenía en pendientes; él no la tenía.
        couple.owner.add(movie())
        await couple.sync()
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 8)
        await couple.sync()

        let his = try couple.library(couple.ownerContainer), hers = try couple.library(couple.guestContainer)
        #expect(his.count == 1 && hers.count == 1)
        #expect(his[0].status == .finished && hers[0].status == .finished)
        #expect(his[0].finishedAt == day && hers[0].finishedAt == day)
        #expect(his[0].rating == 8)
        #expect(hers[0].rating == nil)

        hers[0].rate(6)
        couple.guest.publish()
        await couple.sync()
        let id = couple.owner.state!.watchedTitles[0].id
        #expect(couple.owner.state!.score(of: .guest, titleID: id) == 6)
        #expect(couple.guest.state!.score(of: .owner, titleID: id) == 8)
        #expect(his[0].rating == 8)
    }

    @Test func whatYouHadAlreadySeenStaysTheSame() async throws {
        let couple = try await Couple()
        let old = movie()
        old.setStatus(.finished, on: .distantPast)
        old.rating = 9
        old.review = "Mía"
        try couple.add(old, to: couple.guestContainer)
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 5)
        await couple.sync()
        let hers = try couple.library(couple.guestContainer)
        #expect(hers.count == 1)
        #expect(hers[0].finishedAt == .distantPast)
        #expect(hers[0].rating == 9)
        #expect(hers[0].review == "Mía")
        #expect(couple.owner.state!.score(of: .guest, titleID: couple.owner.state!.titles[0].id) == 9)
    }

    @Test func deletingItFromTheLibraryDoesNotBringItBack() async throws {
        let couple = try await Couple()
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: nil)
        await couple.sync()
        let context = couple.guestContainer.mainContext
        try couple.library(couple.guestContainer).forEach(context.delete)
        try context.save()
        couple.owner.rename("Alber")
        await couple.sync()
        #expect(try couple.library(couple.guestContainer).isEmpty)
    }

    @Test func markingFromTheLibraryAlsoWorks() async throws {
        let couple = try await Couple()
        let entry = movie("Obra propia", id: nil)
        try couple.add(entry, to: couple.ownerContainer)
        couple.owner.markWatched(entry, on: day)
        await couple.sync()
        #expect(entry.status == .finished)
        #expect(try couple.library(couple.ownerContainer).count == 1)
        #expect(try couple.library(couple.guestContainer).map(\.title) == ["Obra propia"])
    }

    @Test func backToPendingAndWatchedAgain() async throws {
        let couple = try await Couple()
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 7)
        await couple.sync()
        couple.guest.markPending(couple.guest.state!.titles[0])
        await couple.sync()
        #expect(couple.owner.state!.pendingTitles.count == 1)
        #expect(couple.owner.state!.appliedWatched.isEmpty)
        #expect(couple.owner.state!.score(of: .owner, titleID: couple.owner.state!.titles[0].id) == nil)
        #expect(try couple.library(couple.ownerContainer).first?.rating == 7)
    }

    @Test func recoveringDoesNotFillTheLibraryAgain() async throws {
        let couple = try await Couple()
        couple.server.pageSize = 2 // Tu nombre y lo visto llegan en tandas distintas.
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 7)
        await couple.sync()
        let container = try AppDatabase.inMemory()
        let account = AccountStore(api: couple.server.client())
        try await account.signIn(SignInRequest(identityToken: "a", nonce: "", name: ""))
        let reinstalled = PairStore(context: container.mainContext, account: account, file: nil)
        await reinstalled.refresh()
        #expect(account.name == "Alberto")
        #expect(reinstalled.state!.sharesBooks)
        #expect(reinstalled.state!.watchedTitles.count == 1)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Entry>()) == 0)

        // A partir de ahí, lo nuevo sí se apunta.
        couple.guest.add(movie("Aftersun", id: "965150"))
        couple.guest.markWatched(couple.guest.state!.pendingTitles[0], on: day, rating: nil)
        await couple.guest.refresh()
        await reinstalled.refresh()
        #expect(try container.mainContext.fetch(FetchDescriptor<Entry>()).map(\.title) == ["Aftersun"])
    }

    /// Quien invitó abre la app cuando la otra persona ya ha marcado algo.
    @Test func whatWasWatchedBeforeYourFirstSyncIsAddedToo() async throws {
        let couple = try await Couple()
        try await couple.guest.unlink()
        await couple.owner.refresh()
        try await couple.guest.accept(try await couple.ownerAccount.api.invite(), sharesBooks: true)
        couple.guest.add(movie())
        couple.guest.markWatched(couple.guest.state!.titles[0], on: day, rating: 8)
        await couple.guest.refresh()
        await couple.owner.refresh()
        #expect(try couple.library(couple.ownerContainer).map(\.title) == ["Vidas pasadas"])
    }
}

@MainActor
struct PairLinkTests {
    @Test func withoutAccountNothingIsAskedOrShown() async throws {
        let server = FakeServer()
        server.isDown = true
        let container = try AppDatabase.inMemory()
        let store = PairStore(context: container.mainContext, account: AccountStore(api: server.client()), file: nil)
        await store.refresh()
        #expect(store.state == nil && store.syncError == nil && store.message == nil)
    }

    @Test func linkingShowsBothNames() async throws {
        let couple = try await Couple()
        #expect(couple.owner.partnerName == "Ana" && couple.guest.partnerName == "Alberto")
        #expect(couple.owner.message?.contains("Ana") == true)
        #expect(couple.guest.message == nil)
        #expect(couple.owner.state!.sharesBooks && couple.guest.state!.sharesBooks)
    }

    @Test func unlinkingClosesItForBothAndKeepsTheLibraries() async throws {
        let couple = try await Couple()
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 8)
        await couple.sync()
        couple.owner.message = nil
        try await couple.guest.unlink()
        await couple.owner.refresh()
        #expect(couple.owner.state == nil && couple.guest.state == nil)
        #expect(couple.owner.message != nil && couple.guest.message == nil)
        #expect(couple.ownerAccount.isSignedIn && couple.guestAccount.isSignedIn)
        #expect(try couple.library(couple.ownerContainer).first?.rating == 8)
        #expect(try couple.library(couple.guestContainer).count == 1)
    }

    @Test func deletingTheAccountKeepsTheLibrary() async throws {
        let couple = try await Couple()
        try couple.add(movie(), to: couple.ownerContainer)
        try await couple.owner.deleteAccount()
        await couple.guest.refresh()
        #expect(!couple.ownerAccount.isSignedIn && couple.owner.state == nil && couple.guest.state == nil)
        #expect(try couple.library(couple.ownerContainer).count == 1)
    }

    @Test func offlineChangesWaitAndArriveLater() async throws {
        let couple = try await Couple()
        couple.server.isDown = true
        couple.owner.add(movie())
        await couple.owner.refresh()
        #expect(couple.owner.syncError != nil)
        #expect(couple.owner.state!.hasChanges)
        couple.server.isDown = false
        await couple.sync()
        #expect(couple.owner.syncError == nil)
        #expect(couple.guest.state!.pendingTitles.count == 1)
    }

    /// Mientras uno está sin conexión, el otro quita la peli que él había cambiado.
    @Test func whatTheOtherRemovedDoesNotComeBack() async throws {
        let couple = try await Couple()
        couple.owner.add(movie())
        await couple.sync()
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: nil)
        couple.owner.markPending(couple.owner.state!.titles[0])
        couple.guest.remove(couple.guest.state!.titles[0])
        await couple.guest.refresh()
        await couple.sync()
        #expect(couple.owner.state!.titles.isEmpty && couple.guest.state!.titles.isEmpty)
        #expect(!couple.owner.state!.hasChanges)
    }

    @Test func aBigLibraryArrivesWhole() async throws {
        let couple = try await Couple()
        couple.server.pageSize = 70
        for number in 1...230 { couple.ownerContainer.mainContext.insert(book(titled: "Libro \(number)", .finished)) }
        try couple.ownerContainer.mainContext.save()
        couple.owner.publish()
        await couple.sync()
        #expect(couple.guest.state!.readings(of: .owner).count == 230)
    }

    @Test func survivesClosingTheApp() async throws {
        let couple = try await Couple()
        couple.owner.add(movie())
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try JSONEncoder().encode(couple.owner.state).write(to: file)
        let reopened = PairStore(context: couple.ownerContainer.mainContext, account: couple.ownerAccount, file: file)
        #expect(reopened.state == couple.owner.state)
        // Lo guardado por la versión de iCloud, que no llegó a salir, no impide abrir.
        try Data(#"{"role":"owner","zoneOwner":"_x","records":{}}"#.utf8).write(to: file)
        #expect(PairStore(context: couple.ownerContainer.mainContext, account: couple.ownerAccount, file: file).state == nil)
    }

    @Test(arguments: [
        "ABCD2345", " abcd-2345 ", "https://mimemento.trackaria.com/i/ABCD2345", "mimemento://i/abcd2345",
    ]) func readsInvitations(_ text: String) {
        #expect(PairInvitation(text)?.code == "ABCD2345")
    }

    @Test(arguments: ["", "ABCD234", "ABCD0345", "https://otra.com/i/ABCD2345", "https://mimemento.trackaria.com/x/ABCD2345", "mimemento://x/ABCD2345"])
    func rejectsOtherThings(_ text: String) {
        #expect(PairInvitation(text) == nil)
    }

    @Test func theSessionIsKeptInTheKeychain() {
        let storage = AccountStorage.device, before = storage.loadToken()
        storage.saveToken("primera")
        storage.saveToken("segunda")
        #expect(storage.loadToken() == "segunda")
        storage.saveToken(nil)
        #expect(storage.loadToken() == nil)
        storage.saveToken(before)
    }

    /// Contra el servidor de verdad, en el Mac. Se lanza con `server/test/app.sh`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MIMEMENTO_E2E"] != nil))
    func realServer() async throws {
        let parts = try #require(ProcessInfo.processInfo.environment["MIMEMENTO_E2E"]).split(separator: "|").map(String.init)
        let base = try #require(URL(string: parts[0]))
        let first = HTTPAPI(base: base), second = HTTPAPI(base: base)
        (first.token, second.token) = (parts[1], parts[2])
        let couple = try await Couple(apis: (first, second))
        #expect(couple.owner.partnerName == "Ana" && couple.guest.partnerName == "Alberto")
        try couple.add(book(.finished, rating: 8), to: couple.ownerContainer)
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 9)
        await couple.sync()
        #expect(couple.owner.syncError == nil && couple.guest.syncError == nil)
        #expect(couple.guest.state!.score(of: .owner, titleID: "tmdb-movie-666277") == 9)
        #expect(couple.guest.state!.readings(of: .owner).map(\.title) == ["Nada"])
        #expect(try couple.library(couple.guestContainer).first?.finishedAt == day)
        couple.guest.remove(couple.guest.state!.titles[0])
        await couple.sync()
        #expect(couple.owner.state!.titles.isEmpty)
        await #expect(throws: APIError.noInvitation) { try await first.inviter(code: "ABCD2345") }
        await #expect(throws: APIError.alreadyPaired) { try await second.invite() }
        #expect(try await couple.ownerAccount.api.rename("Álber").name == "Álber")
        try await couple.guest.unlink()
        await couple.owner.refresh()
        #expect(couple.owner.state == nil)
        try await couple.owner.deleteAccount()
        first.token = parts[1]
        await #expect(throws: APIError.signedOut) { try await first.me() }
    }
}

@MainActor
struct PairBooksTests {
    private func stage(_ couple: Couple, _ container: ModelContainer, _ store: PairStore) throws -> BookComparison.Stage? {
        BookComparison.all(try couple.library(container), store.books).first?.stage
    }

    @Test func ratingsOnlyShowWhenBothHaveFinished() async throws {
        let couple = try await Couple()
        let his = book(.inProgress), hers = book(titled: "NADA", .inProgress)
        his.progress = 120
        try couple.add(his, to: couple.ownerContainer)
        try couple.add(hers, to: couple.guestContainer)
        await couple.sync()
        #expect(try stage(couple, couple.guestContainer, couple.guest) == .bothReading)
        #expect(couple.guest.state!.readings(of: .owner).first?.progress == 120)

        his.rate(9)
        couple.owner.publish()
        await couple.sync()
        #expect(try stage(couple, couple.guestContainer, couple.guest) == .theyFinished)
        let text = try #require(BookComparison.all([hers], couple.guest.books).first?.text(partner: "Alberto"))
        #expect(!text.contains("9"))

        hers.rate(6)
        couple.guest.publish()
        await couple.sync()
        #expect(try stage(couple, couple.guestContainer, couple.guest) == .bothFinished(mine: 6, theirs: 9))
        #expect(try stage(couple, couple.ownerContainer, couple.owner) == .bothFinished(mine: 9, theirs: 6))
    }

    @Test func pendingAndAbandonedBooksAreNotShared() async throws {
        let couple = try await Couple()
        try couple.add(book(titled: "Uno", .pending), to: couple.ownerContainer)
        try couple.add(book(titled: "Dos", .abandoned), to: couple.ownerContainer)
        try couple.add(book(titled: "Tres", .finished), to: couple.ownerContainer)
        await couple.sync()
        #expect(couple.guest.state!.readings(of: .owner).map(\.title) == ["Tres"])
    }

    @Test func turningItOffTakesTheBooksBack() async throws {
        let couple = try await Couple()
        try couple.add(book(.finished, rating: 8), to: couple.ownerContainer)
        await couple.sync()
        #expect(couple.guest.state!.readings(of: .owner).count == 1)
        couple.owner.setSharesBooks(false)
        await couple.sync()
        #expect(couple.guest.state!.readings(of: .owner).isEmpty)
        #expect(couple.guest.partnerName == "Alberto")
    }

    @Test func sameTitleByAnotherAuthorIsAnotherBook() {
        let other = Entry(kind: .book, title: "Nada", status: .finished, creator: "Janne Teller")
        let books = PairBooks([SharedReading(book(.finished))!])
        #expect(books.reading(for: other) == nil)
    }
}

struct PairStateTests {
    private var state: PairState { PairState(role: .owner, pairID: "a") }

    @Test func theLatestChangeWinsInTheList() throws {
        var state = state
        var title = SharedTitle(movie(), addedBy: .owner)
        title.updatedAt = day
        state.put(.title(title))
        var newer = title
        newer.watchedAt = day
        newer.updatedAt = day.addingTimeInterval(60)
        state.receive(.title(newer), version: 1)
        #expect(state.title(id: title.id)?.watchedAt == day)
        #expect(state.records.values.first?.needsUpload == false)

        var older = title
        older.title = "Vieja"
        state.setWatched(title.id, on: nil)
        state.receive(.title(older), version: 2)
        #expect(state.title(id: title.id)?.title == "Vidas pasadas")
        #expect(state.records.values.first?.needsUpload == true)
        #expect(state.records.values.first?.version == 2)
    }

    @Test func aChangeMadeWhileUploadingIsStillPending() {
        var state = state
        let first = PairItem.member(.owner, name: "A", sharesBooks: true)
        state.put(first)
        state.put(.member(.owner, name: "Alberto", sharesBooks: true))
        state.didUpload(first, version: 1)
        #expect(state.records.values.first?.needsUpload == true)
        #expect(state.name(of: .owner) == "Alberto")
    }

    @Test func survivesSavingAndLoading() throws {
        var state = state
        state.put(.title(SharedTitle(movie(), addedBy: .owner)))
        state.put(.score(.owner, titleID: "x", rating: 7))
        state.received(upTo: 5)
        #expect(try JSONDecoder().decode(PairState.self, from: JSONEncoder().encode(state)) == state)
    }
}

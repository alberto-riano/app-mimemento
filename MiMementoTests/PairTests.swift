import CloudKit
import Foundation
import SwiftData
import Testing
@testable import MiMemento

/// Dos iPhones sin iCloud por medio: lo que sube uno le llega al otro con `sync`.
@MainActor
private struct Couple {
    let ownerContainer: ModelContainer
    let guestContainer: ModelContainer
    let owner: PairStore
    let guest: PairStore

    init() throws {
        ownerContainer = try AppDatabase.inMemory()
        guestContainer = try AppDatabase.inMemory()
        var first = PairState(role: .owner, zoneOwner: "a")
        first.put(.member(.owner, name: "Alberto", sharesBooks: true))
        var second = PairState(role: .guest, zoneOwner: "a")
        second.put(.member(.guest, name: "Ana", sharesBooks: true))
        owner = PairStore(context: ownerContainer.mainContext, file: nil, state: first)
        guest = PairStore(context: guestContainer.mainContext, file: nil, state: second)
        sync()
    }

    func sync() {
        for _ in 0..<2 {
            Self.send(from: owner, to: guest)
            Self.send(from: guest, to: owner)
        }
    }

    private static func send(from: PairStore, to: PairStore) {
        guard let state = from.state else { return }
        let items = state.records.values.filter(\.needsUpload).map(\.item)
        let deleted = Array(state.pendingDeletes)
        from.update { state in
            items.forEach { state.didUpload($0, systemFields: Data()) }
            deleted.forEach { state.didDelete($0) }
        }
        to.receive(items.map { ($0, Data()) }, deleted: deleted)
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
    @Test func bothAddToTheSameListWithoutTouchingTheLibraries() throws {
        let couple = try Couple()
        couple.owner.add(movie())
        couple.guest.add(movie("Aftersun", id: "965150"))
        couple.sync()
        #expect(Set(couple.owner.state!.pendingTitles.map(\.title)) == ["Vidas pasadas", "Aftersun"])
        #expect(Set(couple.guest.state!.pendingTitles.map(\.title)) == ["Vidas pasadas", "Aftersun"])
        #expect(try couple.library(couple.ownerContainer).isEmpty)
        #expect(try couple.library(couple.guestContainer).isEmpty)
    }

    @Test func addingTheSameFilmAtOnceDoesNotRepeatIt() throws {
        let couple = try Couple()
        couple.owner.add(movie())
        couple.guest.add(movie())
        couple.sync()
        #expect(couple.owner.state!.titles.count == 1)
        #expect(couple.guest.state!.titles.count == 1)
    }

    @Test func removingReachesTheOther() throws {
        let couple = try Couple()
        couple.owner.add(movie())
        couple.sync()
        couple.guest.remove(couple.guest.state!.titles[0])
        couple.sync()
        #expect(couple.owner.state!.titles.isEmpty)
        #expect(couple.guest.state!.pendingDeletes.isEmpty)
    }

    @Test func watchedTogetherGoesToBothLibrariesWithEachRating() throws {
        let couple = try Couple()
        try couple.add(movie(), to: couple.guestContainer) // Ella la tenía en pendientes; él no la tenía.
        couple.owner.add(movie())
        couple.sync()
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 8)
        couple.sync()

        let his = try couple.library(couple.ownerContainer), hers = try couple.library(couple.guestContainer)
        #expect(his.count == 1 && hers.count == 1)
        #expect(his[0].status == .finished && hers[0].status == .finished)
        #expect(his[0].finishedAt == day && hers[0].finishedAt == day)
        #expect(his[0].rating == 8)
        #expect(hers[0].rating == nil)

        hers[0].rate(6)
        couple.guest.publish()
        couple.sync()
        let id = couple.owner.state!.watchedTitles[0].id
        #expect(couple.owner.state!.score(of: .guest, titleID: id) == 6)
        #expect(couple.guest.state!.score(of: .owner, titleID: id) == 8)
        #expect(his[0].rating == 8)
    }

    @Test func whatYouHadAlreadySeenStaysTheSame() throws {
        let couple = try Couple()
        let old = movie()
        old.setStatus(.finished, on: .distantPast)
        old.rating = 9
        old.review = "Mía"
        try couple.add(old, to: couple.guestContainer)
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 5)
        couple.sync()
        let hers = try couple.library(couple.guestContainer)
        #expect(hers.count == 1)
        #expect(hers[0].finishedAt == .distantPast)
        #expect(hers[0].rating == 9)
        #expect(hers[0].review == "Mía")
        #expect(couple.owner.state!.score(of: .guest, titleID: couple.owner.state!.titles[0].id) == 9)
    }

    @Test func deletingItFromTheLibraryDoesNotBringItBack() throws {
        let couple = try Couple()
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: nil)
        couple.sync()
        let context = couple.guestContainer.mainContext
        try couple.library(couple.guestContainer).forEach(context.delete)
        try context.save()
        couple.owner.rename("Alber")
        couple.sync()
        #expect(try couple.library(couple.guestContainer).isEmpty)
    }

    @Test func markingFromTheLibraryAlsoWorks() throws {
        let couple = try Couple()
        let entry = movie("Obra propia", id: nil)
        try couple.add(entry, to: couple.ownerContainer)
        couple.owner.markWatched(entry, on: day)
        couple.sync()
        #expect(entry.status == .finished)
        #expect(try couple.library(couple.ownerContainer).count == 1)
        #expect(try couple.library(couple.guestContainer).map(\.title) == ["Obra propia"])
    }

    @Test func backToPendingAndWatchedAgain() throws {
        let couple = try Couple()
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 7)
        couple.sync()
        couple.guest.markPending(couple.guest.state!.titles[0])
        couple.sync()
        #expect(couple.owner.state!.pendingTitles.count == 1)
        #expect(couple.owner.state!.appliedWatched.isEmpty)
        #expect(couple.owner.state!.score(of: .owner, titleID: couple.owner.state!.titles[0].id) == nil)
        #expect(try couple.library(couple.ownerContainer).first?.rating == 7)
    }

    @Test func recoveringDoesNotFillTheLibraryAgain() throws {
        let couple = try Couple()
        couple.owner.add(movie())
        couple.owner.markWatched(couple.owner.state!.titles[0], on: day, rating: 7)
        let container = try AppDatabase.inMemory()
        let reinstalled = PairStore(context: container.mainContext, file: nil, state: PairState(role: .owner, zoneOwner: "a", isRecovering: true))
        let all = couple.owner.state!.records.values.map { ($0.item, Data()) }
        // Antes de que llegue tu nombre el espacio aún no está completo.
        reinstalled.receive(all.filter { $0.0.author == nil }, deleted: [])
        reinstalled.didFetch()
        #expect(reinstalled.state!.isRecovering)
        reinstalled.receive(all, deleted: [])
        reinstalled.didFetch()
        #expect(!reinstalled.state!.isRecovering)
        #expect(reinstalled.state!.sharesBooks)
        #expect(reinstalled.state!.watchedTitles.count == 1)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Entry>()) == 0)
    }
}

@MainActor
struct PairBooksTests {
    private func stage(_ couple: Couple, _ container: ModelContainer, _ store: PairStore) throws -> BookComparison.Stage? {
        BookComparison.all(try couple.library(container), store.books).first?.stage
    }

    @Test func ratingsOnlyShowWhenBothHaveFinished() throws {
        let couple = try Couple()
        let his = book(.inProgress), hers = book(titled: "NADA", .inProgress)
        his.progress = 120
        try couple.add(his, to: couple.ownerContainer)
        try couple.add(hers, to: couple.guestContainer)
        couple.sync()
        #expect(try stage(couple, couple.guestContainer, couple.guest) == .bothReading)
        #expect(couple.guest.state!.readings(of: .owner).first?.progress == 120)

        his.rate(9)
        couple.owner.publish()
        couple.sync()
        #expect(try stage(couple, couple.guestContainer, couple.guest) == .theyFinished)
        let text = try #require(BookComparison.all([hers], couple.guest.books).first?.text(partner: "Alberto"))
        #expect(!text.contains("9"))

        hers.rate(6)
        couple.guest.publish()
        couple.sync()
        #expect(try stage(couple, couple.guestContainer, couple.guest) == .bothFinished(mine: 6, theirs: 9))
        #expect(try stage(couple, couple.ownerContainer, couple.owner) == .bothFinished(mine: 9, theirs: 6))
    }

    @Test func pendingAndAbandonedBooksAreNotShared() throws {
        let couple = try Couple()
        try couple.add(book(titled: "Uno", .pending), to: couple.ownerContainer)
        try couple.add(book(titled: "Dos", .abandoned), to: couple.ownerContainer)
        try couple.add(book(titled: "Tres", .finished), to: couple.ownerContainer)
        couple.sync()
        #expect(couple.guest.state!.readings(of: .owner).map(\.title) == ["Tres"])
    }

    @Test func turningItOffTakesTheBooksBack() throws {
        let couple = try Couple()
        try couple.add(book(.finished, rating: 8), to: couple.ownerContainer)
        couple.sync()
        #expect(couple.guest.state!.readings(of: .owner).count == 1)
        couple.owner.setSharesBooks(false)
        couple.sync()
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
    private var state: PairState { PairState(role: .owner, zoneOwner: "a") }

    @Test func theLatestChangeWinsInTheList() throws {
        var state = state
        var title = SharedTitle(movie(), addedBy: .owner)
        title.updatedAt = day
        state.put(.title(title))
        var newer = title
        newer.watchedAt = day
        newer.updatedAt = day.addingTimeInterval(60)
        state.receive(.title(newer), systemFields: Data([1]))
        #expect(state.title(id: title.id)?.watchedAt == day)
        #expect(state.records.values.first?.needsUpload == false)

        var older = title
        older.title = "Vieja"
        state.setWatched(title.id, on: nil)
        state.receive(.title(older), systemFields: Data([2]))
        #expect(state.title(id: title.id)?.title == "Vidas pasadas")
        #expect(state.records.values.first?.needsUpload == true)
        #expect(state.records.values.first?.systemFields == Data([2]))
    }

    @Test func aChangeMadeWhileUploadingIsStillPending() {
        var state = state
        let first = PairItem.member(.owner, name: "A", sharesBooks: true)
        state.put(first)
        state.put(.member(.owner, name: "Alberto", sharesBooks: true))
        state.didUpload(first, systemFields: Data([1]))
        #expect(state.records.values.first?.needsUpload == true)
        #expect(state.name(of: .owner) == "Alberto")
    }

    @Test func survivesSavingAndLoading() throws {
        var state = state
        state.put(.title(SharedTitle(movie(), addedBy: .owner)))
        state.put(.score(.owner, titleID: "x", rating: 7))
        state.engineState = Data([1, 2])
        #expect(try JSONDecoder().decode(PairState.self, from: JSONEncoder().encode(state)) == state)
    }

    @Test func cloudRecordHangsFromTheSharedRootAndKeepsItsVersion() throws {
        let zone = CKRecordZone.ID(zoneName: PairCloud.zoneName, ownerName: "_abc")
        let item = PairItem.title(SharedTitle(movie(), addedBy: .guest))
        let record = PairCloud.record(.init(item: item), zoneID: zone)
        #expect(record.parent?.recordID == CKRecord.ID(recordName: PairCloud.rootName, zoneID: zone))
        #expect(record.recordID.recordName == "title.tmdb-movie-666277")
        #expect(PairCloud.item(record) == item)

        let again = PairCloud.record(.init(item: item, systemFields: PairCloud.encodeSystemFields(record)), zoneID: zone)
        #expect(again.recordID == record.recordID)
        #expect(PairCloud.item(again) == item)
    }
}

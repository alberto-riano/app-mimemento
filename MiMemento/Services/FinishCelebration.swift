import Foundation
import Observation
import SwiftData

/// La celebración al terminar una obra. La pide la ficha o la lista y la enseña `RootView` por encima de todo.
@MainActor
@Observable
final class FinishCelebration {
    struct Party: Identifiable {
        let id = UUID()
        let book: SpineBook
        /// Lo último que terminaste de la misma sección, para que el libro vuelva a un estante con los tuyos.
        let neighbours: [SpineBook]
    }

    private(set) var party: Party?

    func celebrate(_ entry: Entry) {
        let all = (try? entry.modelContext?.fetch(FetchDescriptor<Entry>())) ?? []
        party = Party(book: SpineBook(entry), neighbours: Self.neighbours(of: entry, in: all).map(SpineBook.init))
    }

    func end() { party = nil }

    static func neighbours(of entry: Entry, in all: [Entry], limit: Int = 14) -> [Entry] {
        let kinds = LibrarySection.allCases.first { $0.kinds.contains(entry.kind) }?.kinds ?? [entry.kind]
        return Array(
            all.filter { $0.id != entry.id && $0.status == .finished && kinds.contains($0.kind) }
                .sorted { $0.sortDate > $1.sortDate }
                .prefix(limit)
        )
    }
}

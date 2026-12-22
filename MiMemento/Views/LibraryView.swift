import SwiftData
import SwiftUI

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Entry.addedAt, order: .reverse) private var entries: [Entry]
    @AppStorage("showsBookshelf") private var showsBookshelf = false
    @State private var filter = LibraryFilter.all
    @State private var order = LibraryOrder.recent
    @State private var search = ""
    @State private var adding: MediaKind?

    /// En los estantes solo hay libros.
    private var activeFilter: LibraryFilter { showsBookshelf ? .books : filter }

    private var filtered: [Entry] {
        entries.filter { activeFilter.includes($0.kind) && LibraryService.matches($0, query: search) }
    }

    private var sections: [(status: WatchStatus, entries: [Entry])] {
        let groups = Dictionary(grouping: filtered, by: \.status)
        return [WatchStatus.inProgress, .pending, .finished, .abandoned].compactMap { status in
            guard let items = groups[status], !items.isEmpty else { return nil }
            return (status, order.sort(items, status: status))
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if showsBookshelf {
                    BookshelfView(sections: sections)
                } else {
                    list
                }
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView(
                        "Tu biblioteca está vacía",
                        systemImage: "books.vertical",
                        description: Text("Añade películas, series, libros u obras de teatro con el botón +.")
                    )
                } else if filtered.isEmpty {
                    if search.isEmpty {
                        ContentUnavailableView(activeFilter.title, systemImage: activeFilter.symbol, description: Text("Todavía no hay nada aquí."))
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                if !showsBookshelf {
                    Picker("Tipo", selection: $filter) {
                        ForEach(LibraryFilter.allCases) { Text($0.shortTitle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.bottom, 6)
                    .background(.bar)
                }
            }
            .navigationTitle(showsBookshelf ? "Mi librería" : "MiMemento")
            .navigationDestination(for: Entry.self) { EntryDetailView(entry: $0) }
            .searchable(text: $search, prompt: "Título, autor o sala")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(showsBookshelf ? "Ver lista" : "Ver estantes", systemImage: showsBookshelf ? "list.bullet" : "books.vertical") {
                        withAnimation { showsBookshelf.toggle() }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu("Ordenar", systemImage: "arrow.up.arrow.down") {
                        Picker("Ordenar", selection: $order) {
                            ForEach(LibraryOrder.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu("Añadir", systemImage: "plus") {
                        ForEach(MediaKind.allCases) { kind in
                            Button(kind.name, systemImage: kind.symbol) { adding = kind }
                        }
                    }
                }
            }
            .sheet(item: $adding) { AddEntryView(kind: $0) }
        }
    }

    private var list: some View {
        List {
            ForEach(sections, id: \.status) { section in
                Section {
                    ForEach(section.entries) { entry in
                        NavigationLink(value: entry) { EntryRow(entry: entry) }
                            .swipeActions {
                                Button("Eliminar", systemImage: "trash", role: .destructive) {
                                    context.delete(entry)
                                    try? context.save()
                                }
                            }
                            .swipeActions(edge: .leading) {
                                if entry.status != .finished {
                                    Button(WatchStatus.finished.title(for: entry.kind), systemImage: "checkmark") {
                                        withAnimation { entry.setStatus(.finished) }
                                    }
                                    .tint(.green)
                                }
                            }
                    }
                } header: {
                    HStack {
                        Text(section.status.sectionTitle)
                        Spacer()
                        Text("\(section.entries.count)").monospacedDigit()
                    }
                }
            }
        }
    }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, movies, series, books, live

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .all: "Todo"
        case .movies: "Pelis"
        case .series: "Series"
        case .books: "Libros"
        case .live: "Directo"
        }
    }

    var title: String {
        switch self {
        case .all: "Todo"
        case .movies: "Películas"
        case .series: "Series"
        case .books: "Libros"
        case .live: "Teatro y musicales"
        }
    }

    var symbol: String {
        switch self {
        case .all: "books.vertical"
        case .movies: MediaKind.movie.symbol
        case .series: MediaKind.series.symbol
        case .books: MediaKind.book.symbol
        case .live: MediaKind.theater.symbol
        }
    }

    func includes(_ kind: MediaKind) -> Bool {
        switch self {
        case .all: true
        case .movies: kind == .movie
        case .series: kind == .series
        case .books: kind == .book
        case .live: kind.isLive
        }
    }
}

enum LibraryOrder: String, CaseIterable, Identifiable {
    case recent, rating, title

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: "Recientes"
        case .rating: "Nota"
        case .title: "Título"
        }
    }

    func sort(_ entries: [Entry], status: WatchStatus) -> [Entry] {
        switch self {
        case .recent:
            switch status {
            case .pending: entries.sorted { $0.addedAt > $1.addedAt }
            case .inProgress: entries.sorted { ($0.startedAt ?? $0.addedAt) > ($1.startedAt ?? $1.addedAt) }
            case .finished, .abandoned: entries.sorted { $0.sortDate > $1.sortDate }
            }
        case .rating:
            entries.sorted { ($0.rating ?? 0, $0.sortDate) > ($1.rating ?? 0, $1.sortDate) }
        case .title:
            entries.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }
}

struct EntryRow: View {
    let entry: Entry

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: entry.coverURL, kind: entry.kind)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(entry.title).font(.headline).lineLimit(2)
                    if entry.isFavorite {
                        Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink).accessibilityLabel("Favorita")
                    }
                }
                if !entry.subtitle.isEmpty {
                    Text(entry.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 8) {
                    KindLabel(kind: entry.kind)
                    if let detail {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            if let rating = entry.rating { ScoreBadge(score: rating) }
        }
        .padding(.vertical, 2)
    }

    /// Por dónde vas, o cuándo lo terminaste.
    private var detail: String? {
        switch entry.status {
        case .inProgress:
            guard let progress = entry.progress else { return nil }
            if entry.kind == .book {
                return entry.length.map { "Pág. \(progress) de \($0)" } ?? "Pág. \(progress)"
            }
            return entry.kind == .series ? "Temporada \(progress)" : nil
        case .finished:
            return entry.finishedAt.map(Format.date)
        default:
            return nil
        }
    }
}

#Preview {
    LibraryView().modelContainer(AppDatabase.preview)
}

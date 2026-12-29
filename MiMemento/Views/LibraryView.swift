import SwiftData
import SwiftUI

struct LibraryView: View {
    let section: LibrarySection
    @Environment(\.modelContext) private var context
    @Query(sort: \Entry.addedAt, order: .reverse) private var allEntries: [Entry]
    @AppStorage private var showsShelf: Bool
    @State private var filter = LibraryFilter.all
    @State private var dates = DateFilter.all
    @AppStorage private var order: LibraryOrder
    @AppStorage(ShelfStyle.defaultsKey) private var shelfStyle = ShelfStyle.automatic
    @Environment(FinishCelebration.self) private var celebration: FinishCelebration?
    @State private var search = ""
    @State private var adding: MediaKind?

    init(section: LibrarySection) {
        self.section = section
        _showsShelf = AppStorage(wrappedValue: section == .screen, section.shelfKey)
        _order = AppStorage(wrappedValue: .recent, section.orderKey)
    }

    private var entries: [Entry] { allEntries.filter { section.kinds.contains($0.kind) } }

    private var filtered: [Entry] {
        entries.filter { filter.includes($0.kind) && dates.includes($0) && LibraryService.matches($0, query: search) }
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
                if showsShelf {
                    BookshelfView(sections: sections, sortsByColor: order == .color)
                } else {
                    list
                }
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView(
                        section.emptyTitle,
                        systemImage: section.symbol,
                        description: Text(section.emptyHint)
                    )
                } else if filtered.isEmpty {
                    if search.isEmpty, dates != .all {
                        ContentUnavailableView("Nada en \(dates.title)", systemImage: "calendar", description: Text("No hay nada terminado en esas fechas."))
                    } else if search.isEmpty {
                        ContentUnavailableView(filter.title, systemImage: filter.symbol, description: Text("Todavía no hay nada aquí."))
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
            .topBar(background: showsShelf ? AnyShapeStyle(Theme.shelf(shelfStyle).back) : AnyShapeStyle(.bar)) {
                VStack(spacing: 8) {
                    if section.filters.count > 1 {
                        Picker("Tipo", selection: $filter) {
                            ForEach(section.filters) { Text($0.shortTitle).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                    }
                    DateFilterBar(filter: $dates, entries: entries.filter { filter.includes($0.kind) })
                }
                .padding(.bottom, 6)
            }
            .navigationTitle(section.title)
            .navigationDestination(for: Entry.self) { EntryDetailView(entry: $0) }
            .searchable(text: $search, prompt: section.searchPrompt)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(showsShelf ? "Ver lista" : "Ver estantes", systemImage: showsShelf ? "list.bullet" : "books.vertical") {
                        withAnimation { showsShelf.toggle() }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu(showsShelf ? "Orden y estantería" : "Ordenar", systemImage: "arrow.up.arrow.down") {
                        Picker("Ordenar", selection: $order) {
                            // En la lista no se ven los lomos.
                            ForEach(LibraryOrder.allCases.filter { showsShelf || $0 != .color }) { Text($0.title).tag($0) }
                        }
                        if showsShelf {
                            Picker("Estantería", systemImage: "paintpalette", selection: $shelfStyle) {
                                ForEach(ShelfStyle.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.menu)
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    AddMenu(kinds: section.kinds) { adding = $0 }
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
                                        celebration?.celebrate(entry)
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

/// Botón +. Con un solo tipo va directo; con varios, los pregunta.
struct AddMenu: View {
    let kinds: [MediaKind]
    let onPick: (MediaKind) -> Void

    var body: some View {
        if let kind = kinds.first, kinds.count == 1 {
            Button("Añadir \(kind.name.lowercased())", systemImage: "plus") { onPick(kind) }
        } else {
            Menu("Añadir", systemImage: "plus") {
                ForEach(kinds) { kind in
                    Button(kind.name, systemImage: kind.symbol) { onPick(kind) }
                }
            }
        }
    }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, movies, series, live

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .all: "Todo"
        case .movies: "Pelis"
        case .series: "Series"
        case .live: "Directo"
        }
    }

    var title: String {
        switch self {
        case .all: "Todo"
        case .movies: "Películas"
        case .series: "Series"
        case .live: "Teatro y musicales"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.stack"
        case .movies: MediaKind.movie.symbol
        case .series: MediaKind.series.symbol
        case .live: MediaKind.theater.symbol
        }
    }

    func includes(_ kind: MediaKind) -> Bool {
        switch self {
        case .all: true
        case .movies: kind == .movie
        case .series: kind == .series
        case .live: kind.isLive
        }
    }
}

enum LibraryOrder: String, CaseIterable, Identifiable {
    case recent, rating, title, color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: "Recientes"
        case .rating: "Nota"
        case .title: "Título"
        case .color: "Color del lomo"
        }
    }

    func sort(_ entries: [Entry], status: WatchStatus) -> [Entry] {
        switch self {
        // El color lo sabe la librería, que ordena después.
        case .recent, .color:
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
        case .pending:
            guard let name = entry.recommendedBy, !name.isEmpty else { return nil }
            return "De \(name)"
        default:
            return nil
        }
    }
}

#Preview {
    LibraryView(section: .screen).modelContainer(AppDatabase.preview)
}

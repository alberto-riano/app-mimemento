import SwiftData
import SwiftUI

/// Buscar una obra en el catálogo y añadirla, o apuntarla a mano.
struct AddEntryView: View {
    let kind: MediaKind
    /// Al añadir desde Recomendadas, la obra ya nace marcada como recomendación.
    var isRecommendation = false
    /// Desde «Nosotros»: la obra va a la lista conjunta en vez de a tu biblioteca.
    var onShare: ((Entry) -> Void)?
    var isShared: (Entry) -> Bool = { _ in false }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var isSearching = false
    @State private var error: String?
    @State private var path: [Draft] = []
    @State private var loadingID: String?

    /// Obra todavía sin guardar, abierta para completar antes de añadirla.
    struct Draft: Hashable {
        let entry: Entry
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if kind.isLive {
                    NewEntryView(entry: draft(Entry(kind: kind, title: "")), isShared: onShare != nil, onAdd: add)
                } else {
                    searchList
                }
            }
            .navigationDestination(for: Draft.self) { NewEntryView(entry: $0.entry, isShared: onShare != nil, onAdd: add) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
        }
    }

    private var searchList: some View {
        List {
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                }
            }
            ForEach(results) { result in
                let existing = onShare == nil ? LibraryService.existing(result, in: context) : nil
                let isListed = onShare != nil && isShared(result.makeEntry())
                Button { open(result) } label: {
                    HStack(spacing: 12) {
                        CoverImage(url: result.coverURL, kind: kind)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.title).font(.headline).foregroundStyle(.primary)
                            if !result.subtitle.isEmpty {
                                Text(result.subtitle).font(.subheadline).foregroundStyle(.secondary)
                            }
                            if let existing {
                                Label(existing.status.title(for: kind), systemImage: "checkmark.circle.fill")
                                    .font(.caption).foregroundStyle(.green)
                            } else if isListed {
                                Label("Ya está en vuestra lista", systemImage: "checkmark.circle.fill")
                                    .font(.caption).foregroundStyle(.green)
                            }
                        }
                        Spacer(minLength: 0)
                        if loadingID == result.id { ProgressView() }
                    }
                }
                .disabled(existing != nil || isListed || loadingID != nil)
            }
            Section {
                Button("Añadir a mano", systemImage: "square.and.pencil") {
                    path.append(Draft(entry: draft(Entry(kind: kind, title: query.trimmingCharacters(in: .whitespaces)))))
                }
            } footer: {
                if kind == .book {
                    Text("Datos de Open Library.")
                } else {
                    Text("Datos de TMDB. Esta app usa la API de TMDB, pero TMDB no la avala ni la certifica.")
                }
            }
        }
        .overlay {
            if isSearching && results.isEmpty {
                ProgressView()
            } else if !query.isEmpty && results.isEmpty && error == nil && !isSearching {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Añadir \(kind.name.lowercased())")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        .task(id: query) { await search() }
    }

    private var prompt: String {
        switch kind {
        case .book: "Título, autor o ISBN"
        default: "Título"
        }
    }

    private func search() async {
        let text = query
        guard text.trimmingCharacters(in: .whitespaces).count >= 2 else {
            results = []
            error = nil
            return
        }
        // Espera a que se deje de escribir para no lanzar una búsqueda por letra.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await Catalog.search(text, kind: kind)
            guard !Task.isCancelled else { return }
            results = found
            error = nil
        } catch is CancellationError {
        } catch let urlError as URLError where urlError.code == .cancelled {
        } catch {
            results = []
            self.error = error.localizedDescription
        }
    }

    private func open(_ result: SearchResult) {
        loadingID = result.id
        Task {
            // Si la ficha completa falla, se sigue con lo que trajo la búsqueda.
            let full = (try? await Catalog.details(result)) ?? result
            loadingID = nil
            // En la lista conjunta no hay nota ni fechas que completar.
            if onShare != nil { add(full.makeEntry()) } else { path.append(Draft(entry: draft(full.makeEntry()))) }
        }
    }

    private func draft(_ entry: Entry) -> Entry {
        if isRecommendation { entry.recommendedBy = "" }
        return entry
    }

    private func add(_ entry: Entry) {
        if let onShare {
            onShare(entry)
        } else {
            context.insert(entry)
            try? context.save()
        }
        dismiss()
    }
}

/// Completa estado, nota y reseña de una obra nueva antes de guardarla.
struct NewEntryView: View {
    @State var entry: Entry
    /// Para la lista conjunta basta con la ficha.
    var isShared = false
    let onAdd: (Entry) -> Void

    var body: some View {
        Form {
            if isShared {
                LabeledField("Título") { TextField("Título", text: $entry.title) }
                LabeledField(entry.kind.creatorLabel) { TextField("Opcional", text: $entry.creator) }
                LabeledField("Año") {
                    TextField("Opcional", value: $entry.year, format: .number.grouping(.never)).keyboardType(.numberPad)
                }
            } else {
                EntryForm(entry: entry)
            }
        }
            .navigationTitle(entry.kind.isLive ? "Nueva obra" : "Añadir")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Añadir") { onAdd(entry) }
                        .disabled(entry.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
    }
}

#Preview {
    AddEntryView(kind: .movie).modelContainer(AppDatabase.preview)
}

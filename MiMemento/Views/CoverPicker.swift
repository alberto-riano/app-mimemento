import SwiftUI

/// Botón de la ficha para elegir otra portada.
struct CoverPickerButton: View {
    let entry: Entry
    @State private var isChoosing = false

    var body: some View {
        Button("Cambiar portada", systemImage: "photo.on.rectangle") { isChoosing = true }
            .sheet(isPresented: $isChoosing) { CoverPicker(entry: entry) }
    }
}

/// Las portadas que hay de un libro en Apple Books y Open Library, para elegir una.
struct CoverPicker: View {
    let entry: Entry
    @Environment(\.dismiss) private var dismiss
    @State private var covers: [URL] = []
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 16)], spacing: 16) {
                    ForEach(Array(covers.enumerated()), id: \.element) { index, url in
                        Button { choose(url) } label: {
                            CoverImage(url: url, kind: .book, width: 100)
                                .overlay(alignment: .bottomTrailing) {
                                    if url == entry.coverURL {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title2)
                                            .foregroundStyle(.white, Color.accentColor)
                                            .padding(6)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Portada \(index + 1)")
                        .accessibilityAddTraits(url == entry.coverURL ? .isSelected : [])
                    }
                }
                .padding()
            }
            .overlay {
                if covers.isEmpty {
                    if isLoading {
                        ProgressView()
                    } else {
                        ContentUnavailableView(
                            "No hay portadas", systemImage: "photo",
                            description: Text("Comprueba el título, el autor y la conexión.")
                        )
                    }
                }
            }
            .navigationTitle("Elegir portada")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                if entry.coverURL != nil {
                    ToolbarItem(placement: .primaryAction) { Button("Sin portada") { choose(nil) } }
                }
            }
            .task { await load() }
        }
    }

    private func choose(_ url: URL?) {
        entry.coverURL = url
        entry.isCoverChecked = true
        dismiss()
    }

    /// Cada catálogo va por su lado: si uno falla, se enseñan las del otro.
    private func load() async {
        let (title, author) = (entry.title, entry.creator)
        if let current = entry.coverURL { add([current]) }
        if let books = try? await AppleBooksClient().search(title: title, author: author) {
            // Del mismo título primero, y después otros libros del autor o ediciones con el título algo distinto.
            let same = books.filter { BookMatch.isSameTitle($0.title, title) }
            let similar = books.filter { !same.contains($0) && BookMatch.isSameAuthor($0.author, author) }
            add((same.filter(\.isSpanish) + same.filter { !$0.isSpanish } + similar).map(\.coverURL))
        }
        let client = OpenLibraryClient()
        let works = ((try? await client.findBooks(title: title, author: author)) ?? []).map(\.externalID)
        let saved = entry.externalSource == OpenLibraryClient.source ? entry.externalID : nil
        for work in Set(works + [saved].compactMap { $0 }).sorted().prefix(3) {
            await addChecked((try? await client.covers(workID: work)) ?? [], title: title)
        }
        isLoading = false
    }

    /// Las de Open Library se comprueban antes de enseñarlas, de cuatro en cuatro: las suben voluntarios y hay capturas de pantalla.
    private func addChecked(_ urls: [URL], title: String) async {
        let pending = urls.filter { !covers.contains($0) }
        for start in stride(from: 0, to: pending.count, by: 4) {
            guard !Task.isCancelled else { return }
            let batch = Array(pending[start..<min(start + 4, pending.count)])
            let valid = await withTaskGroup(of: URL?.self) { group in
                for url in batch {
                    group.addTask {
                        guard let data = try? await Catalog.get(URLRequest(url: url)) else { return nil }
                        return await CoverCheck.isCover(data, title: title) ? url : nil
                    }
                }
                var valid: Set<URL> = []
                for await url in group { if let url { valid.insert(url) } }
                return valid
            }
            add(batch.filter(valid.contains))
        }
    }

    private func add(_ urls: [URL]) {
        for url in urls where !covers.contains(url) { covers.append(url) }
    }
}

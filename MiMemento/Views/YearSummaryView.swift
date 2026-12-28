import SwiftData
import SwiftUI

/// El resumen del año, con la imagen para compartir.
struct YearSummaryView: View {
    let year: Int
    @Query private var entries: [Entry]
    @State private var scope = YearSummary.Scope.all
    @State private var share: YearImage?
    @State private var sharedScope: YearSummary.Scope?
    @State private var opened: Entry?

    var body: some View {
        let all = YearSummary(entries, year: year)
        let summary = YearSummary(entries, year: year, scope: scope)
        List {
            if summary.isEmpty {
                ContentUnavailableView(
                    "Nada terminado en \(String(year))",
                    systemImage: "calendar",
                    description: Text("Cuando marques algo como visto o leído aparecerá aquí.")
                )
            } else {
                Section { header(summary) }
                Section { shareRow }
                ForEach(summary.bestByGroup, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.entries) { entry in
                            NavigationLink(value: entry) { EntryRow(entry: entry) }
                        }
                    }
                }
                highlights(summary)
                Section {
                    ForEach(summary.months, id: \.month) { month(date: $0.month, entries: $0.entries) }
                } header: {
                    Text("Mes a mes")
                } footer: {
                    if summary.undatedCount > 0 { Text(undatedText(summary.undatedCount)) }
                }
            }
        }
        .topBar {
            // Si solo hay libros, o solo pelis y series, no hay nada que elegir.
            if hasBothSections(all) {
                Picker("Qué incluir", selection: $scope) {
                    ForEach(YearSummary.Scope.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 6)
            }
        }
        .navigationTitle("Tu \(String(year))")
        .navigationDestination(item: $opened) { EntryDetailView(entry: $0) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let share, sharedScope == scope, !summary.isEmpty { shareLink(share) }
            }
        }
        // Al volver de una ficha se rehace, por si ha cambiado la nota o la portada.
        .task(id: scope) {
            guard !summary.isEmpty else { return }
            let image = await YearShareCard.render(summary)
            guard !Task.isCancelled else { return }
            share = image
            sharedScope = scope
        }
    }

    private func hasBothSections(_ summary: YearSummary) -> Bool {
        LibrarySection.allCases.allSatisfy { section in summary.stats.finished.contains { section.kinds.contains($0.kind) } }
    }

    private func header(_ summary: YearSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(summary.countsText).font(.title2.bold())
            HStack(alignment: .top, spacing: 16) {
                if summary.stats.pagesRead > 0 { figure(Format.count(summary.stats.pagesRead), "Páginas") }
                if summary.stats.movieMinutes > 0 { figure(Format.duration(minutes: summary.stats.movieMinutes), "De películas") }
                if let average = summary.stats.averageRating() { figure(Format.score(average), "Nota media") }
            }
        }
        .padding(.vertical, 6)
    }

    private func figure(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.headline).monospacedDigit()
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var shareRow: some View {
        if sharedScope != scope {
            HStack(spacing: 12) {
                ProgressView()
                Text("Preparando la imagen…").foregroundStyle(.secondary)
            }
        } else if let share {
            VStack(spacing: 14) {
                Image(uiImage: share.image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 420)
                    .clipShape(.rect(cornerRadius: 14))
                    .accessibilityLabel("Imagen con lo mejor de \(String(year))")
                shareLink(share)
                    // Dentro de una lista, el icono toma el color del botón y no se ve.
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } else {
            Text("No se ha podido preparar la imagen.").foregroundStyle(.secondary)
        }
    }

    private func shareLink(_ share: YearImage) -> some View {
        ShareLink(item: share, preview: SharePreview(share.title, image: Image(uiImage: share.image))) {
            Label("Compartir imagen", systemImage: "square.and.arrow.up")
        }
    }

    @ViewBuilder
    private func highlights(_ summary: YearSummary) -> some View {
        let (busiest, longest, author, genre) = (summary.busiestMonth, summary.longestBook, summary.topAuthor, summary.topGenre)
        if busiest != nil || longest != nil || author != nil || genre != nil {
            Section("Curiosidades") {
                if let busiest {
                    LabeledContent("Mes con más", value: "\(Format.fullMonth(busiest.month)) (\(busiest.count))")
                }
                if let longest {
                    LabeledContent("Libro más largo", value: "\(longest.title), \(Format.count(longest.length ?? 0)) págs.")
                }
                if let author {
                    LabeledContent("Autor más leído", value: "\(author.name) (\(author.count))")
                }
                if let genre {
                    LabeledContent("Género más visto", value: "\(genre.name) (\(genre.count))")
                }
            }
        }
    }

    private func month(date: Date, entries: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Format.fullMonth(date)).font(.headline)
                Spacer()
                Text("\(entries.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(entries) { entry in
                        // Con enlaces, tocar la fila de la lista los abriría todos; los botones van por separado.
                        Button { opened = entry } label: { CoverImage(url: entry.coverURL, kind: entry.kind, width: 56) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(entry.title)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.vertical, 4)
    }

    private func undatedText(_ count: Int) -> String {
        count == 1
            ? "Hay una obra terminada sin fecha de fin, que no cuenta en ningún año. Ponle la fecha en su ficha."
            : "Hay \(count) obras terminadas sin fecha de fin, que no cuentan en ningún año. Ponles la fecha en su ficha."
    }
}

#Preview {
    NavigationStack { YearSummaryView(year: Calendar.current.component(.year, from: .now)) }
        .modelContainer(AppDatabase.preview)
}

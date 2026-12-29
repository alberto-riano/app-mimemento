import SwiftUI

/// Secciones del formulario de una obra, compartidas por la ficha y por «Añadir».
struct EntryForm: View {
    @Bindable var entry: Entry
    /// Enseña de cuándo a cuándo. En «Añadir» basta con las fechas del formulario.
    var showsTimeline = false

    var body: some View {
        Section {
            EntryHeader(entry: entry)
                .task(id: entry.externalID) { await Recommendations.loadPublicRating(entry) }
            if entry.kind == .book { CoverPickerButton(entry: entry) }
            if entry.kind == .movie || entry.kind == .series {
                if let rating = entry.publicRating {
                    LabeledContent("Nota en TMDB") { Text(Format.score(rating)).monospacedDigit() }
                }
            }
        }

        WatchSection(entry: entry)

        if showsTimeline, ReadingTimeline.applies(to: entry) {
            Section(ReadingTimeline.title(for: entry.kind)) { ReadingTimeline(entry: entry) }
        }

        Section("Tu valoración") {
            Picker("Estado", selection: status) {
                ForEach(entry.kind.statuses) { Label($0.title(for: entry.kind), systemImage: $0.symbol).tag($0) }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Nota")
                    Spacer()
                    Text(entry.rating.map { "\($0) / 10" } ?? "Sin nota").foregroundStyle(.secondary).monospacedDigit()
                }
                RatingControl(rating: Binding { entry.rating } set: { score in withAnimation { entry.rate(score) } })
            }
            Toggle("Favorita", systemImage: "heart", isOn: $entry.isFavorite)
            if entry.status == .inProgress {
                progressField
            }
        }

        Section("Fechas") { dates }

        if LibrarySection.screen.kinds.contains(entry.kind) { RecommendationSection(entry: entry) }

        if entry.kind.isLive {
            Section("Dónde") {
                TextField("Teatro o sala", text: $entry.venue)
                TextField("Ciudad", text: $entry.city)
            }
        }

        Section("Reseña") {
            TextField("Qué te ha parecido", text: $entry.review, axis: .vertical)
                .lineLimit(4...)
        }

        Section("Ficha") {
            LabeledField("Título") { TextField("Título", text: $entry.title) }
            if !entry.kind.isLive {
                LabeledField("Título original") { TextField("Opcional", text: $entry.originalTitle) }
            }
            LabeledField(entry.kind.creatorLabel) { TextField("Opcional", text: $entry.creator) }
            LabeledField(entry.kind.isLive ? "Año de estreno" : "Año") {
                TextField("Opcional", value: $entry.year, format: .number.grouping(.never)).keyboardType(.numberPad)
            }
            if let label = entry.kind.lengthLabel {
                LabeledField(label) {
                    TextField("Opcional", value: $entry.length, format: .number.grouping(.never)).keyboardType(.numberPad)
                }
            }
            if entry.kind == .series {
                LabeledField("Temporadas") {
                    TextField("Opcional", value: $entry.seasons, format: .number).keyboardType(.numberPad)
                }
            }
            LabeledField("Géneros") { TextField("Separados por comas", text: genres) }
            TextField("Sinopsis", text: $entry.synopsis, axis: .vertical).lineLimit(3...)
        }

        if let link = ExternalLink(entry: entry) {
            Section { Link(link.title, destination: link.url) }
        }
    }

    private var status: Binding<WatchStatus> {
        Binding { entry.status } set: { newValue in withAnimation { entry.setStatus(newValue) } }
    }

    private var genres: Binding<String> {
        Binding {
            entry.genres.joined(separator: ", ")
        } set: {
            entry.genres = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
    }

    @ViewBuilder private var progressField: some View {
        switch entry.kind {
        case .book:
            LabeledField("Voy por la página") {
                TextField(entry.length.map { "de \($0)" } ?? "Página", value: $entry.progress, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
            }
        case .series:
            Stepper(value: progress, in: 1...max(entry.seasons ?? 1, entry.progress ?? 1, 1)) {
                Text("Voy por la temporada \(entry.progress ?? 1)")
            }
        default:
            EmptyView()
        }
    }

    private var progress: Binding<Int> {
        Binding { entry.progress ?? 1 } set: { entry.progress = $0 }
    }

    @ViewBuilder private var dates: some View {
        if entry.kind.isLive {
            OptionalDatePicker(title: "Fecha de la función", date: $entry.finishedAt)
        } else {
            OptionalDatePicker(title: "Añadido", date: Binding<Date?> { entry.addedAt } set: { entry.addedAt = $0 ?? entry.addedAt }, isOptional: false)
            if entry.status != .pending, entry.kind != .movie {
                OptionalDatePicker(title: "Empezado", date: $entry.startedAt)
            }
            if entry.status == .finished {
                OptionalDatePicker(title: entry.kind == .book ? "Terminado" : "Visto", date: $entry.finishedAt)
            }
        }
    }
}

/// Etiqueta a la izquierda y campo a la derecha, como en Ajustes.
struct LabeledField<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        LabeledContent(title) { content.multilineTextAlignment(.trailing) }
    }
}

/// Fecha que puede faltar: se activa con un interruptor.
struct OptionalDatePicker: View {
    let title: String
    @Binding var date: Date?
    var isOptional = true

    var body: some View {
        if isOptional {
            Toggle(title, isOn: Binding { date != nil } set: { date = $0 ? (date ?? .now) : nil })
        }
        if let current = date {
            DatePicker(
                isOptional ? "Fecha" : title,
                selection: Binding { current } set: { date = $0 },
                in: ...Date.now.addingTimeInterval(365 * 86_400),
                displayedComponents: .date
            )
        }
    }
}

struct EntryHeader: View {
    let entry: Entry

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            CoverImage(url: entry.coverURL, kind: entry.kind, width: 90)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title).font(.title3.bold())
                if !entry.originalTitle.isEmpty, entry.originalTitle != entry.title {
                    Text(entry.originalTitle).font(.subheadline).italic().foregroundStyle(.secondary)
                }
                if !entry.subtitle.isEmpty {
                    Text(entry.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                KindLabel(kind: entry.kind)
                if let facts {
                    Text(facts).font(.caption).foregroundStyle(.secondary)
                }
            }
            if entry.kind == .movie || entry.kind == .series {
                Spacer(minLength: 0)
                FilmaffinityLink(title: entry.title)
            }
        }
        .padding(.vertical, 4)
    }

    private var facts: String? {
        var parts: [String] = []
        if entry.kind == .series, let seasons = entry.seasons {
            parts.append(seasons == 1 ? "1 temporada" : "\(seasons) temporadas")
        }
        if let length = entry.length {
            parts.append(entry.kind == .book ? "\(length) páginas" : Format.duration(minutes: length))
        }
        parts += entry.genres.prefix(3)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Enlace a la ficha en TMDB u Open Library.
struct ExternalLink {
    let title: String
    let url: URL

    init?(entry: Entry) {
        guard let id = entry.externalID else { return nil }
        switch (entry.externalSource ?? "", entry.kind) {
        case (TMDBClient.source, .series):
            title = "Ver en TMDB"
            url = URL(string: "https://www.themoviedb.org/tv/\(id)")!
        case (TMDBClient.source, _):
            title = "Ver en TMDB"
            url = URL(string: "https://www.themoviedb.org/movie/\(id)")!
        case (OpenLibraryClient.source, _):
            title = "Ver en Open Library"
            url = URL(string: "https://openlibrary.org\(id)")!
        default:
            return nil
        }
    }
}

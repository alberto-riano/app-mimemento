import Charts
import SwiftData
import SwiftUI

struct StatsView: View {
    @Query private var allEntries: [Entry]
    @State private var section = LibrarySection.books
    @State private var showsSettings = false
    @State private var year: Int? = Calendar.current.component(.year, from: .now)

    private var entries: [Entry] { allEntries.filter { section.kinds.contains($0.kind) } }

    private var stats: LibraryStats { LibraryStats(entries, year: year) }

    private var years: [Int] {
        let current = Calendar.current.component(.year, from: .now)
        return Array(Set(LibraryStats.years(entries) + [current])).sorted(by: >)
    }

    var body: some View {
        let stats = stats
        NavigationStack {
            List {
                if let year, !YearSummary(allEntries, year: year).isEmpty { Section { summaryLink(year) } }
                if stats.finished.isEmpty {
                    ContentUnavailableView(
                        "Nada terminado \(year.map { "en \($0)" } ?? "todavía")",
                        systemImage: "chart.bar",
                        description: Text("Cuando marques algo como visto o leído aparecerá aquí.")
                    )
                } else {
                    Section { totals(stats) }
                    if year != nil { Section("Por mes") { monthlyChart(stats) } }
                    Section("Tus notas") { ratingsChart(stats) }
                    if !stats.topRated.isEmpty {
                        Section("Lo mejor") {
                            ForEach(stats.topRated) { entry in
                                NavigationLink(value: entry) { EntryRow(entry: entry) }
                            }
                        }
                    }
                }
            }
            .topBar {
                Picker("Sección", selection: $section) {
                    ForEach(LibrarySection.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 6)
            }
            .navigationTitle("Estadísticas")
            .navigationDestination(for: Entry.self) { EntryDetailView(entry: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Ajustes", systemImage: "gearshape") { showsSettings = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu(year.map(String.init) ?? "Siempre", systemImage: "calendar") {
                        Picker("Año", selection: $year) {
                            ForEach(years, id: \.self) { Text(String($0)).tag(Int?.some($0)) }
                            Text("Siempre").tag(Int?.none)
                        }
                    }
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
        }
    }

    /// Con libros, pelis y series juntos, sea cual sea la sección elegida.
    private func summaryLink(_ year: Int) -> some View {
        NavigationLink {
            YearSummaryView(year: year)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tu resumen de \(String(year))").font(.headline)
                    Text("Lo mejor del año y una imagen para compartir").font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "sparkles")
            }
        }
    }

    private func totals(_ stats: LibraryStats) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 14) {
            switch section {
            case .books:
                GridRow {
                    StatTile(value: "\(stats.count(.book))", title: "Libros", kind: .book)
                    StatTile(value: "\(stats.pagesRead)", title: "Páginas leídas", kind: nil)
                }
                GridRow { averageTile(stats) }
            case .screen:
                GridRow {
                    StatTile(value: "\(stats.count(.movie))", title: "Películas", kind: .movie)
                    StatTile(value: "\(stats.count(.series))", title: "Series", kind: .series)
                }
                GridRow {
                    StatTile(value: "\(stats.count(.theater) + stats.count(.musical))", title: "En directo", kind: .theater)
                    StatTile(value: Format.duration(minutes: stats.movieMinutes), title: "De películas", kind: nil)
                }
                GridRow { averageTile(stats) }
            }
        }
        .padding(.vertical, 6)
    }

    private func averageTile(_ stats: LibraryStats) -> some View {
        StatTile(value: stats.averageRating().map(Format.score) ?? "–", title: "Nota media", kind: nil)
    }

    private func monthlyChart(_ stats: LibraryStats) -> some View {
        Chart {
            ForEach(Array(stats.monthly().filter { section.kinds.contains($0.kind) }.enumerated()), id: \.offset) { _, item in
                BarMark(x: .value("Mes", item.month, unit: .month), y: .value("Obras", item.count))
                    .foregroundStyle(by: .value("Tipo", item.kind.pluralName))
            }
        }
        .chartForegroundStyleScale(domain: section.kinds.map(\.pluralName), range: section.kinds.map { Theme.color($0) })
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
            }
        }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .frame(height: 180)
        .padding(.vertical, 8)
    }

    private func ratingsChart(_ stats: LibraryStats) -> some View {
        Chart(stats.ratingDistribution, id: \.score) { item in
            BarMark(x: .value("Nota", String(item.score)), y: .value("Obras", item.count))
                .foregroundStyle(Theme.color(score: item.score))
        }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .frame(height: 160)
        .padding(.vertical, 8)
    }
}

private struct StatTile: View {
    let value: String
    let title: String
    let kind: MediaKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Label(title, systemImage: kind?.symbol ?? "star")
                .font(.caption)
                .foregroundStyle(kind.map { AnyShapeStyle(Theme.color($0)) } ?? AnyShapeStyle(.secondary))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    StatsView().modelContainer(AppDatabase.preview)
}

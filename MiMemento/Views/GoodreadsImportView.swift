import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Importar la biblioteca de Goodreads: cómo conseguir el archivo, qué trae y el avance de las portadas.
struct GoodreadsImportView: View {
    @Environment(\.modelContext) private var context
    @State private var isChoosingFile = false
    @State private var file: GoodreadsImport?
    @State private var newCount = 0
    @State private var addedCount: Int?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            if let addedCount {
                Section {
                    Label(
                        addedCount == 1 ? "Se ha añadido 1 libro" : "Se han añadido \(addedCount) libros",
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.green)
                }
                CoverFinderSection()
            } else if let file {
                preview(file)
            } else {
                instructions
            }
        }
        .navigationTitle("Goodreads")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.commaSeparatedText, .plainText]) { read($0) }
        .alert(errorMessage ?? "", isPresented: Binding { errorMessage != nil } set: { if !$0 { errorMessage = nil } }) {}
    }

    @ViewBuilder private var instructions: some View {
        Section {
            Text("1. Abre la página de exportación e inicia sesión. En el iPhone puede que tengas que pedir la versión de escritorio.")
            Text("2. Pulsa «Export Library» y espera a que aparezca el enlace al archivo.")
            Text("3. Descárgalo y elígelo aquí.")
            Link("Abrir la exportación de Goodreads", destination: URL(string: "https://www.goodreads.com/review/import")!)
        } header: {
            Text("Cómo conseguir el archivo")
        }
        Section {
            Button("Elegir archivo CSV", systemImage: "doc.badge.plus") { isChoosingFile = true }
        } footer: {
            Text("Antes de añadir nada verás un resumen.")
        }
    }

    @ViewBuilder private func preview(_ file: GoodreadsImport) -> some View {
        Section {
            ForEach(WatchStatus.allCases) { status in
                if file.count(status) > 0 {
                    LabeledContent(status.title(for: .book), value: "\(file.count(status))")
                }
            }
            LabeledContent("Ya están en tu biblioteca", value: "\(file.books.count - newCount)")
        } header: {
            Text(file.books.count == 1 ? "1 libro en el archivo" : "\(file.books.count) libros en el archivo")
        } footer: {
            Text("Se importan el estado, la nota (las estrellas por dos), la reseña, las páginas y las fechas. Los libros que ya tienes no se tocan.")
        }
        Section {
            Button(addTitle, systemImage: "square.and.arrow.down") { add(file) }
                .disabled(newCount == 0)
            Button("Elegir otro archivo", systemImage: "doc") { isChoosingFile = true }
        }
    }

    private var addTitle: String {
        switch newCount {
        case 0: "No hay libros nuevos"
        case 1: "Añadir 1 libro"
        default: "Añadir \(newCount) libros"
        }
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let file = try GoodreadsImport(Data(contentsOf: url))
            newCount = try file.newBooks(in: context).count
            self.file = file
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func add(_ file: GoodreadsImport) {
        do {
            let added = try file.add(to: context)
            withAnimation { addedCount = added }
            CoverFinder.shared.start(in: context)
        } catch {
            errorMessage = "No se pudieron añadir los libros: \(error.localizedDescription)"
        }
    }
}

/// Avance de la búsqueda de portadas y botón para repetirla.
struct CoverFinderSection: View {
    @Environment(\.modelContext) private var context
    private let finder = CoverFinder.shared

    var body: some View {
        Section {
            if finder.isRunning {
                ProgressView(value: Double(finder.done), total: Double(max(finder.total, 1))) {
                    Text("Buscando portadas…")
                } currentValueLabel: {
                    Text("\(finder.done) de \(finder.total)").monospacedDigit()
                }
            } else {
                Button("Buscar portadas que faltan", systemImage: "photo.on.rectangle") { finder.start(in: context) }
            }
        } header: {
            Text("Portadas")
        } footer: {
            Text(finder.isRunning ? "Puedes seguir usando la app, pero no la cierres hasta que termine." : finder.summary ?? "Las portadas de los libros se buscan en Open Library.")
        }
    }
}

#Preview {
    NavigationStack { GoodreadsImportView() }.modelContainer(AppDatabase.preview)
}

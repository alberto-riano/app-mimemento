import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Importar la biblioteca de Goodreads: cómo conseguir el archivo, qué trae y el avance de las portadas.
struct GoodreadsImportView: View {
    @Environment(\.modelContext) private var context
    @State private var isChoosingFile = false
    @State private var isShowingGoodreads = false
    /// Lo que se ha bajado de Goodreads, a la espera de que se cierre su ventana.
    @State private var downloaded: Data?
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
        .sheet(isPresented: $isShowingGoodreads) {
            guard let data = downloaded else { return }
            downloaded = nil
            show { try GoodreadsImport(data) }
        } content: {
            GoodreadsExportSheet { downloaded = $0 }
        }
        .alert(errorMessage ?? "", isPresented: Binding { errorMessage != nil } set: { if !$0 { errorMessage = nil } }) {}
    }

    @ViewBuilder private var instructions: some View {
        Section {
            Button("Traer de Goodreads", systemImage: "arrow.down.circle") { isShowingGoodreads = true }
        } footer: {
            Text("Se abre la web de Goodreads aquí mismo. Inicia sesión, pulsa «Export Library» y luego el enlace al archivo. Antes de añadir nada verás un resumen.")
        }
        Section {
            HStack {
                PasteButton(supportedContentTypes: [.commaSeparatedText, .text]) { providers in
                    Task { await paste(providers) }
                }
                Spacer()
            }
        } header: {
            Text("Otras formas")
        } footer: {
            Text("En el CSV, pulsa Compartir > Copiar y vuelve aquí a pegar. Si el botón sale en gris, es que no hay nada de eso copiado.")
        }
        Section {
            Link("Abrir Goodreads fuera de la app", destination: GoodreadsPage.exportURL)
            Button("Elegir archivo CSV", systemImage: "doc.badge.plus") { isChoosingFile = true }
        } footer: {
            Text("Genera allí el CSV, guárdalo en Archivos y elígelo aquí. También vale si ya lo tienes en el iPhone.")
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
            Text(file.books.count == 1 ? "1 libro encontrado" : "\(file.books.count) libros encontrados")
        } footer: {
            Text("Se importan el estado, la nota (las estrellas por dos), la reseña, las páginas y las fechas. Los libros que ya tienes no se tocan.")
        }
        Section {
            Button(addTitle, systemImage: "square.and.arrow.down") { add(file) }
                .disabled(newCount == 0)
            Button("Volver a empezar", systemImage: "arrow.counterclockwise") { self.file = nil }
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
        show {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            return try GoodreadsImport(Data(contentsOf: url))
        }
    }

    /// Vale tanto el texto del CSV como el archivo copiado. Safari copia también la dirección de la página, así que se prueba cada cosa hasta dar con la exportación.
    private func paste(_ providers: [NSItemProvider]) async {
        for provider in providers {
            for type in [UTType.commaSeparatedText, .utf8PlainText, .plainText] where provider.hasItemConformingToTypeIdentifier(type.identifier) {
                guard let data = await Self.data(of: type, from: provider), let file = try? GoodreadsImport(data) else { continue }
                show { file }
                return
            }
        }
        errorMessage = GoodreadsImport.ImportError.notGoodreads.localizedDescription
    }

    private static func data(of type: UTType, from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in continuation.resume(returning: data) }
        }
    }

    /// Lee la exportación y enseña el resumen, o el error si no se entiende.
    private func show(_ load: () throws -> GoodreadsImport) {
        do {
            let file = try load()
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
                Button("Buscar y revisar portadas", systemImage: "photo.on.rectangle") { finder.start(in: context) }
            }
        } header: {
            Text("Portadas")
        } footer: {
            Text(finder.isRunning ? "Puedes seguir usando la app, pero no la cierres hasta que termine." : finder.summary ?? "Las portadas se buscan en Apple Books y, si no están, en Open Library. Las que elijas tú no se cambian.")
        }
    }
}

#Preview {
    NavigationStack { GoodreadsImportView() }.modelContainer(AppDatabase.preview)
}

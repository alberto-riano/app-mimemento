import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Los ajustes de la app, desde Perfil. Lo que es de la cuenta va en `AccountView`.
struct SettingsView: View {
    var body: some View {
        Form {
            Section("Biblioteca") {
                NavigationLink { GoodreadsImportView() } label: { RowLabel("Importar de Goodreads", symbol: "books.vertical.fill", color: .brown) }
                NavigationLink { BackupView() } label: { RowLabel("Copia de seguridad", symbol: "externaldrive.fill", color: .green) }
                NavigationLink { CoversView() } label: { RowLabel("Portadas de los libros", symbol: "photo.fill", color: .indigo) }
            }
            Section("Catálogo") {
                NavigationLink { CatalogView() } label: { RowLabel("Películas y series (TMDB)", symbol: "film.fill", color: .blue) }
            }
            Section("MiMemento") {
                Link(destination: HTTPAPI.site.appending(path: "privacidad")) {
                    RowLabel("Política de privacidad", symbol: "hand.raised.fill", color: .teal).foregroundStyle(Color.primary)
                }
                NavigationLink { AboutView() } label: { RowLabel("Acerca de", symbol: "info", color: .gray) }
            }
        }
        .navigationTitle("Ajustes")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CoversView: View {
    var body: some View {
        Form { CoverFinderSection() }
            .navigationTitle("Portadas")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// La clave de TMDB. Solo hace falta si la app no la trae.
private struct CatalogView: View {
    @AppStorage(AppSettings.tmdbKeyDefaultsKey) private var tmdbKey = ""

    var body: some View {
        Form {
            Section {
                LabeledContent("Clave de TMDB", value: keyStatus)
            } footer: {
                Text("Hace falta para buscar películas y series. Los libros se buscan en Open Library, que no pide clave.")
            }
            Section {
                SecureField("API Key o token de lectura", text: $tmdbKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Link("Conseguir una clave gratis", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
            } header: {
                Text("Usar tu propia clave")
            } footer: {
                if !AppSettings.bundledTMDBKey.isEmpty { Text("Es opcional: la app ya trae una.") }
            }
        }
        .navigationTitle("Películas y series")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var keyStatus: String {
        if !tmdbKey.trimmingCharacters(in: .whitespaces).isEmpty { return "La tuya" }
        return AppSettings.bundledTMDBKey.isEmpty ? "Sin clave" : "Incluida en la app"
    }
}

private struct BackupView: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [Entry]
    @State private var exportDocument: BackupDocument?
    @State private var isImporting = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Button("Exportar copia", systemImage: "square.and.arrow.up") { export() }
                    .disabled(entries.isEmpty)
            } footer: {
                Text("Tu biblioteca solo se guarda en este iPhone. Guarda una copia en Archivos de vez en cuando.")
            }
            Section {
                Button("Importar copia", systemImage: "square.and.arrow.down") { isImporting = true }
            } footer: {
                Text("Se añaden las obras que falten, sin duplicar.")
            }
        }
        .navigationTitle("Copia de seguridad")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: Binding { exportDocument != nil } set: { if !$0 { exportDocument = nil } },
            document: exportDocument,
            contentType: .json,
            defaultFilename: Backup.fileName
        ) { result in
            if case .failure(let error) = result { message = error.localizedDescription }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            importBackup(result)
        }
        .errorAlert($message)
    }

    private func export() {
        do {
            exportDocument = BackupDocument(data: try Backup(entries: entries).encoded())
        } catch {
            message = "No se pudo crear la copia: \(error.localizedDescription)"
        }
    }

    private func importBackup(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let added = try Backup.decode(Data(contentsOf: url)).restore(into: context)
            message = added == 0 ? "No había obras nuevas en la copia." : added == 1 ? "Se ha añadido 1 obra." : "Se han añadido \(added) obras."
        } catch {
            message = "No se pudo importar la copia: \(error.localizedDescription)"
        }
    }
}

private struct AboutView: View {
    @Query private var entries: [Entry]

    var body: some View {
        Form {
            Section {
                // El logo es dorado y sobre blanco no se leería: lleva siempre su azul noche.
                Image("Wordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 280)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color("BrandNight"))
                    .accessibilityLabel("MiMemento")
                LabeledContent("Versión", value: version)
                LabeledContent("Obras en la biblioteca", value: "\(entries.count)")
            }
            Section("De dónde salen los datos") {
                Text("Esta app usa la API de TMDB, pero TMDB no la avala ni la certifica. Las plataformas donde ver cada título son datos de JustWatch. Datos de libros de Open Library y portadas de Apple Books.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Acerca de")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

#Preview {
    NavigationStack { SettingsView() }.modelContainer(AppDatabase.preview)
}

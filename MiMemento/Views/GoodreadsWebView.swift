import SwiftUI
import WebKit

/// La página de exportación de Goodreads dentro de la app. Al tocar el enlace del archivo, el CSV llega a `onExport` sin guardarse en el iPhone.
struct GoodreadsExportSheet: View {
    let onExport: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var page = GoodreadsPage()

    var body: some View {
        NavigationStack {
            WebView(page: page)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .top, spacing: 0) { steps }
                .navigationTitle("Goodreads")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Volver a la exportación", systemImage: "arrow.clockwise") { page.openExport() }
                    }
                }
        }
        .onAppear {
            page.onExport = { data in
                onExport(data)
                dismiss()
            }
            page.openExport()
        }
        .alert(page.errorMessage ?? "", isPresented: Binding { page.errorMessage != nil } set: { if !$0 { page.errorMessage = nil } }) {}
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Inicia sesión, pulsa «Export Library» y, cuando aparezca, el enlace al archivo.")
            Text("Si el enlace tarda o acabas en otra página, pulsa \(Image(systemName: "arrow.clockwise")).")
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private struct WebView: UIViewRepresentable {
        let page: GoodreadsPage

        func makeUIView(context: Context) -> WKWebView { page.webView }
        func updateUIView(_ webView: WKWebView, context: Context) {}
    }
}

@MainActor
@Observable
final class GoodreadsPage: NSObject {
    static let exportURL = URL(string: "https://www.goodreads.com/review/import")!

    var errorMessage: String?
    @ObservationIgnored var onExport: (Data) -> Void = { _ in }
    @ObservationIgnored let webView = WKWebView()
    @ObservationIgnored private var file: URL?

    override init() {
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
    }

    func openExport() { webView.load(URLRequest(url: Self.exportURL)) }

    /// Si la respuesta es el archivo exportado y no una página.
    static func isExport(_ response: URLResponse) -> Bool {
        if let type = response.mimeType?.lowercased(), type.contains("csv") { return true }
        if response.url?.pathExtension.lowercased() == "csv", response.mimeType != "text/html" { return true }
        let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        return disposition.lowercased().hasPrefix("attachment")
    }

    private func fail(_ error: Error) {
        // Cancelar una carga, o convertirla en descarga, también llega como error.
        let error = error as NSError
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain", error.code == 102 { return }
        errorMessage = error.localizedDescription
    }
}

extension GoodreadsPage: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        // La versión móvil de la web puede no enseñar el botón de exportar.
        if navigationAction.request.url?.path.hasPrefix("/review") == true { preferences.preferredContentMode = .desktop }
        return (navigationAction.shouldPerformDownload ? .download : .allow, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        Self.isExport(navigationResponse.response) ? .download : .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }

    /// Los enlaces que abrirían otra ventana se abren en esta.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        webView.load(navigationAction.request)
        return nil
    }
}

extension GoodreadsPage: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        // Archivo temporal: se lee y se borra al terminar.
        file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).csv")
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file else { return }
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            onExport(try Data(contentsOf: file))
        } catch {
            fail(error)
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) { fail(error) }
}

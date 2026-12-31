import Foundation

/// El código para vincularse, que viaja en un enlace o dictado.
struct PairInvitation: Identifiable, Hashable, Sendable {
    let code: String
    var id: String { code }

    var url: URL { HTTPAPI.site.appending(path: "i/\(code)") }

    init(code: String) { self.code = code }

    /// El enlace de la web, el que abre la app o el código a secas, escrito de cualquier manera.
    init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: text), let scheme = url.scheme?.lowercased() {
            let parts = url.pathComponents.filter { $0 != "/" }
            switch scheme {
            case "https" where url.host() == HTTPAPI.site.host() && parts.count == 2 && parts[0] == "i": text = parts[1]
            case "mimemento" where url.host() == "i" && parts.count == 1: text = parts[0]
            default: return nil
            }
        }
        let code = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard code.wholeMatch(of: /[2-9A-HJKMNP-Z]{8}/) != nil else { return nil }
        self.code = code
    }
}

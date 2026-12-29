import SwiftUI

/// En la ficha: en qué plataformas está en España.
struct WatchSection: View {
    let entry: Entry
    private let guide = WatchGuide.shared

    var body: some View {
        if WatchGuide.key(entry) != nil {
            Section {
                switch guide.answer(for: entry) {
                case .available(let options): content(options)
                case .unavailable: Text("Ahora mismo no está en ninguna plataforma en España.").foregroundStyle(.secondary)
                case .failed: Text("No se ha podido consultar.").foregroundStyle(.secondary)
                case nil: ProgressView().frame(maxWidth: .infinity)
                }
            } header: {
                Text("Dónde verla")
            }
            .task(id: WatchGuide.key(entry)) { await guide.load(entry) }
        }
    }

    @ViewBuilder
    private func content(_ options: WatchOptions) -> some View {
        if !options.included.isEmpty { logos(options.included) }
        if !options.paid.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(options.included.isEmpty ? "Solo en alquiler o compra" : "También en alquiler o compra")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                logos(options.paid)
            }
        }
    }

    private func logos(_ providers: [WatchOptions.Provider]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(providers) { ProviderLogo(provider: $0, size: 40) }
            }
        }
        .scrollIndicators(.hidden)
    }
}

/// En una fila: los logos de las plataformas donde está incluida.
struct WatchLogos: View {
    let entry: Entry
    private let guide = WatchGuide.shared

    private var providers: [WatchOptions.Provider] {
        guard case .available(let options) = guide.answer(for: entry) else { return [] }
        return Array(options.included.prefix(5))
    }

    var body: some View {
        if !providers.isEmpty {
            HStack(spacing: 6) {
                ForEach(providers) { ProviderLogo(provider: $0, size: 24) }
            }
        }
    }
}

private struct ProviderLogo: View {
    let provider: WatchOptions.Provider
    let size: CGFloat

    var body: some View {
        AsyncImage(url: provider.logoURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Text(provider.name.prefix(1)).font(.system(size: size * 0.5, weight: .bold)).frame(width: size, height: size).background(.fill.tertiary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.22))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(provider.name)
    }
}

import SwiftUI

enum Theme {
    /// Un color por tipo de obra (claro, oscuro), de la paleta validada para daltonismo de Gastos.
    static func color(_ kind: MediaKind) -> Color {
        let pair: (UInt32, UInt32) = switch kind {
        case .movie: (0x257DE0, 0x338CED)
        case .series: (0x6A4CE2, 0x9887EF)
        case .book: (0x00B894, 0x00A888)
        case .theater: (0xF47230, 0xE76624)
        case .musical: (0xEE7FAC, 0xE24D8B)
        }
        return adaptive(pair.0, pair.1)
    }

    struct ShelfColors {
        let back, top, edge, text: Color
    }

    /// Colores de cada librería. Todas se oscurecen de noche, para que se lean encima el título y los botones del sistema.
    static func shelf(_ style: ShelfStyle) -> ShelfColors {
        switch style {
        case .automatic:
            ShelfColors(back: shelfBack, top: shelfTop, edge: shelfEdge, text: shelfText)
        case .oak:
            ShelfColors(back: adaptive(0xE8D2B0, 0x45331F), top: adaptive(0xC08F58, 0xB08552), edge: adaptive(0x94643A, 0x80582F), text: adaptive(0x4A2E17, 0xF1E2CB))
        case .walnut:
            ShelfColors(back: adaptive(0xB39270, 0x2B1D14), top: adaptive(0x6B4529, 0x6B4529), edge: adaptive(0x452A18, 0x452A18), text: adaptive(0x2B1A0E, 0xEBD9BF))
        case .white:
            ShelfColors(back: adaptive(0xE9EAEC, 0x2A2C30), top: adaptive(0xFFFFFF, 0xC9CCD1), edge: adaptive(0xD0D3D8, 0x9A9EA5), text: adaptive(0x3A3D42, 0xECEDEF))
        }
    }

    // Madera de la librería automática: roble claro de día y nogal de noche.
    static let shelfBack = adaptive(0xE8D2B0, 0x2B1D14)
    static let shelfTop = adaptive(0xC08F58, 0x6B4529)
    static let shelfEdge = adaptive(0x94643A, 0x452A18)
    static let shelfText = adaptive(0x4A2E17, 0xEBD9BF)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }

    /// Color de una nota: rojo para las bajas, ámbar para las medias, verde para las altas.
    static func color(score: Int) -> Color {
        switch score {
        case ..<5: Color(uiColor: UIColor(hex: 0xEC4647))
        case 5...6: Color(uiColor: UIColor(hex: 0xF2A600))
        default: Color(uiColor: UIColor(hex: 0x008A17))
        }
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Portada en proporción 2:3. Sin imagen, muestra el icono del tipo sobre su color.
struct CoverImage: View {
    let url: URL?
    let kind: MediaKind
    var width: CGFloat = 48
    @ScaledMetric private var scale = 1

    var body: some View {
        let width = width * scale
        let height = width * 1.5
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.color(kind).opacity(0.15)
                    Image(systemName: kind.symbol)
                        .font(.system(size: width * 0.4, weight: .semibold))
                        .foregroundStyle(Theme.color(kind))
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: width * 0.1))
        .overlay { RoundedRectangle(cornerRadius: width * 0.1).strokeBorder(.quaternary, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

/// La nota en un cuadrado de color, como en Filmaffinity.
struct ScoreBadge: View {
    let score: Int
    @ScaledMetric private var size = 30

    var body: some View {
        Text("\(score)")
            .font(.system(size: size * 0.5, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.color(score: score), in: .rect(cornerRadius: size * 0.22))
            .accessibilityLabel("Nota \(score) de 10")
    }
}

/// Elegir nota del 1 al 10. Tocar la nota elegida la quita.
struct RatingControl: View {
    @Binding var rating: Int?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...10, id: \.self) { score in
                let selected = rating == score
                let filled = (rating ?? 0) >= score
                Button {
                    rating = selected ? nil : score
                } label: {
                    Text("\(score)")
                        .font(.callout.weight(selected ? .bold : .regular))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(filled ? .white : .primary)
                        .background(
                            filled ? AnyShapeStyle(Theme.color(score: rating ?? score)) : AnyShapeStyle(.fill.tertiary),
                            in: .rect(cornerRadius: 6)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(score)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: rating)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Nota")
    }
}

struct KindLabel: View {
    let kind: MediaKind

    var body: some View {
        Label(kind.name, systemImage: kind.symbol)
            .labelStyle(.compact)
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.color(kind))
    }
}

/// Icono y texto juntos. En las listas, el estilo del sistema reserva al icono una columna ancha.
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title.lineLimit(1)
        }
    }
}

extension LabelStyle where Self == CompactLabelStyle {
    static var compact: CompactLabelStyle { CompactLabelStyle() }
}

extension View {
    /// Barra fija bajo el título, para los selectores. `background` es su fondo cuando pasa contenido por debajo.
    func topBar(background: some ShapeStyle = .bar, @ViewBuilder content: () -> some View) -> some View {
        modifier(TopBar(bar: content(), background: AnyShapeStyle(background)))
    }
}

/// Pone la barra encima del contenido y le deja sitio con un margen fijo. Con `safeAreaBar` o `safeAreaInset`, el título grande
/// y la barra se recolocan uno a otro en cada fotograma del scroll, y la pantalla tiembla.
private struct TopBar<Bar: View>: ViewModifier {
    let bar: Bar
    let background: AnyShapeStyle
    @State private var height: CGFloat = 0
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        content
            .contentMargins(.top, height, for: .scrollContent)
            .environment(\.topBarHeight, height)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 4 } action: { isScrolled = $1 }
            .overlay(alignment: .top) {
                bar
                    .frame(maxWidth: .infinity)
                    .background {
                        // Solo con contenido debajo: en reposo la barra va sobre el fondo de la pantalla.
                        Rectangle().fill(background).ignoresSafeArea(edges: .top)
                            .opacity(isScrolled ? 1 : 0)
                            .animation(.easeOut(duration: 0.15), value: isScrolled)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
    }
}

extension EnvironmentValues {
    /// Lo que tapa por arriba la barra de `topBar`.
    var topBarHeight: CGFloat {
        get { self[TopBarHeightKey.self] }
        set { self[TopBarHeightKey.self] = newValue }
    }
}

// A mano: la macro `@Entry` choca con el modelo `Entry`.
private struct TopBarHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

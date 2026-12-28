import SwiftUI

extension SpineColor {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    var textColor: Color { prefersDarkText ? Color(white: 0.1) : Color(white: 0.97) }
}

/// Lomo dibujado. Con `scale` crece todo a la vez, texto incluido, sin perder nitidez.
struct SpineFace: View {
    let book: SpineBook
    let color: SpineColor
    var scale: CGFloat = 1

    var body: some View {
        let width = book.thickness * scale
        let height = book.height * scale
        // El texto se lee de abajo arriba, como en los libros españoles.
        HStack(spacing: 8 * scale) {
            Text(book.title)
                .font(.system(size: 13 * scale, weight: .semibold, design: book.isCase ? .default : .serif))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !book.author.isEmpty {
                Text(book.author)
                    .font(.system(size: 9 * scale, weight: .medium))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.trailing)
                    .opacity(0.85)
                    .frame(maxWidth: height * 0.3, alignment: .trailing)
            }
        }
        .foregroundStyle(color.textColor)
        .padding(.leading, 15 * scale)
        // Arriba, las cajas llevan el icono del tipo.
        .padding(.trailing, (book.isCase ? 30 : 15) * scale)
        .padding(.vertical, 3 * scale)
        .frame(width: height, height: width)
        .rotationEffect(.degrees(-90))
        .frame(width: width, height: height)
        .background { color.color }
        .overlay {
            if book.isCase {
                VStack {
                    Image(systemName: book.kind.symbol)
                        .font(.system(size: 11 * scale, weight: .semibold))
                        .foregroundStyle(color.textColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24 * scale)
                        .background(color.textColor.opacity(0.18))
                    Spacer()
                }
            } else {
                VStack {
                    band
                    Spacer()
                    band
                }
                .padding(.vertical, 7 * scale)
            }
        }
        .overlay {
            // Curva del lomo: luz a la izquierda y sombra en los bordes.
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.35), location: 0),
                    .init(color: .white.opacity(0.18), location: 0.22),
                    .init(color: .clear, location: 0.55),
                    .init(color: .black.opacity(0.3), location: 1),
                ],
                startPoint: .leading, endPoint: .trailing
            )
        }
        .clipShape(.rect(cornerRadius: 2 * scale))
    }

    private var band: some View {
        Rectangle().fill(color.textColor.opacity(0.45)).frame(height: 1.5 * scale)
    }
}

/// Portada a tamaño grande. Sin imagen, una tapa de tela con el título y el autor.
struct CoverFace: View {
    let book: SpineBook
    let color: SpineColor
    let image: UIImage?
    let size: CGSize

    var body: some View {
        ZStack {
            color.color
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                VStack(spacing: 14) {
                    Text(book.title).font(.system(size: size.width * 0.12, weight: .bold, design: book.isCase ? .default : .serif)).lineLimit(5)
                    Text(book.author).font(.system(size: size.width * 0.065)).lineLimit(2).opacity(0.85)
                }
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .foregroundStyle(color.textColor)
                .padding(size.width * 0.1)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .leading) {
            // Pliegue de la tapa junto al lomo.
            LinearGradient(colors: [.black.opacity(0.3), .white.opacity(0.15), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: size.width * 0.07)
        }
        .clipShape(.rect(cornerRadii: .init(bottomTrailing: 5, topTrailing: 5)))
    }
}

/// Lomo y portada unidos por la arista. Con `turn` 0 se ve el lomo de frente y con 1, la portada.
struct TurningBook: View, Animatable {
    let book: SpineBook
    let color: SpineColor
    let image: UIImage?
    let scale: CGFloat
    let coverSize: CGSize
    var turn: Double

    var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }

    var body: some View {
        HStack(spacing: 0) {
            SpineFace(book: book, color: color, scale: scale)
                .overlay { Color.black.opacity(0.5 * min(max(turn, 0), 1)) }
                .rotation3DEffect(.degrees(-90 * min(turn, 0.99)), axis: (x: 0, y: 1, z: 0), anchor: .trailing, perspective: 0.4)
                .opacity(turn < 0.99 ? 1 : 0)
            CoverFace(book: book, color: color, image: image, size: coverSize)
                .overlay { Color.black.opacity(0.45 * min(max(1 - turn, 0), 1)) }
                .rotation3DEffect(.degrees(90 * (1 - max(turn, 0.01))), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.4)
                .opacity(turn > 0.01 ? 1 : 0)
        }
    }
}

/// Coloca el libro por la arista. Va animado paso a paso, como el giro: con `scaleEffect` y `position` sueltos,
/// si se pierden fotogramas el libro crece antes de empezar a girar.
struct HingePlacement: ViewModifier, Animatable {
    var hinge: CGPoint
    var scale: CGFloat
    let spineWidth: CGFloat
    let coverWidth: CGFloat

    var animatableData: AnimatablePair<CGPoint.AnimatableData, CGFloat> {
        get { AnimatablePair(hinge.animatableData, scale) }
        set {
            hinge.animatableData = newValue.first
            scale = newValue.second
        }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: UnitPoint(x: spineWidth / (spineWidth + coverWidth), y: 0.5))
            .position(x: hinge.x + (coverWidth - spineWidth) / 2, y: hinge.y)
    }
}

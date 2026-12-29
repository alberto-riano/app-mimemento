import SwiftUI

/// De cuándo a cuándo: dos hojas de calendario unidas por los días que pasaron y, debajo, el tramo marcado en cada año.
/// Al tocar una hoja se cambia su fecha.
struct ReadingTimeline: View {
    @Bindable var entry: Entry
    @State private var editing: PeriodEdge?

    /// Las obras que se empiezan un día y se terminan otro.
    static func applies(to entry: Entry) -> Bool {
        entry.status != .pending && (entry.kind == .book || entry.kind == .series)
    }

    static func title(for kind: MediaKind) -> String { kind == .book ? "Cuándo lo leí" : "Cuándo la vi" }

    private var color: Color { Theme.color(entry.kind) }

    var body: some View {
        let period = entry.readingPeriod
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                Button { editing = .start } label: {
                    CalendarLeaf(date: period?.start, caption: "Empezado", placeholder: "plus", color: color)
                }
                if entry.status == .inProgress {
                    ongoing(period)
                } else {
                    track(period)
                    endLeaf(period)
                }
            }
            .buttonStyle(.plain)

            // Con muchos años de por medio las barras no dicen nada.
            if let spans = period?.yearSpans(), spans.count <= 4 {
                VStack(spacing: 8) {
                    ForEach(spans) { YearBar(span: $0, color: color) }
                    MonthInitials()
                }
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .sheet(item: $editing) { PeriodDateEditor(entry: entry, edge: $0) }
    }

    /// Sin terminar no hay segunda hoja: solo los días que lleva.
    private func ongoing(_ period: ReadingPeriod?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let days = period?.days() {
                Text(days == 1 ? "Empezado hoy" : "Llevas \(days) días").font(.headline).monospacedDigit()
                Text("La fecha de fin se pone al terminar.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("¿Cuándo empezaste?").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 8)
        .padding(.top, 14)
    }

    private func track(_ period: ReadingPeriod?) -> some View {
        let days = period?.days()
        return VStack(spacing: 6) {
            Text(days.map { $0 == 1 ? "1 día" : "\($0) días" } ?? " ")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Line()
                .stroke(days == nil ? AnyShapeStyle(.quaternary) : AnyShapeStyle(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: days == nil ? [1, 8] : []))
                .frame(height: 3)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
    }

    @ViewBuilder private func endLeaf(_ period: ReadingPeriod?) -> some View {
        switch entry.status {
        case .finished:
            Button { editing = .end } label: {
                CalendarLeaf(date: period?.end, caption: "Terminado", placeholder: "plus", color: color)
            }
        case .pending, .inProgress, .abandoned:
            CalendarLeaf(date: nil, caption: "Sin terminar", placeholder: "xmark", color: color)
        }
    }
}

private enum PeriodEdge: String, Identifiable {
    case start, end
    var id: String { rawValue }
}

/// Hoja de calendario con mes, día y año. Sin fecha, un hueco con borde discontinuo.
private struct CalendarLeaf: View {
    let date: Date?
    let caption: String
    let placeholder: String
    let color: Color
    @ScaledMetric private var width = 68

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let date {
                    VStack(spacing: 0) {
                        Text(Format.month(date).uppercased())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3)
                            .background(color)
                        Text(date.formatted(.dateTime.day().locale(Format.locale)))
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .frame(maxHeight: .infinity)
                        Text(date.formatted(.dateTime.year().locale(Format.locale)))
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 5)
                    }
                    .background(.fill.tertiary)
                    .clipShape(.rect(cornerRadius: 12))
                } else {
                    Image(systemName: placeholder)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            RoundedRectangle(cornerRadius: 12).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        }
                }
            }
            .frame(width: width, height: width * 1.15)
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(caption): \(date.map(Format.date) ?? "sin fecha")")
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + 2, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX - 2, y: rect.midY))
        }
    }
}

/// Un año en doce tramos, con los días del periodo coloreados.
private struct YearBar: View {
    let span: ReadingPeriod.YearSpan
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Text(String(span.year)).font(.caption2).monospacedDigit().foregroundStyle(.secondary).frame(width: YearBar.labelWidth, alignment: .leading)
            GeometryReader { proxy in
                let width = max(proxy.size.width * (span.to - span.from), 8)
                let x = min(proxy.size.width * span.from, proxy.size.width - width)
                Capsule().fill(.fill.tertiary)
                Capsule().fill(color).frame(width: width).offset(x: x)
            }
            .frame(height: 8)
        }
    }

    static let labelWidth: CGFloat = 34
}

private struct MonthInitials: View {
    private static let initials = ["E", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    var body: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: YearBar.labelWidth, height: 1)
            HStack(spacing: 0) {
                ForEach(Self.initials.indices, id: \.self) { Text(Self.initials[$0]).frame(maxWidth: .infinity) }
            }
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.tertiary)
        }
    }
}

/// Calendario para poner, cambiar o quitar el inicio o el final.
private struct PeriodDateEditor: View {
    let entry: Entry
    let edge: PeriodEdge
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(entry: Entry, edge: PeriodEdge) {
        self.entry = entry
        self.edge = edge
        let current = edge == .start ? entry.startedAt : entry.finishedAt
        let range = Self.range(entry: entry, edge: edge)
        let suggested = current ?? (edge == .start ? entry.finishedAt : nil) ?? .now
        _date = State(initialValue: min(max(suggested, range.lowerBound), range.upperBound))
    }

    /// El inicio no puede ir después del final, ni el final antes del inicio.
    private static func range(entry: Entry, edge: PeriodEdge) -> ClosedRange<Date> {
        switch edge {
        case .start: return .distantPast...min(entry.status == .finished ? entry.finishedAt ?? .now : .now, .now)
        case .end: return min(entry.startedAt ?? .distantPast, .now)...Date.now
        }
    }

    private var hasDate: Bool { (edge == .start ? entry.startedAt : entry.finishedAt) != nil }

    var body: some View {
        NavigationStack {
            VStack {
                DatePicker("Fecha", selection: $date, in: Self.range(entry: entry, edge: edge), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                if hasDate {
                    Button("Quitar fecha", role: .destructive) { save(nil) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal)
            .navigationTitle(edge == .start ? "Empezado" : "Terminado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { save(date) } }
            }
        }
        .presentationDetents([.height(500), .large])
    }

    private func save(_ date: Date?) {
        withAnimation {
            switch edge {
            case .start: entry.startedAt = date
            case .end: entry.finishedAt = date
            }
        }
        dismiss()
    }
}

#Preview {
    let book = Entry(kind: .book, title: "Patria", status: .finished, creator: "Fernando Aramburu", length: 648)
    book.startedAt = Calendar.current.date(byAdding: .day, value: -400, to: .now)
    book.finishedAt = Calendar.current.date(byAdding: .day, value: -340, to: .now)
    return Form { Section(ReadingTimeline.title(for: .book)) { ReadingTimeline(entry: book) } }
}

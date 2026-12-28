import SwiftUI

/// Años en una fila y, al elegir uno, sus meses debajo. Al tocar otra vez lo elegido se quita.
struct DateFilterBar: View {
    @Binding var filter: DateFilter
    let entries: [Entry]

    var body: some View {
        let years = DateFilter.years(entries)
        let hasUndated = entries.contains { DateFilter.undated.includes($0) }
        if !years.isEmpty || hasUndated || filter != .all {
            VStack(spacing: 8) {
                row {
                    chip(DateFilter.all.title, .all, isOn: filter == .all)
                    // El año elegido sigue a la vista aunque ya no tenga nada.
                    ForEach(Set(years + [filter.year].compactMap { $0 }).sorted(by: >), id: \.self) { year in
                        chip(String(year), .year(year), isOn: filter.year == year)
                    }
                    if hasUndated || filter == .undated { chip(DateFilter.undated.title, .undated, isOn: filter == .undated) }
                }
                if let year = filter.year {
                    row {
                        ForEach(DateFilter.months(entries, year: year), id: \.month) { item in
                            let month = DateFilter.month(year: year, month: item.month)
                            chip("\(Format.monthName(item.month)) \(item.count)", month, isOn: filter == month, off: .year(year))
                                .accessibilityLabel("\(Format.monthName(item.month)), \(item.count)")
                        }
                    }
                    .transition(.opacity)
                }
            }
            .sensoryFeedback(.selection, trigger: filter)
        }
    }

    private func row(@ViewBuilder content: () -> some View) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8, content: content).padding(.horizontal)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ title: String, _ value: DateFilter, isOn: Bool, off: DateFilter = .all) -> some View {
        Button {
            withAnimation { filter = filter == value ? off : value }
        } label: {
            Text(title)
                .font(.subheadline.weight(isOn ? .semibold : .regular))
                .monospacedDigit()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.regularMaterial), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

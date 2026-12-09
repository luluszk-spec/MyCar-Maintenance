import Charts
import SwiftData
import SwiftUI

struct CostsView: View {
    private struct Entry: Identifiable {
        let year: Int
        let vehicle: Vehicle
        let total: Int
        var id: String { "\(year)-\(vehicle.stableId)" }
    }

    @Query(sort: \Vehicle.createdAt) private var vehicles: [Vehicle]
    @Query private var records: [MaintenanceRecord]

    var body: some View {
        NavigationStack {
            let entries = self.entries
            let years = Array(Set(entries.map(\.year))).sorted(by: >)
            List {
                Section {
                    LabeledContent("総整備費用") {
                        Text(yen(entries.reduce(0) { $0 + $1.total })).font(.title2.bold()).foregroundStyle(Color.primary)
                    }
                }
                if !entries.isEmpty {
                    Section("年別") { chart(entries, years: years) }
                }
                ForEach(years, id: \.self) { year in
                    let items = entries.filter { $0.year == year }.sorted { $0.total > $1.total }
                    Section {
                        ForEach(items) { item in
                            LabeledContent {
                                Text(yen(item.total))
                            } label: {
                                HStack {
                                    Circle().fill(color(item.vehicle)).frame(width: 10, height: 10).accessibilityHidden(true)
                                    Text(item.vehicle.displayName)
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text("\(String(year))年")
                            Spacer()
                            Text(yen(items.reduce(0) { $0 + $1.total }))
                        }
                        .font(.headline)
                    }
                }
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView("費用が記録された整備記録がまだありません", systemImage: "yensign.circle")
                }
            }
            .navigationTitle("コスト")
        }
    }

    /// The per-year sections below the chart serve as its legend and table view.
    private func chart(_ entries: [Entry], years: [Int]) -> some View {
        Chart(entries) { entry in
            BarMark(
                x: .value("年", String(entry.year)), y: .value("費用", entry.total), width: .fixed(24))
                .foregroundStyle(by: .value("車両", entry.vehicle.stableId))
                .accessibilityLabel("\(String(entry.year))年 \(entry.vehicle.name)")
                .accessibilityValue(yen(entry.total))
        }
        .chartXScale(domain: years.reversed().map { String($0) })
        .chartForegroundStyleScale(domain: vehicles.map(\.stableId), range: vehicles.map(color))
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel { if let amount = value.as(Int.self) { Text(yen(amount)) } }
            }
        }
        .chartScrollableAxes(years.count > 6 ? .horizontal : [])
        .chartXVisibleDomain(length: min(max(years.count, 1), 6))
        .frame(height: 200)
        .padding(.vertical, 8)
    }

    private var entries: [Entry] {
        vehicles.flatMap { vehicle in
            let costs = records.filter { $0.vehicle?.stableId == vehicle.stableId && $0.cost != nil }
            return Dictionary(grouping: costs) { Day.year($0.date) }
                .map { Entry(year: $0.key, vehicle: vehicle, total: $0.value.reduce(0) { $0 + ($1.cost ?? 0) }) }
        }
    }

    private func yen(_ amount: Int) -> String { "¥\(amount.grouped)" }

    /// Colorblind-checked hues in a fixed order, assigned by registration order.
    private static let palette: [(light: UInt, dark: UInt)] = [
        (0x257DE0, 0x338CED), (0xF47230, 0xE76624), (0x00B894, 0x00A888), (0xF2A600, 0xD28E05),
        (0xEE7FAC, 0xE24D8B), (0x008A17, 0x0AAC23), (0x6A4CE2, 0x9887EF), (0xEC4647, 0xEB6263),
    ]

    private func color(_ vehicle: Vehicle) -> Color {
        guard let index = vehicles.firstIndex(where: { $0.stableId == vehicle.stableId }),
              Self.palette.indices.contains(index) else { return .gray }
        let pair = Self.palette[index]
        return Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? pair.dark : pair.light
            return UIColor(
                red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

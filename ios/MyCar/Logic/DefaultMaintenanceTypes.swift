import Foundation
import SwiftData

/// Same list as the web app's src/lib/defaultMaintenanceTypes.ts.
enum DefaultMaintenanceTypes {
    static let all: [(name: String, kind: VehicleKind, km: Int?, months: Int?)] = [
        ("オイル交換", .car, 5000, 6),
        ("オイルフィルター交換", .car, 10_000, 12),
        ("車検", .car, nil, 24),
        ("タイヤ交換", .car, 30_000, 60),
        ("バッテリー交換", .car, nil, 36),
        ("ブレーキパッド交換", .car, 20_000, nil),
        ("ブレーキフルード交換", .car, nil, 24),
        ("冷却水（クーラント）交換", .car, nil, 24),
        ("エアフィルター交換", .car, 20_000, 12),
        ("スパークプラグ交換", .car, 20_000, nil),
        ("オイル交換", .motorcycle, 3000, 6),
        ("オイルフィルター交換", .motorcycle, 6000, 12),
        ("車検", .motorcycle, nil, 24),
        ("タイヤ交換", .motorcycle, 15_000, 36),
        ("バッテリー交換", .motorcycle, nil, 24),
        ("ブレーキパッド交換", .motorcycle, 10_000, nil),
        ("ブレーキフルード交換", .motorcycle, nil, 24),
        ("チェーン・スプロケット交換", .motorcycle, 15_000, nil),
        ("エアフィルター交換", .motorcycle, 10_000, 12),
        ("スパークプラグ交換", .motorcycle, 10_000, nil),
    ]

    /// Adds the defaults that are not present yet.
    static func insert(into context: ModelContext, now: Date = .now) throws {
        let existing = Set(try context.fetch(FetchDescriptor<MaintenanceType>()).map(DataHousekeeping.typeKey))
        for (index, item) in all.enumerated() {
            let type = MaintenanceType(
                name: item.name, kind: item.kind, intervalKm: item.km, intervalMonths: item.months)
            // Lists sort by createdAt, so space the timestamps to keep this order.
            type.createdAt = now.addingTimeInterval(Double(index) / 1000)
            if !existing.contains(DataHousekeeping.typeKey(type)) { context.insert(type) }
        }
        try context.save()
    }
}

import Foundation
import SwiftData

/// Types offered to a new user. Values are general guidance that suits most vehicles, erring on
/// the early side; users adjust them to their owner's manual. Items whose interval varies widely
/// between vehicles are check-only, so the app asks for a look instead of a fixed replacement.
/// Changing this list affects new users only: existing types are never overwritten.
enum DefaultMaintenanceTypes {
    struct Item {
        let name: String
        let kind: VehicleKind
        var km: Int?
        var months: Int?
        var checkOnly = false
    }

    static let all: [Item] = [
        .init(name: "オイル交換", kind: .car, km: 5000, months: 6),
        .init(name: "オイルフィルター交換", kind: .car, km: 10_000, months: 12),
        .init(name: "12ヶ月点検", kind: .car, months: 12),
        .init(name: "車検", kind: .car, months: 24),
        .init(name: "タイヤ空気圧", kind: .car, months: 1, checkOnly: true),
        .init(name: "タイヤローテーション", kind: .car, km: 10_000),
        .init(name: "タイヤ交換", kind: .car, km: 30_000, months: 60),
        .init(name: "バッテリー交換", kind: .car, months: 36),
        .init(name: "ブレーキパッド（前）", kind: .car, months: 12, checkOnly: true),
        .init(name: "ブレーキパッド（後）", kind: .car, months: 12, checkOnly: true),
        .init(name: "ブレーキフルード交換", kind: .car, months: 24),
        .init(name: "冷却水（クーラント）", kind: .car, months: 24, checkOnly: true),
        .init(name: "エアフィルター交換", kind: .car, km: 20_000, months: 12),
        .init(name: "エアコンフィルター交換", kind: .car, km: 15_000, months: 12),
        .init(name: "スパークプラグ交換", kind: .car, km: 100_000),
        .init(name: "ワイパーゴム交換", kind: .car, months: 12),
        .init(name: "オイル交換", kind: .motorcycle, km: 3000, months: 6),
        .init(name: "オイルフィルター交換", kind: .motorcycle, km: 6000, months: 12),
        .init(name: "12ヶ月点検", kind: .motorcycle, months: 12),
        .init(name: "車検", kind: .motorcycle, months: 24),
        .init(name: "タイヤ空気圧", kind: .motorcycle, months: 1, checkOnly: true),
        // The rear tyre wears about twice as fast as the front.
        .init(name: "タイヤ交換（前）", kind: .motorcycle, km: 20_000, months: 48),
        .init(name: "タイヤ交換（後）", kind: .motorcycle, km: 12_000, months: 48),
        .init(name: "チェーン清掃・注油・張り確認", kind: .motorcycle, km: 1000),
        .init(name: "チェーン・スプロケット交換", kind: .motorcycle, km: 20_000),
        .init(name: "バッテリー交換", kind: .motorcycle, months: 24),
        .init(name: "ブレーキパッド（前）", kind: .motorcycle, months: 12, checkOnly: true),
        .init(name: "ブレーキパッド（後）", kind: .motorcycle, months: 12, checkOnly: true),
        .init(name: "ブレーキフルード交換", kind: .motorcycle, months: 24),
        .init(name: "冷却水（クーラント）", kind: .motorcycle, months: 24, checkOnly: true),
        .init(name: "エアフィルター交換", kind: .motorcycle, km: 10_000, months: 12),
        .init(name: "スパークプラグ交換", kind: .motorcycle, km: 10_000),
    ]

    /// Adds the defaults that are not present yet.
    static func insert(into context: ModelContext, now: Date = .now) throws {
        let existing = Set(try context.fetch(FetchDescriptor<MaintenanceType>()).map(DataHousekeeping.typeKey))
        for (index, item) in all.enumerated() {
            let type = MaintenanceType(
                name: item.name, kind: item.kind, intervalKm: item.km, intervalMonths: item.months)
            type.isCheckOnly = item.checkOnly
            // Lists sort by createdAt, so space the timestamps to keep this order.
            type.createdAt = now.addingTimeInterval(Double(index) / 1000)
            if !existing.contains(DataHousekeeping.typeKey(type)) { context.insert(type) }
        }
        try context.save()
    }
}

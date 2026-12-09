import Foundation
import SwiftData

// CloudKit sync constraints: no unique attributes, every property is optional or
// has a default, every relationship is optional with an explicit inverse.

enum VehicleKind: String, CaseIterable, Identifiable {
    case car = "CAR"
    case motorcycle = "MOTORCYCLE"

    var id: String { rawValue }
    var label: String { self == .car ? "車" : "バイク" }
    var emoji: String { self == .car ? "🚗" : "🏍️" }
}

@Model
final class Vehicle {
    /// Identical on every synced device, unlike persistentModelID. Used to pick the same winner when merging duplicates.
    var stableId: String = UUID().uuidString
    /// cuid in the web app's database; nil for vehicles created on iOS.
    var legacyId: String?
    var name: String = ""
    var typeRaw: String = VehicleKind.car.rawValue
    var make: String?
    var modelName: String?
    var year: Int?
    var grade: String?
    var plateNumber: String?
    /// Calendar day, see `Day`.
    var purchaseDate: Date?
    var currentOdometer: Int = 0
    @Attribute(.externalStorage) var photoData: Data?
    var createdAt: Date = Date.now
    @Relationship(deleteRule: .cascade, inverse: \MaintenanceRecord.vehicle)
    var records: [MaintenanceRecord]?

    init(name: String = "", kind: VehicleKind = .car) {
        self.name = name
        self.typeRaw = kind.rawValue
    }

    var kind: VehicleKind {
        get { VehicleKind(rawValue: typeRaw) ?? .car }
        set { typeRaw = newValue.rawValue }
    }

    var displayName: String { "\(kind.emoji) \(name)" }
}

@Model
final class MaintenanceType {
    var stableId: String = UUID().uuidString
    var legacyId: String?
    var name: String = ""
    /// nil applies to every kind of vehicle.
    var vehicleTypeRaw: String?
    var intervalKm: Int?
    var intervalMonths: Int?
    var isCustom: Bool = false
    /// "都度確認": no countdown, only surfaces once the check period has elapsed.
    var isCheckOnly: Bool = false
    var createdAt: Date = Date.now
    @Relationship(deleteRule: .nullify, inverse: \MaintenanceRecord.maintenanceType)
    var records: [MaintenanceRecord]?

    init(name: String = "", kind: VehicleKind? = nil, intervalKm: Int? = nil, intervalMonths: Int? = nil) {
        self.name = name
        self.vehicleTypeRaw = kind?.rawValue
        self.intervalKm = intervalKm
        self.intervalMonths = intervalMonths
    }

    var kind: VehicleKind? {
        get { vehicleTypeRaw.flatMap(VehicleKind.init) }
        set { vehicleTypeRaw = newValue?.rawValue }
    }

    func applies(to kind: VehicleKind) -> Bool {
        vehicleTypeRaw == nil || vehicleTypeRaw == kind.rawValue
    }

    /// The web app creates its defaults with one shared timestamp; their cuids keep the original order.
    static let listOrder = [
        SortDescriptor(\MaintenanceType.createdAt),
        SortDescriptor(\MaintenanceType.legacyId, comparator: .lexical),
    ]

    var intervalLabel: String {
        if isCheckOnly {
            return intervalMonths.map { "都度確認（\($0)ヶ月ごと）" } ?? "都度確認"
        }
        let parts = [intervalKm.map { "\($0.grouped)km" }, intervalMonths.map { "\($0)ヶ月" }].compactMap { $0 }
        return parts.isEmpty ? "目安なし" : parts.joined(separator: " / ")
    }
}

@Model
final class MaintenanceRecord {
    var stableId: String = UUID().uuidString
    var legacyId: String?
    var vehicle: Vehicle?
    var maintenanceType: MaintenanceType?
    var customTitle: String?
    /// Copy of the type's name. Lets `DataHousekeeping` restore the link if the type
    /// was merged away on another device before this record finished syncing.
    var typeName: String?
    /// Same purpose as `typeName`, for imported vehicles.
    var vehicleLegacyId: String?
    /// Calendar day, see `Day`.
    var date: Date = Date.now
    var odometer: Int = 0
    var cost: Int?
    var memo: String?
    var createdAt: Date = Date.now

    init(date: Date = Day.today(), odometer: Int = 0) {
        self.date = date
        self.odometer = odometer
    }

    var title: String { maintenanceType?.name ?? customTitle ?? typeName ?? "（項目なし）" }

    /// Records sharing a key are collapsed into one history group.
    var groupKey: String { maintenanceType?.stableId ?? "custom:\(title)" }

    var detailLine: String {
        var parts = [Day.format(date), "\(odometer.grouped) km"]
        if let cost { parts.append("¥\(cost.grouped)") }
        return parts.joined(separator: " ・ ")
    }
}

enum AppSchema {
    static let models: [any PersistentModel.Type] = [Vehicle.self, MaintenanceType.self, MaintenanceRecord.self]
}

import Foundation
import SwiftData

/// Writes the same format as the web app's GET /api/export, so the file can be imported again.
/// Items keep their web id when they have one; items created on iOS use their stableId.
enum Exporter {
    private struct File: Encodable {
        struct User: Encodable { let email: String; let name: String? }
        struct TypeItem: Encodable {
            let id: String, name: String, vehicleType: String?
            let defaultIntervalKm: Int?, defaultIntervalMonths: Int?
            let isCustom: Bool, isCheckOnly: Bool, createdAt: Date
        }
        struct VehicleItem: Encodable {
            let id: String, name: String, type: String
            let make: String?, model: String?, year: Int?, grade: String?, plateNumber: String?
            let purchaseDate: Date?, currentOdometer: Int, photoUrl: String?, createdAt: Date
        }
        struct RecordItem: Encodable {
            let id: String, vehicleId: String, maintenanceTypeId: String?, customTitle: String?
            let date: Date, odometer: Int, cost: Int?, memo: String?, createdAt: Date
        }
        struct Summary: Encodable { let vehicleCount: Int, maintenanceTypeCount: Int, recordCount: Int, totalCost: Int }

        let formatVersion = 1
        let exportedAt: Date
        /// The app has no account; an empty email marks a file written by the app.
        let user = User(email: "", name: nil)
        let maintenanceTypes: [TypeItem]
        let vehicles: [VehicleItem]
        let records: [RecordItem]
        let summary: Summary
    }

    static func exportId(legacyId: String?, stableId: String) -> String { legacyId ?? stableId }

    @MainActor
    static func data(from context: ModelContext, now: Date = .now) throws -> Data {
        let types = try context.fetch(FetchDescriptor<MaintenanceType>(sortBy: MaintenanceType.listOrder))
        let vehicles = try context.fetch(FetchDescriptor<Vehicle>(sortBy: [SortDescriptor(\.createdAt)]))
        let records = try context.fetch(FetchDescriptor<MaintenanceRecord>(sortBy: [SortDescriptor(\.date), SortDescriptor(\.stableId)]))
            .filter { $0.vehicle != nil }

        let file = File(
            exportedAt: now,
            maintenanceTypes: types.map {
                .init(id: exportId(legacyId: $0.legacyId, stableId: $0.stableId), name: $0.name,
                      vehicleType: $0.vehicleTypeRaw, defaultIntervalKm: $0.intervalKm,
                      defaultIntervalMonths: $0.intervalMonths, isCustom: $0.isCustom,
                      isCheckOnly: $0.isCheckOnly, createdAt: $0.createdAt)
            },
            vehicles: vehicles.map {
                .init(id: exportId(legacyId: $0.legacyId, stableId: $0.stableId), name: $0.name, type: $0.typeRaw,
                      make: $0.make, model: $0.modelName, year: $0.year, grade: $0.grade, plateNumber: $0.plateNumber,
                      purchaseDate: $0.purchaseDate, currentOdometer: $0.currentOdometer,
                      photoUrl: $0.photoData.map { "data:image/jpeg;base64,\($0.base64EncodedString())" },
                      createdAt: $0.createdAt)
            },
            records: records.map { record in
                let vehicle = record.vehicle!
                return .init(
                    id: exportId(legacyId: record.legacyId, stableId: record.stableId),
                    vehicleId: exportId(legacyId: vehicle.legacyId, stableId: vehicle.stableId),
                    maintenanceTypeId: record.maintenanceType.map { exportId(legacyId: $0.legacyId, stableId: $0.stableId) },
                    customTitle: record.maintenanceType == nil ? record.customTitle ?? record.typeName : nil,
                    date: record.date, odometer: record.odometer, cost: record.cost, memo: record.memo,
                    createdAt: record.createdAt)
            },
            summary: .init(
                vehicleCount: vehicles.count, maintenanceTypeCount: types.count, recordCount: records.count,
                totalCost: records.reduce(0) { $0 + ($1.cost ?? 0) }))

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    /// mycar-export-YYYYMMDD.json, dated in the device's timezone like the web app's Tokyo date.
    static func filename(now: Date = .now) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: now)
        return String(format: "mycar-export-%04d%02d%02d.json", c.year!, c.month!, c.day!)
    }
}

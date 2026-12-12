import Foundation
import SwiftData

/// File produced by the web app's GET /api/export.
struct ExportFile: Decodable {
    struct User: Decodable { let email: String; let name: String? }
    struct TypeItem: Decodable {
        let id: String, name: String, vehicleType: String?
        let defaultIntervalKm: Int?, defaultIntervalMonths: Int?
        let isCustom: Bool, isCheckOnly: Bool, createdAt: Date
    }
    struct VehicleItem: Decodable {
        let id: String, name: String, type: String
        let make: String?, model: String?, year: Int?, grade: String?, plateNumber: String?
        let purchaseDate: Date?, currentOdometer: Int, photoUrl: String?, createdAt: Date
    }
    struct RecordItem: Decodable {
        let id: String, vehicleId: String, maintenanceTypeId: String?, customTitle: String?
        let date: Date, odometer: Int, cost: Int?, memo: String?, createdAt: Date
    }
    struct Summary: Decodable, Equatable {
        var vehicleCount: Int, maintenanceTypeCount: Int, recordCount: Int, totalCost: Int
    }

    let formatVersion: Int
    let exportedAt: Date
    let user: User
    let maintenanceTypes: [TypeItem]
    let vehicles: [VehicleItem]
    let records: [RecordItem]
    let summary: Summary

    static func decode(_ data: Data) throws -> ExportFile {
        struct Header: Decodable { let formatVersion: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = parseDate(text) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(text)")
        }
        guard let header = try? decoder.decode(Header.self, from: data) else { throw ImportError.notAnExport }
        guard header.formatVersion == 1 else { throw ImportError.unsupportedVersion(header.formatVersion) }
        do { return try decoder.decode(ExportFile.self, from: data) } catch { throw ImportError.notAnExport }
    }

    /// ISO 8601 with or without fractional seconds.
    static func parseDate(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }
}

enum ImportError: LocalizedError, Equatable {
    case notAnExport
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .notAnExport: "Web版のエクスポートファイルとして読み込めませんでした"
        case .unsupportedVersion(let version): "未対応のファイル形式です（バージョン\(version)）。アプリを更新してください"
        }
    }
}

struct ImportResult {
    let expected: ExportFile.Summary
    let actual: ExportFile.Summary
    var created = 0
    var updated = 0
    /// Records whose vehicle is missing from the file.
    var skippedRecords = 0
    /// Photos that could not be decoded.
    var skippedPhotos = 0

    var matches: Bool { expected == actual && skippedRecords == 0 && skippedPhotos == 0 }
}

enum Importer {
    /// Idempotent: items already imported (same legacyId) are overwritten with the file's values.
    @MainActor
    static func run(_ file: ExportFile, in context: ModelContext) throws -> ImportResult {
        do {
            return try apply(file, in: context)
        } catch {
            context.rollback()
            throw error
        }
    }

    @MainActor
    private static func apply(_ file: ExportFile, in context: ModelContext) throws -> ImportResult {
        var created = 0, updated = 0, skippedRecords = 0, skippedPhotos = 0

        func upsert<Model: PersistentModel>(
            _ id: String, _ index: inout [String: Model], make: () -> Model
        ) -> Model {
            if let existing = index[id] { updated += 1; return existing }
            let model = make()
            context.insert(model)
            index[id] = model
            created += 1
            return model
        }

        var types = byImportId(try context.fetch(FetchDescriptor<MaintenanceType>())) { $0.legacyId ?? $0.stableId }
        for item in file.maintenanceTypes {
            let type = upsert(item.id, &types) { MaintenanceType() }
            type.legacyId = item.id
            type.name = item.name
            type.vehicleTypeRaw = item.vehicleType
            type.intervalKm = item.defaultIntervalKm
            type.intervalMonths = item.defaultIntervalMonths
            type.isCustom = item.isCustom
            type.isCheckOnly = item.isCheckOnly
            type.createdAt = item.createdAt
        }

        var vehicles = byImportId(try context.fetch(FetchDescriptor<Vehicle>())) { $0.legacyId ?? $0.stableId }
        for item in file.vehicles {
            let vehicle = upsert(item.id, &vehicles) { Vehicle() }
            vehicle.legacyId = item.id
            vehicle.name = item.name
            vehicle.typeRaw = item.type
            vehicle.make = item.make
            vehicle.modelName = item.model
            vehicle.year = item.year
            vehicle.grade = item.grade
            vehicle.plateNumber = item.plateNumber
            vehicle.purchaseDate = item.purchaseDate
            vehicle.currentOdometer = item.currentOdometer
            vehicle.createdAt = item.createdAt
            if let url = item.photoUrl {
                if let photo = decodeDataURL(url) { vehicle.photoData = photo } else { skippedPhotos += 1 }
            } else {
                vehicle.photoData = nil
            }
        }

        var records = byImportId(try context.fetch(FetchDescriptor<MaintenanceRecord>())) { $0.legacyId ?? $0.stableId }
        for item in file.records {
            guard let vehicle = vehicles[item.vehicleId] else { skippedRecords += 1; continue }
            let record = upsert(item.id, &records) { MaintenanceRecord() }
            let type = item.maintenanceTypeId.flatMap { types[$0] }
            record.legacyId = item.id
            record.vehicle = vehicle
            record.vehicleLegacyId = item.vehicleId
            record.maintenanceType = type
            record.typeName = type?.name
            record.customTitle = item.customTitle
            record.date = item.date
            record.odometer = item.odometer
            record.cost = item.cost
            record.memo = item.memo
            record.createdAt = item.createdAt
        }

        try context.save()
        try DataHousekeeping.run(in: context)

        return ImportResult(
            expected: file.summary, actual: try summarize(file, in: context),
            created: created, updated: updated, skippedRecords: skippedRecords, skippedPhotos: skippedPhotos)
    }

    /// Counts what is actually stored for the items in the file, ignoring data created on iOS.
    @MainActor
    private static func summarize(_ file: ExportFile, in context: ModelContext) throws -> ExportFile.Summary {
        let typeIds = Set(file.maintenanceTypes.map(\.id))
        let vehicleIds = Set(file.vehicles.map(\.id))
        let recordIds = Set(file.records.map(\.id))
        func stored(_ id: String?, in ids: Set<String>) -> Bool { id.map(ids.contains) ?? false }

        let records = try context.fetch(FetchDescriptor<MaintenanceRecord>())
            .filter { stored($0.legacyId, in: recordIds) && $0.vehicle != nil }
        return .init(
            vehicleCount: try context.fetch(FetchDescriptor<Vehicle>()).count { stored($0.legacyId, in: vehicleIds) },
            maintenanceTypeCount: try context.fetch(FetchDescriptor<MaintenanceType>())
                .count { stored($0.legacyId, in: typeIds) },
            recordCount: records.count,
            totalCost: records.reduce(0) { $0 + ($1.cost ?? 0) })
    }

    /// Web items match by their web id; items created on iOS match by the stableId the app exports for them.
    private static func byImportId<Model>(_ models: [Model], _ id: (Model) -> String) -> [String: Model] {
        Dictionary(models.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
    }

    static func decodeDataURL(_ url: String) -> Data? {
        guard url.hasPrefix("data:image/"), let range = url.range(of: ";base64,") else { return nil }
        return Data(base64Encoded: String(url[range.upperBound...]), options: .ignoreUnknownCharacters)
    }
}

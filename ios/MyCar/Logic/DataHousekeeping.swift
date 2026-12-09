import Foundation
import SwiftData

/// Cleans up after iCloud sync. Two devices can each create the default types, or import the
/// same file, before they have seen each other's data; CloudKit cannot enforce uniqueness.
///
/// Every device must choose the same survivor, otherwise two devices could delete each other's
/// copy. The choice therefore depends only on synced values.
enum DataHousekeeping {
    static func typeKey(_ type: MaintenanceType) -> String { "\(type.vehicleTypeRaw ?? "")|\(type.name)" }

    static func run(in context: ModelContext) throws {
        try mergeTypes(in: context)
        try mergeVehicles(in: context)
        try repairAndMergeRecords(in: context)
        if context.hasChanges { try context.save() }
    }

    /// Types with different legacyIds were separate items in the web app and stay separate.
    private static func mergeTypes(in context: ModelContext) throws {
        let types = try context.fetch(FetchDescriptor<MaintenanceType>())
        func merge(_ losers: ArraySlice<MaintenanceType>, into winner: MaintenanceType) {
            for loser in losers {
                for record in loser.records ?? [] { record.maintenanceType = winner }
                context.delete(loser)
            }
        }

        var survivors = types.filter { $0.legacyId == nil }
        for group in Dictionary(grouping: types.filter { $0.legacyId != nil }, by: \.legacyId).values {
            let sorted = group.sorted { $0.stableId < $1.stableId }
            merge(sorted.dropFirst(), into: sorted[0])
            survivors.append(sorted[0])
        }
        for group in Dictionary(grouping: survivors, by: typeKey).values where group.count > 1 {
            let sorted = group.sorted {
                if ($0.legacyId == nil) != ($1.legacyId == nil) { return $0.legacyId != nil }
                return ($0.createdAt, $0.stableId) < ($1.createdAt, $1.stableId)
            }
            merge(sorted.dropFirst().filter { $0.legacyId == nil }[...], into: sorted[0])
        }
    }

    private static func mergeVehicles(in context: ModelContext) throws {
        let vehicles = try context.fetch(FetchDescriptor<Vehicle>()).filter { $0.legacyId != nil }
        for group in Dictionary(grouping: vehicles, by: \.legacyId).values where group.count > 1 {
            let sorted = group.sorted { $0.stableId < $1.stableId }
            for loser in sorted.dropFirst() {
                for record in loser.records ?? [] { record.vehicle = sorted[0] }
                // Persist the move first so the cascade rule cannot take the records with it.
                try context.save()
                context.delete(loser)
            }
        }
    }

    private static func repairAndMergeRecords(in context: ModelContext) throws {
        let records = try context.fetch(FetchDescriptor<MaintenanceRecord>())
        let vehicles = try context.fetch(FetchDescriptor<Vehicle>())
        let types = try context.fetch(FetchDescriptor<MaintenanceType>())

        for record in records {
            if record.vehicle == nil, let id = record.vehicleLegacyId {
                record.vehicle = vehicles.first { $0.legacyId == id }
            }
            if let type = record.maintenanceType {
                if record.typeName != type.name { record.typeName = type.name }
            } else if record.customTitle == nil, let name = record.typeName, let kind = record.vehicle?.kind {
                record.maintenanceType = types.first { $0.name == name && $0.applies(to: kind) }
            }
        }

        for group in Dictionary(grouping: records.filter { $0.legacyId != nil }, by: \.legacyId).values {
            for loser in group.sorted(by: { $0.stableId < $1.stableId }).dropFirst() { context.delete(loser) }
        }
    }
}

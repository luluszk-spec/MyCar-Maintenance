import SwiftData
import XCTest
@testable import MyCar

/// Guards against shipping a model change that the Production CloudKit schema does not know about.
///
/// TestFlight and App Store builds sync against the Production environment, which only accepts
/// fields that were deployed from Development. A new or renamed property makes every save fail
/// with "Failed to modify some records" until the schema is deployed.
///
/// When this test fails because you changed a model:
/// 1. Add the new field in CloudKit Console (Development) or run the app with
///    MYCAR_INIT_CLOUDKIT_SCHEMA=1 (see ios/README.md).
/// 2. Deploy Schema Changes to Production.
/// 3. Only then update `deployedSchema` below to match.
///
/// Removing or renaming a property is not possible in Production; keep the old one instead.
final class CloudKitSchemaSnapshotTests: XCTestCase {
    /// Properties that exist in the Production CloudKit schema (as CD_<name>), last deployed 2026-12-24.
    private let deployedSchema: [String: Set<String>] = [
        "Vehicle": [
            "stableId", "legacyId", "name", "typeRaw", "make", "modelName", "year", "grade",
            "plateNumber", "purchaseDate", "photoData", "currentOdometer", "createdAt", "records",
        ],
        "MaintenanceType": [
            "stableId", "legacyId", "name", "vehicleTypeRaw", "intervalKm", "intervalMonths",
            "isCustom", "isCheckOnly", "isHidden", "createdAt", "records",
        ],
        "MaintenanceRecord": [
            "stableId", "legacyId", "vehicle", "maintenanceType", "customTitle", "typeName",
            "vehicleLegacyId", "date", "odometer", "cost", "memo", "createdAt",
        ],
    ]

    func testModelsMatchDeployedCloudKitSchema() {
        let schema = Schema(AppSchema.models)
        var current: [String: Set<String>] = [:]
        for entity in schema.entities {
            current[entity.name] = Set(entity.attributes.map(\.name)).union(entity.relationships.map(\.name))
        }

        XCTAssertEqual(Set(current.keys), Set(deployedSchema.keys), "Model types changed. Deploy the CloudKit schema first.")
        for (name, properties) in current {
            let deployed = deployedSchema[name] ?? []
            let added = properties.subtracting(deployed).sorted()
            let removed = deployed.subtracting(properties).sorted()
            XCTAssertTrue(
                added.isEmpty,
                "\(name) has properties not in Production CloudKit: \(added). Deploy the schema, then update this snapshot.")
            XCTAssertTrue(
                removed.isEmpty,
                "\(name) dropped properties \(removed). Production CloudKit fields cannot be removed; keep them in the model.")
        }
    }
}

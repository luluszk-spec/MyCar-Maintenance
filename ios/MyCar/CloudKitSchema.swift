#if DEBUG
import CoreData
import SwiftData

/// Creates every record type and field in CloudKit's development environment. Without this,
/// fields that were never filled in during development would be missing after the schema is
/// deployed to production, which is what TestFlight builds use.
///
/// Run once per schema change on a device signed in to iCloud, with the environment variable
/// MYCAR_INIT_CLOUDKIT_SCHEMA=1, then deploy the schema in the CloudKit Console.
enum CloudKitSchema {
    static func initialize() {
        do {
            let url = FileManager.default.temporaryDirectory.appending(path: "schema-\(UUID().uuidString).store")
            let description = NSPersistentStoreDescription(url: url)
            description.cloudKitContainerOptions = .init(containerIdentifier: AppStore.cloudContainerId)
            description.shouldAddStoreAsynchronously = false
            guard let model = NSManagedObjectModel.makeManagedObjectModel(for: AppSchema.models) else { return }
            let container = NSPersistentCloudKitContainer(name: "MyCar", managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            if let loadError { throw loadError }
            try container.initializeCloudKitSchema()
            for store in container.persistentStoreCoordinator.persistentStores {
                try container.persistentStoreCoordinator.remove(store)
            }
            print("CloudKit schema initialized")
        } catch {
            print("CloudKit schema initialization failed: \(error)")
        }
    }
}
#endif

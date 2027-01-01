import Foundation
import SwiftData

/// One on-device store shared by the app and the Shortcuts action.
@MainActor
enum AppDatabase {
    static let container: ModelContainer = {
        let schema = Schema([
            Account.self,
            LedgerEntry.self,
            EntryCategory.self,
            Person.self,
            MerchantRule.self,
            ProcessedMessage.self,
        ])
        do {
            // Without `groupContainer: .none`, SwiftData would look for the database in the widget's app
            // group and start an empty one there, leaving everything recorded so far behind.
            let configuration = ModelConfiguration(schema: schema, groupContainer: .none)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            Seeder.seedIfNeeded(container.mainContext)
            return container
        } catch {
            fatalError("Could not open the database: \(error)")
        }
    }()
}

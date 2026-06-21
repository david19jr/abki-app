//
//  BudgetKillerApp.swift
//  BudgetKiller
//

import SwiftUI
import SwiftData

// MARK: - Preview store naming (nonisolated — safe for default parameter values)
private enum PreviewStoreConfiguration {
    nonisolated static let defaultName = "BudgetKillerPreviewStore"
}

// MARK: - Shared SwiftData Schema
@MainActor
private enum AppModelSchema {
    static let schema = Schema([
        RevenueStream.self,
        ExpenseStream.self,
        UserProfileSettings.self,
        AIVaultRecord.self
    ])

    static let previewStoreName = PreviewStoreConfiguration.defaultName

    static func makeContainer(inMemoryOnly: Bool) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemoryOnly
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    @MainActor
    static func makePreviewContainer(
        named storeName: String = PreviewStoreConfiguration.defaultName
    ) throws -> ModelContainer {
        let configuration = ModelConfiguration(storeName, schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    static func seedDefaultSettingsIfNeeded(in container: ModelContainer) {
        let context = container.mainContext
        var descriptor = FetchDescriptor<UserProfileSettings>()
        descriptor.fetchLimit = 1
        let existingCount = (try? context.fetchCount(descriptor)) ?? 0
        if existingCount == 0 {
            context.insert(UserProfileSettings())
            try? context.save()
        }
    }
}

// MARK: - Preview-only in-memory container
@MainActor
enum PreviewModelContainer {
    private static var cachedContainer: ModelContainer?

    static var shared: ModelContainer {
        if let cachedContainer {
            return cachedContainer
        }
        let container = bootstrapContainer()
        cachedContainer = container
        return container
    }

    private static func bootstrapContainer() -> ModelContainer {
        if let cachedContainer {
            return cachedContainer
        }

        do {
            let container = try AppModelSchema.makePreviewContainer()
            AppModelSchema.seedDefaultSettingsIfNeeded(in: container)
            return container
        } catch {
            print("Preview ModelContainer bootstrap failed: \(error). Attempting graceful recovery.")

            if let cachedContainer {
                return cachedContainer
            }

            do {
                let fallbackName = "\(AppModelSchema.previewStoreName)-\(UUID().uuidString)"
                let fallback = try AppModelSchema.makePreviewContainer(named: fallbackName)
                AppModelSchema.seedDefaultSettingsIfNeeded(in: fallback)
                return fallback
            } catch {
                print("Preview ModelContainer fallback failed: \(error). Using emergency in-memory store.")
                let emergencyStoreName = "BudgetKillerPreviewEmergency-\(UUID().uuidString)"
                let emergencyConfig = ModelConfiguration(
                    emergencyStoreName,
                    schema: AppModelSchema.schema,
                    isStoredInMemoryOnly: true
                )
                if let emergency = try? ModelContainer(
                    for: AppModelSchema.schema,
                    configurations: [emergencyConfig]
                ) {
                    AppModelSchema.seedDefaultSettingsIfNeeded(in: emergency)
                    return emergency
                }

                if let cachedContainer {
                    return cachedContainer
                }

                if let lastResort = try? AppModelSchema.makePreviewContainer(
                    named: "BudgetKillerPreviewLastResort-\(UUID().uuidString)"
                ) {
                    AppModelSchema.seedDefaultSettingsIfNeeded(in: lastResort)
                    return lastResort
                }

                preconditionFailure("Unable to create any preview ModelContainer.")
            }
        }
    }

    static var defaultSettings: UserProfileSettings {
        let container = shared
        if let settings = try? container.mainContext.fetch(FetchDescriptor<UserProfileSettings>()).first {
            return settings
        }
        let settings = UserProfileSettings()
        container.mainContext.insert(settings)
        try? container.mainContext.save()
        return settings
    }
}

@main
struct BudgetKillerApp: App {
    let sharedModelContainer: ModelContainer

    @MainActor
    init() {
        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
            sharedModelContainer = PreviewModelContainer.shared
        } else {
            do {
                sharedModelContainer = try AppModelSchema.makeContainer(inMemoryOnly: false)
                AppModelSchema.seedDefaultSettingsIfNeeded(in: sharedModelContainer)
            } catch {
                fatalError("Could not create ModelContainer: \(error)")
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }
}

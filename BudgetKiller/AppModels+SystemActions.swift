//
//  AppModels+SystemActions.swift
//  BudgetKiller
//

import AppIntents
import Foundation
import SwiftData

// MARK: - System Action Background Model Access

enum ABKISystemModelAccess {
    static let schema = Schema([
        RevenueStream.self,
        ExpenseStream.self,
        UserProfileSettings.self,
        AIVaultRecord.self,
    ])

    static func makeSharedContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    @MainActor
    static func fetchUserSettings(from context: ModelContext) throws -> UserProfileSettings? {
        var descriptor = FetchDescriptor<UserProfileSettings>()
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @MainActor
    static func currentMonthAnchor(calendar: Calendar = .current) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
    }
}

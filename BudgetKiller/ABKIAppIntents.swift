//
//  ABKIAppIntents.swift
//  BudgetKiller
//

import AppIntents

// MARK: - Master App Intent

struct LogTransactionIntent: AppIntent {
    static var title: LocalizedStringResource = "Log AI Vault Financial Entry"

    static var description = IntentDescription(
        "Securely log a budget entry into ABKI using natural language.",
        categoryName: "Financial Logging"
    )

    @Parameter(title: "Transaction Phrase")
    var phrase: String

    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        let didLog = try await MainActor.run {
            try ABKIIntentBridge.processSystemPhrase(phrase)
        }

        if didLog {
            return .result(dialog: "ABKI securely logged your entry via system action.")
        }

        return .result(
            dialog: "ABKI could not complete that system action yet. Open AI Vault to provide any missing transaction details."
        )
    }
}

// MARK: - App Shortcuts Provider

struct ABKIAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogTransactionIntent(),
            phrases: [
                "Log transaction in \(.applicationName)",
                "Add budget entry in \(.applicationName)",
                "Log AI vault entry in \(.applicationName)",
            ],
            shortTitle: "Log Vault Entry",
            systemImageName: "plus.circle.fill"
        )
    }
}

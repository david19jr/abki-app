//
//  LedgerCSVExportEngine.swift
//  BudgetKiller
//

import Foundation
import UIKit

enum LedgerCSVExportEngine {
    private static let header = "Date,Type,Category,Subcategory,Amount,Cadence"

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private struct LedgerRow: Comparable {
        let date: Date
        let line: String

        static func < (lhs: LedgerRow, rhs: LedgerRow) -> Bool {
            if lhs.date != rhs.date {
                return lhs.date < rhs.date
            }
            return lhs.line < rhs.line
        }
    }

    static func generateLedgerCSV(
        profile: UserProfileSettings,
        revenueStreams: [RevenueStream],
        expenseStreams: [ExpenseStream]
    ) -> String {
        let profileID = profile.id
        let revenues = revenueStreams.filter { $0.ownerProfile?.id == profileID }
        let expenses = expenseStreams.filter { $0.ownerProfile?.id == profileID }

        var rows: [LedgerRow] = []

        for stream in revenues {
            let fields = [
                formatDate(stream.startDate),
                escapeCSV(String(localized: "action.income")),
                escapeCSV(stream.sourceType.localizedTitle),
                escapeCSV(stream.name),
                formatAmount(stream.grossAmount),
                escapeCSV(cadenceLabel(cadence: stream.cadence, frequency: stream.frequency)),
            ]
            rows.append(LedgerRow(date: stream.startDate, line: fields.joined(separator: ",")))
        }

        for stream in expenses {
            let fields = [
                formatDate(stream.startDate),
                escapeCSV(String(localized: "action.expense")),
                escapeCSV(stream.mainCategory.localizedTitle),
                escapeCSV(
                    ExpenseSubCategory.localizedTitle(
                        stored: stream.subCategory,
                        in: stream.mainCategory
                    )
                ),
                formatAmount(stream.amount),
                escapeCSV(cadenceLabel(cadence: stream.cadence, frequency: stream.frequency)),
            ]
            rows.append(LedgerRow(date: stream.startDate, line: fields.joined(separator: ",")))
        }

        rows.sort()
        var lines = [header]
        lines.append(contentsOf: rows.map(\.line))
        return lines.joined(separator: "\n") + "\n"
    }

    static func writeTemporaryCSVFile(csv: String, fileName: String = "BudgetKiller-Ledger.csv") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func formatDate(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    private static func formatAmount(_ amount: Double) -> String {
        String(format: "%.2f", amount)
    }

    private static func cadenceLabel(cadence: CashCadence, frequency: RecurrenceFrequency) -> String {
        if cadence == .recurring {
            return "\(cadence.localizedTitle) (\(frequency.localizedTitle))"
        }
        return cadence.localizedTitle
    }

    private static func escapeCSV(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") else {
            return value
        }
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}

enum ShareSheetPresenter {
    static func present(activityItems: [Any]) {
        guard let presenter = topMostViewController() else { return }

        let controller = UIActivityViewController(
            activityItems: activityItems,
            applicationActivities: nil
        )

        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 0,
                height: 0
            )
            popover.permittedArrowDirections = []
        }

        presenter.present(controller, animated: true)
    }

    private static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }

        guard let window = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first,
              var controller = window.rootViewController
        else {
            return nil
        }

        while let presented = controller.presentedViewController {
            controller = presented
        }

        return controller
    }
}

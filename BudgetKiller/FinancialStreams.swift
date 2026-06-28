import Foundation
import SwiftData

// MARK: - Core Financial Revenue Stream Model
@Model
final class RevenueStream {
    @Attribute(.unique) var id: String = UUID().uuidString
    var name: String = ""
    var sourceType: RevenueSourceType = RevenueSourceType.salary
    var grossAmount: Double = 0.0
    var isTaxed: Bool = false
    var taxPercentage: Double = 0.0
    var cadence: CashCadence = CashCadence.oneTime
    var frequency: RecurrenceFrequency = RecurrenceFrequency.monthly

    // TIMELINE LIFECYCLE TRACKERS
    var startDate: Date = Date()
    var endDate: Date? // Nil means this stream runs infinitely into the future

    // AI Vault ledger attribution
    var isAIGenerated: Bool = false
    var aiSourcePhrase: String = ""

    var ownerProfile: UserProfileSettings?

    init(
        id: String = UUID().uuidString,
        name: String,
        sourceType: RevenueSourceType,
        grossAmount: Double,
        isTaxed: Bool,
        taxPercentage: Double,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        startDate: Date = Date(),
        endDate: Date? = nil,
        isAIGenerated: Bool = false,
        aiSourcePhrase: String = "",
        ownerProfile: UserProfileSettings? = nil
    ) {
        self.id = id
        self.name = name
        self.sourceType = sourceType
        self.grossAmount = grossAmount
        self.isTaxed = isTaxed
        self.taxPercentage = taxPercentage
        self.cadence = cadence
        self.frequency = frequency
        self.startDate = startDate
        self.endDate = endDate
        self.isAIGenerated = isAIGenerated
        self.aiSourcePhrase = aiSourcePhrase
        self.ownerProfile = ownerProfile
    }

    // Calculated net amount for the native period execution
    var netPeriodAmount: Double {
        if isTaxed {
            return grossAmount * (1.0 - taxPercentage)
        }
        return grossAmount
    }

    // Normalized calculation value weight adjusted exactly to a 1-Month window block
    var normalizedMonthlyAmount: Double {
        guard cadence == .recurring else {
            return netPeriodAmount // One-time weights drop raw into the current active month
        }

        switch frequency {
        case .weekly:
            return netPeriodAmount * 4.3333 // Average weeks per month conversion factor
        case .biWeekly:
            return netPeriodAmount * 2.1666
        case .monthly:
            return netPeriodAmount
        case .yearly:
            return netPeriodAmount / 12.0
        }
    }
}

// MARK: - Core Financial Expense Stream Model
@Model
final class ExpenseStream {
    @Attribute(.unique) var id: String = UUID().uuidString
    var mainCategory: ExpenseCategory = ExpenseCategory.misc
    var subCategory: String = ExpenseSubCategory.uncategorizedBlock.rawValue
    var amount: Double = 0.0
    var cadence: CashCadence = CashCadence.oneTime
    var frequency: RecurrenceFrequency = RecurrenceFrequency.monthly

    // TIMELINE LIFECYCLE TRACKERS
    var startDate: Date = Date()
    var endDate: Date? // Nil means this stream runs infinitely into the future

    // AI Vault ledger attribution
    var isAIGenerated: Bool = false
    var aiSourcePhrase: String = ""

    var ownerProfile: UserProfileSettings?

    init(
        id: String = UUID().uuidString,
        mainCategory: ExpenseCategory,
        subCategory: String,
        amount: Double,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        startDate: Date = Date(),
        endDate: Date? = nil,
        isAIGenerated: Bool = false,
        aiSourcePhrase: String = "",
        ownerProfile: UserProfileSettings? = nil
    ) {
        self.id = id
        self.mainCategory = mainCategory
        self.subCategory = subCategory
        self.amount = amount
        self.cadence = cadence
        self.frequency = frequency
        self.startDate = startDate
        self.endDate = endDate
        self.isAIGenerated = isAIGenerated
        self.aiSourcePhrase = aiSourcePhrase
        self.ownerProfile = ownerProfile
    }

    // Normalized calculation value weight adjusted exactly to a 1-Month window block
    var normalizedMonthlyAmount: Double {
        guard cadence == .recurring else {
            return amount // One-time weights drop raw into the current active month
        }

        switch frequency {
        case .weekly:
            return amount * 4.3333
        case .biWeekly:
            return amount * 2.1666
        case .monthly:
            return amount
        case .yearly:
            return amount / 12.0
        }
    }
}

// MARK: - AI Vault Historical Audit Record

enum AIVaultRecordAction: String, Codable {
    case insert = "insert"
    case update = "update"
}

@Model
final class AIVaultRecord {
    @Attribute(.unique) var id: String = UUID().uuidString
    var actionKind: String = AIVaultRecordAction.insert.rawValue
    var itemName: String = ""
    var categoryName: String = ""
    var isIncome: Bool = false
    var amount: Double = 0.0
    var previousAmount: Double = 0.0
    var summaryLine: String = ""
    var aiSourcePhrase: String = ""
    var linkedStreamID: String = ""
    var recordedAt: Date = Date()

    var ownerProfile: UserProfileSettings?

    init(
        id: String = UUID().uuidString,
        actionKind: AIVaultRecordAction,
        itemName: String,
        categoryName: String,
        isIncome: Bool,
        amount: Double,
        previousAmount: Double = 0,
        summaryLine: String,
        aiSourcePhrase: String,
        linkedStreamID: String,
        recordedAt: Date = Date(),
        ownerProfile: UserProfileSettings? = nil
    ) {
        self.id = id
        self.actionKind = actionKind.rawValue
        self.itemName = itemName
        self.categoryName = categoryName
        self.isIncome = isIncome
        self.amount = amount
        self.previousAmount = previousAmount
        self.summaryLine = summaryLine
        self.aiSourcePhrase = aiSourcePhrase
        self.linkedStreamID = linkedStreamID
        self.recordedAt = recordedAt
        self.ownerProfile = ownerProfile
    }

    var resolvedAction: AIVaultRecordAction {
        AIVaultRecordAction(rawValue: actionKind) ?? .insert
    }
}

// MARK: - Structural Timeline Matching Engine Helpers
struct FinancialTimelineHelper {
    /// Validates if a financial stream has at least one calendar hit in the selected month.
    static func isStreamActiveInSelectedMonth(
        startDate: Date,
        endDate: Date?,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        targetMonth: Date
    ) -> Bool {
        occurrencesInMonth(
            startDate: startDate,
            endDate: endDate,
            cadence: cadence,
            frequency: frequency,
            targetMonth: targetMonth
        ) > 0
    }

    /// Truncates an existing stream's end date to preserve past history, returning the target boundary date
    static func getPriorMonthEnd(for targetMonth: Date) -> Date? {
        let calendar = Calendar.current
        guard let targetMonthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: targetMonth)) else { return nil }
        return calendar.date(byAdding: .day, value: -1, to: targetMonthStart)
    }

    /// Exact calendar-event hits inside the selected month (0 = hidden from list UI).
    static func occurrencesInMonth(
        startDate: Date,
        endDate: Date?,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        targetMonth: Date,
        calendar: Calendar = .current
    ) -> Int {
        guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: targetMonth)),
              let monthEnd = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: monthStart)
        else {
            return 0
        }

        if cadence == .oneTime {
            let eventDay = calendar.startOfDay(for: startDate)
            guard eventDay >= calendar.startOfDay(for: monthStart),
                  eventDay <= calendar.startOfDay(for: monthEnd)
            else {
                return 0
            }
            if let end = endDate, eventDay > calendar.startOfDay(for: end) {
                return 0
            }
            return 1
        }

        let rangeStart = calendar.startOfDay(for: monthStart)
        let rangeEnd = calendar.startOfDay(for: monthEnd)
        let anchorDay = calendar.startOfDay(for: startDate)
        let lifecycleEnd = endDate.map { calendar.startOfDay(for: $0) } ?? rangeEnd
        let effectiveEnd = min(rangeEnd, lifecycleEnd)

        if anchorDay > effectiveEnd || lifecycleEnd < rangeStart {
            return 0
        }

        switch frequency {
        case .weekly:
            return countIntervalHits(
                intervalDays: 7,
                anchor: anchorDay,
                rangeStart: rangeStart,
                effectiveEnd: effectiveEnd,
                calendar: calendar
            )
        case .biWeekly:
            return countIntervalHits(
                intervalDays: 14,
                anchor: anchorDay,
                rangeStart: rangeStart,
                effectiveEnd: effectiveEnd,
                calendar: calendar
            )
        case .monthly:
            return countMonthlyDayHit(
                anchor: startDate,
                monthStart: monthStart,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                effectiveEnd: effectiveEnd,
                calendar: calendar
            )
        case .yearly:
            return countYearlyHit(
                anchor: startDate,
                monthStart: monthStart,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                effectiveEnd: effectiveEnd,
                calendar: calendar
            )
        }
    }

    private static func countIntervalHits(
        intervalDays: Int,
        anchor: Date,
        rangeStart: Date,
        effectiveEnd: Date,
        calendar: Calendar
    ) -> Int {
        guard anchor <= effectiveEnd else { return 0 }

        var occurrence = anchor
        if occurrence < rangeStart {
            let daysFromAnchor = calendar.dateComponents([.day], from: anchor, to: rangeStart).day ?? 0
            let alignedOffset = daysFromAnchor - (daysFromAnchor % intervalDays)
            occurrence = calendar.date(byAdding: .day, value: alignedOffset, to: anchor) ?? anchor
            if occurrence < rangeStart {
                occurrence = calendar.date(byAdding: .day, value: intervalDays, to: occurrence) ?? occurrence
            }
        }

        var hits = 0
        while occurrence <= effectiveEnd {
            if occurrence >= rangeStart {
                hits += 1
            }
            guard let next = calendar.date(byAdding: .day, value: intervalDays, to: occurrence) else { break }
            occurrence = next
        }
        return hits
    }

    private static func countMonthlyDayHit(
        anchor: Date,
        monthStart: Date,
        rangeStart: Date,
        rangeEnd: Date,
        effectiveEnd: Date,
        calendar: Calendar
    ) -> Int {
        guard let hitDay = calendarDayMatch(for: anchor, in: monthStart, calendar: calendar) else {
            return 0
        }

        let hitStart = calendar.startOfDay(for: hitDay)
        let anchorStart = calendar.startOfDay(for: anchor)

        guard hitStart >= anchorStart,
              hitStart >= rangeStart,
              hitStart <= rangeEnd,
              hitStart <= effectiveEnd
        else {
            return 0
        }

        return 1
    }

    private static func countYearlyHit(
        anchor: Date,
        monthStart: Date,
        rangeStart: Date,
        rangeEnd: Date,
        effectiveEnd: Date,
        calendar: Calendar
    ) -> Int {
        let anchorMonth = calendar.component(.month, from: anchor)
        let targetMonth = calendar.component(.month, from: monthStart)
        guard anchorMonth == targetMonth else { return 0 }

        return countMonthlyDayHit(
            anchor: anchor,
            monthStart: monthStart,
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            effectiveEnd: effectiveEnd,
            calendar: calendar
        )
    }

    private static func calendarDayMatch(for anchor: Date, in monthStart: Date, calendar: Calendar) -> Date? {
        let anchorDay = calendar.component(.day, from: anchor)
        let targetYear = calendar.component(.year, from: monthStart)
        let targetMonth = calendar.component(.month, from: monthStart)

        let components = DateComponents(year: targetYear, month: targetMonth, day: anchorDay)
        if let hitDate = calendar.date(from: components) {
            return hitDate
        }

        guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart) else {
            return nil
        }
        return calendar.date(byAdding: .day, value: -1, to: nextMonth)
    }
}

// MARK: - Phase 2 Cash Status Math Engine

struct CashStatusSnapshot: Equatable {
    let totalLiquidCash: Double
    let accumulatedTaxReserves: Double
    let accumulatedSavings: Double

    static let zero = CashStatusSnapshot(
        totalLiquidCash: 0,
        accumulatedTaxReserves: 0,
        accumulatedSavings: 0
    )
}

struct CashStatusMathEngine {
    /// Isolated net-surplus split for a single timeline month (Tax, Savings, Spendable).
    static func currentMonthFlow(
        revenues: [RevenueStream],
        expenses: [ExpenseStream],
        savingsGoalPercentage: Double,
        targetMonth: Date,
        calendar: Calendar = .current
    ) -> CashStatusSnapshot {
        guard let monthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: targetMonth)
        ) else {
            return .zero
        }

        return monthAllocationSnapshot(
            revenues: revenues,
            expenses: expenses,
            savingsGoalPercentage: savingsGoalPercentage,
            targetMonth: monthStart,
            calendar: calendar
        )
    }

    /// Year-to-date compound reserve mirror from January through the selected timeline month.
    static func ytdReserve(
        revenues: [RevenueStream],
        expenses: [ExpenseStream],
        savingsGoalPercentage: Double,
        throughMonth: Date,
        calendar: Calendar = .current
    ) -> CashStatusSnapshot {
        let year = calendar.component(.year, from: throughMonth)
        guard
            let yearStart = calendar.date(from: DateComponents(year: year, month: 1)),
            let throughMonthStart = calendar.date(
                from: calendar.dateComponents([.year, .month], from: throughMonth)
            )
        else {
            return .zero
        }

        var accumulatedTaxReserves = 0.0
        var accumulatedSavings = 0.0
        var totalLiquidCash = 0.0

        var monthCursor = yearStart
        while monthCursor <= throughMonthStart {
            let monthSnapshot = monthAllocationSnapshot(
                revenues: revenues,
                expenses: expenses,
                savingsGoalPercentage: savingsGoalPercentage,
                targetMonth: monthCursor,
                calendar: calendar
            )

            accumulatedTaxReserves += monthSnapshot.accumulatedTaxReserves
            accumulatedSavings += monthSnapshot.accumulatedSavings
            totalLiquidCash += monthSnapshot.totalLiquidCash

            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthCursor) else { break }
            monthCursor = nextMonth
        }

        return CashStatusSnapshot(
            totalLiquidCash: totalLiquidCash,
            accumulatedTaxReserves: accumulatedTaxReserves,
            accumulatedSavings: accumulatedSavings
        )
    }

    static func calculate(
        revenues: [RevenueStream],
        expenses: [ExpenseStream],
        savingsGoalPercentage: Double,
        asOf: Date = Date()
    ) -> CashStatusSnapshot {
        let calendar = Calendar.current
        guard let rangeStart = earliestActiveMonth(
            revenues: revenues,
            expenses: expenses,
            calendar: calendar
        ) else {
            return .zero
        }

        guard let rangeEnd = calendar.date(
            from: calendar.dateComponents([.year, .month], from: asOf)
        ) else {
            return .zero
        }

        var accumulatedTaxReserves = 0.0
        var accumulatedSavings = 0.0
        var totalLiquidCash = 0.0

        var monthCursor = rangeStart
        while monthCursor <= rangeEnd {
            let monthSnapshot = monthAllocationSnapshot(
                revenues: revenues,
                expenses: expenses,
                savingsGoalPercentage: savingsGoalPercentage,
                targetMonth: monthCursor,
                calendar: calendar
            )

            accumulatedTaxReserves += monthSnapshot.accumulatedTaxReserves
            accumulatedSavings += monthSnapshot.accumulatedSavings
            totalLiquidCash += monthSnapshot.totalLiquidCash

            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthCursor) else { break }
            monthCursor = nextMonth
        }

        return CashStatusSnapshot(
            totalLiquidCash: totalLiquidCash,
            accumulatedTaxReserves: accumulatedTaxReserves,
            accumulatedSavings: accumulatedSavings
        )
    }

    /// Liquid cash accumulated through the end of the month before `selectedMonth`.
    static func carryOverBalance(
        revenues: [RevenueStream],
        expenses: [ExpenseStream],
        savingsGoalPercentage: Double,
        selectedMonth: Date,
        calendar: Calendar = .current
    ) -> Double {
        guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: selectedMonth)),
              let priorMonthEnd = calendar.date(byAdding: .day, value: -1, to: monthStart)
        else {
            return 0
        }

        return calculate(
            revenues: revenues,
            expenses: expenses,
            savingsGoalPercentage: savingsGoalPercentage,
            asOf: priorMonthEnd
        ).totalLiquidCash
    }

    private static func monthAllocationSnapshot(
        revenues: [RevenueStream],
        expenses: [ExpenseStream],
        savingsGoalPercentage: Double,
        targetMonth: Date,
        calendar: Calendar
    ) -> CashStatusSnapshot {
        var monthGrossRevenue = 0.0
        var monthTax = 0.0
        var monthExpenses = 0.0

        for revenue in revenues {
            let occurrences = FinancialTimelineHelper.occurrencesInMonth(
                startDate: revenue.startDate,
                endDate: revenue.endDate,
                cadence: revenue.cadence,
                frequency: revenue.frequency,
                targetMonth: targetMonth,
                calendar: calendar
            )
            guard occurrences > 0 else { continue }

            monthGrossRevenue += revenue.grossAmount * Double(occurrences)
            if revenue.isTaxed {
                monthTax += revenue.grossAmount * revenue.taxPercentage * Double(occurrences)
            }
        }

        for expense in expenses {
            let occurrences = FinancialTimelineHelper.occurrencesInMonth(
                startDate: expense.startDate,
                endDate: expense.endDate,
                cadence: expense.cadence,
                frequency: expense.frequency,
                targetMonth: targetMonth,
                calendar: calendar
            )
            guard occurrences > 0 else { continue }

            monthExpenses += expense.amount * Double(occurrences)
        }

        let monthNet = monthGrossRevenue - monthTax - monthExpenses
        let monthSavings = max(0, monthNet) * savingsGoalPercentage

        return CashStatusSnapshot(
            totalLiquidCash: monthNet - monthSavings,
            accumulatedTaxReserves: monthTax,
            accumulatedSavings: monthSavings
        )
    }

    private static func earliestActiveMonth(
        revenues: [RevenueStream],
        expenses: [ExpenseStream],
        calendar: Calendar
    ) -> Date? {
        let allStartDates = revenues.map(\.startDate) + expenses.map(\.startDate)
        guard let earliest = allStartDates.min() else { return nil }
        return calendar.date(from: calendar.dateComponents([.year, .month], from: earliest))
    }
}

// MARK: - Phase 3 Expense Category Breakdown Engine

enum ExpenseBreakdownScope: String, CaseIterable, Identifiable {
    case thisMonth = "This Month"
    case accumulatedTotal = "Accumulated Total"

    var id: String { rawValue }

    var localizedTitle: String {
        localizedTitle(isFutureTimelineMonth: false)
    }

    func localizedTitle(isFutureTimelineMonth: Bool) -> String {
        switch self {
        case .thisMonth:
            String(localized: "scope.this_month")
        case .accumulatedTotal:
            if isFutureTimelineMonth {
                String(localized: "scope.projected_trajectory")
            } else {
                String(localized: "scope.accumulated")
            }
        }
    }
}

struct ExpenseCategoryTotal: Identifiable {
    let category: ExpenseCategory
    let amount: Double

    var id: String { category.rawValue }
    var label: String { category.localizedTitle }
}

struct ExpenseBreakdownMathEngine {
    static func categoryTotals(
        expenses: [ExpenseStream],
        scope: ExpenseBreakdownScope,
        selectedMonth: Date,
        asOf: Date = Date()
    ) -> [ExpenseCategoryTotal] {
        var totals: [ExpenseCategory: Double] = [:]
        let calendar = Calendar.current

        switch scope {
        case .thisMonth:
            accumulateMonth(
                expenses: expenses,
                month: selectedMonth,
                into: &totals
            )

        case .accumulatedTotal:
            guard
                let rangeStart = earliestExpenseMonth(expenses: expenses, calendar: calendar),
                let contextMonthStart = monthStart(for: selectedMonth, calendar: calendar),
                let currentMonthStart = monthStart(for: asOf, calendar: calendar)
            else {
                return []
            }

            if contextMonthStart <= currentMonthStart {
                accumulateThroughMonth(
                    expenses: expenses,
                    rangeStart: rangeStart,
                    rangeEnd: contextMonthStart,
                    calendar: calendar,
                    into: &totals
                )
            } else {
                accumulateThroughMonth(
                    expenses: expenses,
                    rangeStart: rangeStart,
                    rangeEnd: currentMonthStart,
                    calendar: calendar,
                    into: &totals
                )

                guard let projectionStart = calendar.date(byAdding: .month, value: 1, to: currentMonthStart) else {
                    break
                }

                accumulateThroughMonth(
                    expenses: expenses,
                    rangeStart: projectionStart,
                    rangeEnd: contextMonthStart,
                    calendar: calendar,
                    recurringOnly: true,
                    into: &totals
                )
            }
        }

        return totals
            .map { ExpenseCategoryTotal(category: $0.key, amount: $0.value) }
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }

    private static func accumulateThroughMonth(
        expenses: [ExpenseStream],
        rangeStart: Date,
        rangeEnd: Date,
        calendar: Calendar,
        recurringOnly: Bool = false,
        into totals: inout [ExpenseCategory: Double]
    ) {
        guard rangeStart <= rangeEnd else { return }

        var monthCursor = rangeStart
        while monthCursor <= rangeEnd {
            accumulateMonth(
                expenses: expenses,
                month: monthCursor,
                recurringOnly: recurringOnly,
                into: &totals
            )
            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthCursor) else { break }
            monthCursor = nextMonth
        }
    }

    private static func accumulateMonth(
        expenses: [ExpenseStream],
        month: Date,
        recurringOnly: Bool = false,
        into totals: inout [ExpenseCategory: Double]
    ) {
        for expense in expenses {
            if recurringOnly, expense.cadence != .recurring {
                continue
            }

            let occurrences = FinancialTimelineHelper.occurrencesInMonth(
                startDate: expense.startDate,
                endDate: expense.endDate,
                cadence: expense.cadence,
                frequency: expense.frequency,
                targetMonth: month
            )
            guard occurrences > 0 else { continue }
            totals[expense.mainCategory, default: 0] += expense.amount * Double(occurrences)
        }
    }

    private static func monthStart(for date: Date, calendar: Calendar) -> Date? {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date))
    }

    private static func earliestExpenseMonth(
        expenses: [ExpenseStream],
        calendar: Calendar
    ) -> Date? {
        guard let earliest = expenses.map(\.startDate).min() else { return nil }
        return monthStart(for: earliest, calendar: calendar)
    }
}

// MARK: - Phase 3b Revenue Source Breakdown Engine

struct RevenueSourceTotal: Identifiable {
    let source: RevenueSourceType
    let amount: Double

    var id: String { source.rawValue }
    var label: String { source.localizedTitle }
}

struct RevenueBreakdownMathEngine {
    static func sourceTotals(
        revenues: [RevenueStream],
        selectedMonth: Date
    ) -> [RevenueSourceTotal] {
        var totals: [RevenueSourceType: Double] = [:]

        for revenue in revenues {
            guard revenue.sourceType.analyticsTransactionKind == .income else { continue }
            let occurrences = FinancialTimelineHelper.occurrencesInMonth(
                startDate: revenue.startDate,
                endDate: revenue.endDate,
                cadence: revenue.cadence,
                frequency: revenue.frequency,
                targetMonth: selectedMonth
            )
            guard occurrences > 0 else { continue }
            totals[revenue.sourceType, default: 0] += revenue.netPeriodAmount * Double(occurrences)
        }

        return totals
            .map { RevenueSourceTotal(source: $0.key, amount: $0.value) }
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }
}

// MARK: - Category Historical Trend Engine

enum FinancialTrendSeriesEngine {
    static func eligibleRevenueStreams(
        for source: RevenueSourceType,
        in streams: [RevenueStream]
    ) -> [RevenueStream] {
        streams.filter { stream in
            guard stream.sourceType == source else { return false }
            guard source.analyticsTransactionKind == .income else { return false }
            guard !matchesRentPayoutDescriptor(in: stream.name) else { return false }
            if source == .realEstate {
                return stream.sourceType.ledgerDescriptor == FinancialRentLedgerDescriptor.rentalIncome
            }
            return true
        }
    }

    static func eligibleExpenseStreams(
        for category: ExpenseCategory,
        in streams: [ExpenseStream],
        subCategory: ExpenseSubCategory? = nil
    ) -> [ExpenseStream] {
        streams.filter { stream in
            guard stream.mainCategory == category else { return false }
            guard stream.mainCategory.analyticsTransactionKind == .expense else { return false }
            guard !matchesRentalIncomeDescriptor(in: stream.subCategory) else { return false }
            if let subCategory {
                return ExpenseSubCategory.resolve(stored: stream.subCategory, in: category) == subCategory
            }
            return true
        }
    }

    private static func matchesRentPayoutDescriptor(in storedSubCategory: String) -> Bool {
        storedSubCategory == FinancialRentLedgerDescriptor.rentPayout
            || storedSubCategory == ExpenseSubCategory.rentPayout.rawValue
    }

    private static func matchesRentalIncomeDescriptor(in storedSubCategory: String) -> Bool {
        storedSubCategory == FinancialRentLedgerDescriptor.rentalIncome
            || storedSubCategory == FinancialRentLedgerDescriptor.legacyRentalIncome
    }
}

enum TrendSeriesKind: Hashable, Identifiable {
    case expense(ExpenseCategory)
    case revenue(RevenueSourceType)

    var id: String {
        switch self {
        case .expense(let category):
            return "expense-\(category.rawValue)"
        case .revenue(let source):
            return "revenue-\(source.rawValue)"
        }
    }

    var seriesLabel: String {
        switch self {
        case .expense(let category):
            return category.rawValue
        case .revenue(let source):
            return source.rawValue
        }
    }

    var localizedTitle: String {
        switch self {
        case .expense(let category):
            return category.localizedTitle
        case .revenue(let source):
            return source.localizedTitle
        }
    }
}

struct CategoryMonthlyTrendPoint: Identifiable {
    let id: String
    let kind: TrendSeriesKind
    let monthStart: Date
    let amount: Double
}

struct CategoryTrendMathEngine {
    static func inceptionMonth(
        expenses: [ExpenseStream],
        calendar: Calendar = .current
    ) -> Date? {
        earliestExpenseMonth(expenses: expenses, calendar: calendar)
    }

    static func monthStart(for date: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date))
    }

    static func historicalSeries(
        kind: TrendSeriesKind,
        expenses: [ExpenseStream],
        revenues: [RevenueStream],
        throughMonth: Date,
        calendar: Calendar = .current
    ) -> [CategoryMonthlyTrendPoint] {
        switch kind {
        case .expense:
            return expenseHistoricalSeries(
                expenses: expenses,
                throughMonth: throughMonth,
                calendar: calendar
            )
        case .revenue:
            return revenueHistoricalSeries(
                revenues: revenues,
                throughMonth: throughMonth,
                calendar: calendar
            )
        }
    }

    static func allHistoricalSeries(
        highlightedKind: TrendSeriesKind,
        expenses: [ExpenseStream],
        revenues: [RevenueStream],
        throughMonth: Date,
        calendar: Calendar = .current
    ) -> [CategoryMonthlyTrendPoint] {
        switch highlightedKind {
        case .expense:
            return expenseHistoricalSeries(
                expenses: expenses,
                throughMonth: throughMonth,
                calendar: calendar
            )
        case .revenue:
            return revenueHistoricalSeries(
                revenues: revenues,
                throughMonth: throughMonth,
                calendar: calendar
            )
        }
    }

    static func expenseHistoricalSeries(
        expenses: [ExpenseStream],
        throughMonth: Date,
        calendar: Calendar = .current
    ) -> [CategoryMonthlyTrendPoint] {
        guard let endMonth = monthStart(for: throughMonth, calendar: calendar) else {
            return []
        }

        var points: [CategoryMonthlyTrendPoint] = []

        for category in ExpenseCategory.allCases {
            guard let categoryStart = firstActiveExpenseMonth(
                for: category,
                expenses: expenses,
                calendar: calendar
            ) else {
                continue
            }

            var monthCursor = categoryStart
            while monthCursor <= endMonth {
                guard let normalizedMonth = monthStart(for: monthCursor, calendar: calendar) else { break }

                let amount = monthExpenseSpend(
                    for: category,
                    month: normalizedMonth,
                    expenses: expenses,
                    calendar: calendar
                )

                points.append(
                    CategoryMonthlyTrendPoint(
                        id: "\(category.rawValue)-\(normalizedMonth.timeIntervalSince1970)",
                        kind: .expense(category),
                        monthStart: normalizedMonth,
                        amount: amount
                    )
                )

                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: normalizedMonth) else { break }
                monthCursor = nextMonth
            }
        }

        return points.sorted {
            $0.monthStart == $1.monthStart
                ? $0.kind.seriesLabel < $1.kind.seriesLabel
                : $0.monthStart < $1.monthStart
        }
    }

    static func revenueHistoricalSeries(
        revenues: [RevenueStream],
        throughMonth: Date,
        calendar: Calendar = .current
    ) -> [CategoryMonthlyTrendPoint] {
        guard let endMonth = monthStart(for: throughMonth, calendar: calendar) else {
            return []
        }

        var points: [CategoryMonthlyTrendPoint] = []

        for source in RevenueSourceType.allCases {
            guard let sourceStart = firstActiveRevenueMonth(
                for: source,
                revenues: revenues,
                calendar: calendar
            ) else {
                continue
            }

            var monthCursor = sourceStart
            while monthCursor <= endMonth {
                guard let normalizedMonth = monthStart(for: monthCursor, calendar: calendar) else { break }

                let amount = monthRevenueTotal(
                    for: source,
                    month: normalizedMonth,
                    revenues: revenues,
                    calendar: calendar
                )

                points.append(
                    CategoryMonthlyTrendPoint(
                        id: "\(source.rawValue)-\(normalizedMonth.timeIntervalSince1970)",
                        kind: .revenue(source),
                        monthStart: normalizedMonth,
                        amount: amount
                    )
                )

                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: normalizedMonth) else { break }
                monthCursor = nextMonth
            }
        }

        return points.sorted {
            $0.monthStart == $1.monthStart
                ? $0.kind.seriesLabel < $1.kind.seriesLabel
                : $0.monthStart < $1.monthStart
        }
    }

    static func aggregatedPoints(
        for kind: TrendSeriesKind,
        in series: [CategoryMonthlyTrendPoint]
    ) -> [CategoryMonthlyTrendPoint] {
        series
            .filter { $0.kind == kind }
            .sorted { $0.monthStart < $1.monthStart }
    }

    static func firstActiveExpenseMonth(
        for category: ExpenseCategory,
        expenses: [ExpenseStream],
        calendar: Calendar = .current
    ) -> Date? {
        let categoryExpenses = FinancialTrendSeriesEngine.eligibleExpenseStreams(for: category, in: expenses)
        guard let earliest = categoryExpenses.map(\.startDate).min() else { return nil }
        return monthStart(for: earliest, calendar: calendar)
    }

    static func firstActiveRevenueMonth(
        for source: RevenueSourceType,
        revenues: [RevenueStream],
        calendar: Calendar = .current
    ) -> Date? {
        let sourceRevenues = FinancialTrendSeriesEngine.eligibleRevenueStreams(for: source, in: revenues)
        guard let earliest = sourceRevenues.map(\.startDate).min() else { return nil }
        return monthStart(for: earliest, calendar: calendar)
    }

    static func monthExpenseSpend(
        for category: ExpenseCategory,
        month: Date,
        expenses: [ExpenseStream],
        calendar: Calendar = .current
    ) -> Double {
        FinancialTrendSeriesEngine.eligibleExpenseStreams(for: category, in: expenses)
            .reduce(0) { total, expense in
                let hits = FinancialTimelineHelper.occurrencesInMonth(
                    startDate: expense.startDate,
                    endDate: expense.endDate,
                    cadence: expense.cadence,
                    frequency: expense.frequency,
                    targetMonth: month,
                    calendar: calendar
                )
                return total + expense.amount * Double(hits)
            }
    }

    static func monthRevenueTotal(
        for source: RevenueSourceType,
        month: Date,
        revenues: [RevenueStream],
        calendar: Calendar = .current
    ) -> Double {
        FinancialTrendSeriesEngine.eligibleRevenueStreams(for: source, in: revenues)
            .reduce(0) { total, revenue in
                let hits = FinancialTimelineHelper.occurrencesInMonth(
                    startDate: revenue.startDate,
                    endDate: revenue.endDate,
                    cadence: revenue.cadence,
                    frequency: revenue.frequency,
                    targetMonth: month,
                    calendar: calendar
                )
                return total + revenue.netPeriodAmount * Double(hits)
            }
    }

    private static func earliestExpenseMonth(
        expenses: [ExpenseStream],
        calendar: Calendar
    ) -> Date? {
        guard let earliest = expenses.map(\.startDate).min() else { return nil }
        return calendar.date(from: calendar.dateComponents([.year, .month], from: earliest))
    }
}

//
//  CategoryTrendAnalyticsSheet.swift
//  BudgetKiller
//

import SwiftUI
import Charts

// MARK: - Chart view mode

enum CategoryTrendChartViewMode {
    case current
    case cumulative
}

// MARK: - Trend focus

enum CategoryTrendFocus: Hashable, Identifiable {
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

    var localizedTitle: String {
        switch self {
        case .expense(let category):
            return category.localizedTitle
        case .revenue(let source):
            return source.localizedTitle
        }
    }
}

// MARK: - Monthly aggregation models

private struct ExpenseMonthlySum: Identifiable, Hashable {
    let id: String
    let transactionKind: FinancialAnalyticsTransactionKind
    let category: ExpenseCategory
    let monthStart: Date
    let amount: Double
}

private struct RevenueMonthlySum: Identifiable, Hashable {
    let id: String
    let transactionKind: FinancialAnalyticsTransactionKind
    let source: RevenueSourceType
    let monthStart: Date
    let amount: Double
}

// MARK: - Master series builders

private enum ExpenseTrendAggregator {
    private static let historyWindowMonths = 4

    static func buildMasterSeries(
        from streams: [ExpenseStream],
        throughMonth: Date,
        calendar: Calendar = .current
    ) -> [ExpenseMonthlySum] {
        guard let endMonth = monthStart(for: throughMonth, calendar: calendar),
              let windowAnchor = calendar.date(byAdding: .month, value: -historyWindowMonths, to: endMonth),
              let matrixStart = monthStart(for: windowAnchor, calendar: calendar)
        else {
            return []
        }

        var sums: [ExpenseMonthlySum] = []

        for category in ExpenseCategory.allCases {
            let categoryStreams = FinancialTrendSeriesEngine.eligibleExpenseStreams(
                for: category,
                in: streams
            )
            var rawMonths: [(monthStart: Date, amount: Double, hasEntries: Bool)] = []

            var monthCursor = matrixStart
            while monthCursor <= endMonth {
                guard let normalizedMonth = monthStart(for: monthCursor, calendar: calendar) else { break }

                let amount = monthSpend(streams: categoryStreams, month: normalizedMonth, calendar: calendar)
                let hasEntries = categoryStreams.contains { stream in
                    FinancialTimelineHelper.occurrencesInMonth(
                        startDate: stream.startDate,
                        endDate: stream.endDate,
                        cadence: stream.cadence,
                        frequency: stream.frequency,
                        targetMonth: normalizedMonth,
                        calendar: calendar
                    ) > 0
                }

                rawMonths.append((normalizedMonth, amount, hasEntries))

                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: normalizedMonth) else { break }
                monthCursor = nextMonth
            }

            let anchorAmount = rawMonths.first(where: { $0.amount > 0 })?.amount

            for rawMonth in rawMonths {
                let plottedAmount: Double
                if rawMonth.amount == 0, !rawMonth.hasEntries, let anchorAmount {
                    plottedAmount = anchorAmount
                } else {
                    plottedAmount = rawMonth.amount
                }

                sums.append(
                    ExpenseMonthlySum(
                        id: "\(category.rawValue)-\(rawMonth.monthStart.timeIntervalSince1970)",
                        transactionKind: .expense,
                        category: category,
                        monthStart: rawMonth.monthStart,
                        amount: plottedAmount
                    )
                )
            }
        }

        return sums.sorted {
            $0.monthStart == $1.monthStart
                ? $0.category.rawValue < $1.category.rawValue
                : $0.monthStart < $1.monthStart
        }
    }

    static func buildCumulativeSeries(
        from streams: [ExpenseStream],
        throughMonth: Date,
        calendar: Calendar = .current
    ) -> [ExpenseMonthlySum] {
        guard let endMonth = monthStart(for: throughMonth, calendar: calendar),
              let windowAnchor = calendar.date(byAdding: .month, value: -historyWindowMonths, to: endMonth),
              let matrixStart = monthStart(for: windowAnchor, calendar: calendar)
        else {
            return []
        }

        var sums: [ExpenseMonthlySum] = []

        for category in ExpenseCategory.allCases {
            let categoryStreams = FinancialTrendSeriesEngine.eligibleExpenseStreams(
                for: category,
                in: streams
            )
            guard let categoryStart = categoryStreams.map(\.startDate).min(),
                  let categoryMonthStart = monthStart(for: categoryStart, calendar: calendar)
            else {
                continue
            }

            var monthCursor = matrixStart
            while monthCursor <= endMonth {
                guard let normalizedMonth = monthStart(for: monthCursor, calendar: calendar) else { break }

                var cumulativeTotal = 0.0
                var accumulationCursor = categoryMonthStart
                while accumulationCursor <= normalizedMonth {
                    cumulativeTotal += monthSpend(
                        streams: categoryStreams,
                        month: accumulationCursor,
                        calendar: calendar
                    )
                    guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: accumulationCursor) else { break }
                    accumulationCursor = nextMonth
                }

                sums.append(
                    ExpenseMonthlySum(
                        id: "\(category.rawValue)-cumulative-\(normalizedMonth.timeIntervalSince1970)",
                        transactionKind: .expense,
                        category: category,
                        monthStart: normalizedMonth,
                        amount: cumulativeTotal
                    )
                )

                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: normalizedMonth) else { break }
                monthCursor = nextMonth
            }
        }

        return sums.sorted {
            $0.monthStart == $1.monthStart
                ? $0.category.rawValue < $1.category.rawValue
                : $0.monthStart < $1.monthStart
        }
    }

    private static func monthSpend(
        streams: [ExpenseStream],
        month: Date,
        calendar: Calendar
    ) -> Double {
        streams.reduce(into: 0.0) { total, stream in
            guard stream.mainCategory.analyticsTransactionKind == .expense else { return }
            guard stream.subCategory != FinancialRentLedgerDescriptor.rentalIncome else { return }
            guard stream.subCategory != FinancialRentLedgerDescriptor.legacyRentalIncome else { return }

            let hits = FinancialTimelineHelper.occurrencesInMonth(
                startDate: stream.startDate,
                endDate: stream.endDate,
                cadence: stream.cadence,
                frequency: stream.frequency,
                targetMonth: month,
                calendar: calendar
            )
            total += stream.amount * Double(hits)
        }
    }

    private static func monthStart(for date: Date, calendar: Calendar) -> Date? {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date))
    }
}

private enum RevenueTrendAggregator {
    private static let historyWindowMonths = 4

    static func buildMasterSeries(
        from streams: [RevenueStream],
        throughMonth: Date,
        calendar: Calendar = .current
    ) -> [RevenueMonthlySum] {
        guard let endMonth = monthStart(for: throughMonth, calendar: calendar),
              let windowAnchor = calendar.date(byAdding: .month, value: -historyWindowMonths, to: endMonth),
              let matrixStart = monthStart(for: windowAnchor, calendar: calendar)
        else {
            return []
        }

        var sums: [RevenueMonthlySum] = []

        for source in RevenueSourceType.allCases {
            let sourceStreams = FinancialTrendSeriesEngine.eligibleRevenueStreams(
                for: source,
                in: streams
            )
            var rawMonths: [(monthStart: Date, amount: Double, hasEntries: Bool)] = []

            var monthCursor = matrixStart
            while monthCursor <= endMonth {
                guard let normalizedMonth = monthStart(for: monthCursor, calendar: calendar) else { break }

                let amount = monthRevenue(streams: sourceStreams, month: normalizedMonth, calendar: calendar)
                let hasEntries = sourceStreams.contains { stream in
                    FinancialTimelineHelper.occurrencesInMonth(
                        startDate: stream.startDate,
                        endDate: stream.endDate,
                        cadence: stream.cadence,
                        frequency: stream.frequency,
                        targetMonth: normalizedMonth,
                        calendar: calendar
                    ) > 0
                }

                rawMonths.append((normalizedMonth, amount, hasEntries))

                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: normalizedMonth) else { break }
                monthCursor = nextMonth
            }

            let anchorAmount = rawMonths.first(where: { $0.amount > 0 })?.amount

            for rawMonth in rawMonths {
                let plottedAmount: Double
                if rawMonth.amount == 0, !rawMonth.hasEntries, let anchorAmount {
                    plottedAmount = anchorAmount
                } else {
                    plottedAmount = rawMonth.amount
                }

                sums.append(
                    RevenueMonthlySum(
                        id: "\(source.rawValue)-\(rawMonth.monthStart.timeIntervalSince1970)",
                        transactionKind: .income,
                        source: source,
                        monthStart: rawMonth.monthStart,
                        amount: plottedAmount
                    )
                )
            }
        }

        return sums.sorted {
            $0.monthStart == $1.monthStart
                ? $0.source.rawValue < $1.source.rawValue
                : $0.monthStart < $1.monthStart
        }
    }

    private static func monthRevenue(
        streams: [RevenueStream],
        month: Date,
        calendar: Calendar
    ) -> Double {
        streams.reduce(into: 0.0) { total, stream in
            guard stream.sourceType.analyticsTransactionKind == .income else { return }
            guard stream.name != FinancialRentLedgerDescriptor.rentPayout else { return }

            let hits = FinancialTimelineHelper.occurrencesInMonth(
                startDate: stream.startDate,
                endDate: stream.endDate,
                cadence: stream.cadence,
                frequency: stream.frequency,
                targetMonth: month,
                calendar: calendar
            )
            total += stream.netPeriodAmount * Double(hits)
        }
    }

    private static func monthStart(for date: Date, calendar: Calendar) -> Date? {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date))
    }
}

// MARK: - Category trend sheet

struct CategoryTrendAnalyticsSheet: View {
    @Environment(\.dismiss) private var dismiss

    let focus: CategoryTrendFocus
    let expenseStreams: [ExpenseStream]
    let revenueStreams: [RevenueStream]
    let userSettings: UserProfileSettings
    let throughMonth: Date
    let chartViewMode: CategoryTrendChartViewMode

    @State private var isComparisonEnabled = false

    private var calendar: Calendar { Calendar.current }

    private var masterExpenseSums: [ExpenseMonthlySum] {
        switch chartViewMode {
        case .current:
            return ExpenseTrendAggregator.buildMasterSeries(
                from: expenseStreams,
                throughMonth: throughMonth,
                calendar: calendar
            )
        case .cumulative:
            return ExpenseTrendAggregator.buildCumulativeSeries(
                from: expenseStreams,
                throughMonth: throughMonth,
                calendar: calendar
            )
        }
    }

    private var masterRevenueSums: [RevenueMonthlySum] {
        RevenueTrendAggregator.buildMasterSeries(
            from: revenueStreams,
            throughMonth: throughMonth,
            calendar: calendar
        )
    }

    private var chartExpenseSums: [ExpenseMonthlySum] {
        let expenseSums: [ExpenseMonthlySum]
        if isComparisonEnabled {
            expenseSums = masterExpenseSums
        } else if case .expense(let category) = focus {
            expenseSums = masterExpenseSums.filter { $0.category == category }
        } else {
            expenseSums = []
        }
        return expenseSums.filter { $0.transactionKind == .expense }
    }

    private var chartRevenueSums: [RevenueMonthlySum] {
        let incomeSums: [RevenueMonthlySum]
        if isComparisonEnabled {
            incomeSums = masterRevenueSums
        } else if case .revenue(let source) = focus {
            incomeSums = masterRevenueSums.filter { $0.source == source }
        } else {
            incomeSums = []
        }
        return incomeSums.filter { $0.transactionKind == .income }
    }

    private var chartExpenseCategories: [ExpenseCategory] {
        if isComparisonEnabled { return ExpenseCategory.allCases }
        if case .expense(let category) = focus { return [category] }
        return []
    }

    private var chartRevenueSources: [RevenueSourceType] {
        if isComparisonEnabled { return RevenueSourceType.allCases }
        if case .revenue(let source) = focus { return [source] }
        return []
    }

    private var chartMonthStarts: [Date] {
        switch focus {
        case .expense:
            return Array(Set(chartExpenseSums.map(\.monthStart))).sorted()
        case .revenue:
            return Array(Set(chartRevenueSums.map(\.monthStart))).sorted()
        }
    }

    private var selectedTarget: Double {
        switch focus {
        case .expense(let category):
            return userSettings.budgetTarget(for: category)
        case .revenue(let source):
            return userSettings.revenueBudgetTarget(for: source)
        }
    }

    private var maxChartAmount: Double {
        switch focus {
        case .expense:
            return chartExpenseSums.map(\.amount).max() ?? 0
        case .revenue:
            return chartRevenueSums.map(\.amount).max() ?? 0
        }
    }

    private var yAxisDomain: ClosedRange<Double> {
        let lowerBound = 0.0
        let maxAmount = maxChartAmount

        if maxAmount == 0 {
            if selectedTarget == 0 {
                return lowerBound...100.0
            }
            return lowerBound...max(selectedTarget, 10)
        }

        let upperBound = max(max(maxAmount, selectedTarget) * 1.12, lowerBound + 10)
        return lowerBound...upperBound
    }

    private var hasChartData: Bool {
        switch focus {
        case .expense:
            return !chartExpenseSums.isEmpty
        case .revenue:
            return !chartRevenueSums.isEmpty
        }
    }

    init(
        highlightedCategory: ExpenseCategory,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream] = [],
        userSettings: UserProfileSettings,
        throughMonth: Date,
        chartViewMode: CategoryTrendChartViewMode = .current
    ) {
        self.focus = .expense(highlightedCategory)
        self.expenseStreams = expenseStreams
        self.revenueStreams = revenueStreams
        self.userSettings = userSettings
        self.throughMonth = throughMonth
        self.chartViewMode = chartViewMode
    }

    init(
        highlightedRevenueSource: RevenueSourceType,
        expenseStreams: [ExpenseStream] = [],
        revenueStreams: [RevenueStream],
        userSettings: UserProfileSettings,
        throughMonth: Date,
        chartViewMode: CategoryTrendChartViewMode = .current
    ) {
        self.focus = .revenue(highlightedRevenueSource)
        self.expenseStreams = expenseStreams
        self.revenueStreams = revenueStreams
        self.userSettings = userSettings
        self.throughMonth = throughMonth
        self.chartViewMode = chartViewMode
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard
                        comparisonToggleCard
                        trendChartCard

                        if isComparisonEnabled {
                            comparisonLegendSchema
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle(focus.localizedTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(headerTitle)
                .font(.headline)

            Text(headerSubtitle)
                .font(.caption)
                .foregroundColor(.secondary)

            if userSettings.isAdvancedSavingsEnabled, selectedTarget > 0 {
                Text("Monthly target baseline: \(formatAmount(selectedTarget))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.top, 4)
            }
        }
        .padding(16)
        .liquidGlassCard()
    }

    private var headerTitle: String {
        switch focus {
        case .expense:
            if chartViewMode == .cumulative {
                return "Cumulative Spending Trajectory"
            }
            return "Historical Spending Trend"
        case .revenue:
            return "Historical Revenue Trend"
        }
    }

    private var headerSubtitle: String {
        switch focus {
        case .expense:
            if chartViewMode == .cumulative {
                if isComparisonEnabled {
                    return "Compare category trajectories as an ever-increasing running total through each month on the timeline."
                }
                return "Focused cumulative trajectory for the selected category — each point stacks spend from first activity through that month."
            }
            if isComparisonEnabled {
                return "Compare every expense category side-by-side with the selected category highlighted in its native color."
            }
            return "Focused view of the selected category's monthly spending trend and budget baseline."
        case .revenue:
            if isComparisonEnabled {
                return "Compare every income type side-by-side with the selected source highlighted in its native color."
            }
            return "Focused view of the selected income type's monthly revenue trend and target baseline."
        }
    }

    private var comparisonToggleCard: some View {
        Toggle(comparisonToggleTitle, isOn: $isComparisonEnabled)
            .font(.subheadline)
            .fontWeight(.medium)
            .tint(.purple)
            .padding(16)
            .liquidGlassCard()
    }

    private var comparisonToggleTitle: String {
        switch focus {
        case .expense:
            return "Expense Comparison"
        case .revenue:
            return "Income Comparison"
        }
    }

    private var trendChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !hasChartData {
                Text(emptyDataLabel)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                Chart {
                    switch focus {
                    case .expense:
                        ForEach(chartExpenseCategories, id: \.self) { category in
                            expenseLineMarks(for: category)
                        }
                    case .revenue:
                        ForEach(chartRevenueSources, id: \.self) { source in
                            revenueLineMarks(for: source)
                        }
                    }

                    targetRuleMark
                }
                .chartXScale(domain: xAxisDomain)
                .chartYScale(domain: yAxisDomain)
                .chartXAxis(content: chartXAxisContent)
                .chartYAxis(content: chartYAxisContent)
                .frame(height: 280)
            }
        }
        .padding(16)
        .liquidGlassCard()
    }

    private var emptyDataLabel: LocalizedStringKey {
        switch focus {
        case .expense:
            return "analytics.no_expense_data"
        case .revenue:
            return "analytics.no_revenue_data"
        }
    }

    private var comparisonLegendSchema: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: 8)],
            alignment: .leading,
            spacing: 10
        ) {
            switch focus {
            case .expense:
                ForEach(ExpenseCategory.allCases) { category in
                    legendRow(title: category.localizedTitle, color: nativeExpenseColor(for: category))
                }
            case .revenue:
                ForEach(RevenueSourceType.allCases) { source in
                    legendRow(title: source.localizedTitle, color: nativeRevenueColor(for: source))
                }
            }
        }
        .padding(16)
        .liquidGlassCard()
    }

    private func legendRow(title: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)

            Text(title)
                .font(.caption2)
                .foregroundColor(.primary)
                .lineLimit(1)
        }
    }

    private var xAxisDomain: [Date] {
        if chartMonthStarts.isEmpty {
            guard let endMonth = calendar.date(
                from: calendar.dateComponents([.year, .month], from: throughMonth)
            ),
            let startMonth = calendar.date(byAdding: .month, value: -3, to: endMonth)
            else {
                return chartMonthStarts
            }
            return [startMonth, endMonth]
        }

        if chartMonthStarts.count == 1, let loneMonth = chartMonthStarts.first {
            let paddedEnd = calendar.date(byAdding: .month, value: 3, to: loneMonth) ?? loneMonth
            return [loneMonth, paddedEnd]
        }

        guard let firstMonth = chartMonthStarts.first,
              let lastMonth = chartMonthStarts.last
        else {
            return chartMonthStarts
        }

        if firstMonth == lastMonth {
            let paddedEnd = calendar.date(byAdding: .month, value: 3, to: firstMonth) ?? firstMonth
            return [firstMonth, paddedEnd]
        }

        return [firstMonth, lastMonth]
    }

    @ChartContentBuilder
    private func expenseLineMarks(for category: ExpenseCategory) -> some ChartContent {
        let lineColor = resolvedExpenseLineColor(for: category)
        let lineWidth = resolvedExpenseLineWidth(for: category)
        let points = chartExpenseSums
            .filter { $0.transactionKind == .expense && $0.category == category }
            .sorted { $0.monthStart < $1.monthStart }
        let seriesKey = category.rawValue

        ForEach(points) { sum in
            LineMark(
                x: .value("Month", sum.monthStart),
                y: .value("Amount", sum.amount),
                series: .value("Category", seriesKey)
            )
            .interpolationMethod(.linear)
            .foregroundStyle(lineColor)
            .lineStyle(StrokeStyle(lineWidth: lineWidth))
        }
    }

    @ChartContentBuilder
    private func revenueLineMarks(for source: RevenueSourceType) -> some ChartContent {
        let lineColor = resolvedRevenueLineColor(for: source)
        let lineWidth = resolvedRevenueLineWidth(for: source)
        let points = chartRevenueSums
            .filter { $0.transactionKind == .income && $0.source == source }
            .sorted { $0.monthStart < $1.monthStart }
        let seriesKey = source.rawValue

        ForEach(points) { sum in
            LineMark(
                x: .value("Month", sum.monthStart),
                y: .value("Amount", sum.amount),
                series: .value("Category", seriesKey)
            )
            .interpolationMethod(.linear)
            .foregroundStyle(lineColor)
            .lineStyle(StrokeStyle(lineWidth: lineWidth))
        }
    }

    @ChartContentBuilder
    private var targetRuleMark: some ChartContent {
        if userSettings.isAdvancedSavingsEnabled, selectedTarget > 0 {
            RuleMark(y: .value("Target", selectedTarget))
                .foregroundStyle(Color(.label).opacity(0.8))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
        }
    }

    @AxisContentBuilder
    private func chartXAxisContent() -> some AxisContent {
        AxisMarks(values: chartMonthStarts) { _ in
            AxisGridLine()
            AxisValueLabel(format: .dateTime.month(.abbreviated))
        }
    }

    @AxisContentBuilder
    private func chartYAxisContent() -> some AxisContent {
        AxisMarks { value in
            AxisGridLine()
            AxisValueLabel {
                if let amount = value.as(Double.self) {
                    Text(formatAmount(amount))
                        .font(.caption2)
                }
            }
        }
    }

    private func resolvedExpenseLineColor(for category: ExpenseCategory) -> Color {
        guard case .expense(let selected) = focus else {
            return Color.gray.opacity(0.18)
        }

        if isComparisonEnabled {
            if category == selected {
                return nativeExpenseColor(for: category)
            }
            return nativeExpenseColor(for: category).opacity(0.35)
        }

        if category == selected {
            return nativeExpenseColor(for: category)
        }
        return Color.gray.opacity(0.18)
    }

    private func resolvedExpenseLineWidth(for category: ExpenseCategory) -> CGFloat {
        guard case .expense(let selected) = focus else { return 1.5 }
        return category == selected ? 3.5 : 1.5
    }

    private func resolvedRevenueLineColor(for source: RevenueSourceType) -> Color {
        guard case .revenue(let selected) = focus else {
            return Color.gray.opacity(0.18)
        }

        if isComparisonEnabled {
            if source == selected {
                return nativeRevenueColor(for: source)
            }
            return nativeRevenueColor(for: source).opacity(0.35)
        }

        if source == selected {
            return nativeRevenueColor(for: source)
        }
        return Color.gray.opacity(0.18)
    }

    private func resolvedRevenueLineWidth(for source: RevenueSourceType) -> CGFloat {
        guard case .revenue(let selected) = focus else { return 1.5 }
        return source == selected ? 3.5 : 1.5
    }

    private func nativeExpenseColor(for category: ExpenseCategory) -> Color {
        switch category {
        case .housing: return .purple
        case .transport: return .blue
        case .food: return .orange
        case .utilities: return .yellow
        case .entertainment: return .pink
        case .healthAndBeauty: return .teal
        case .misc: return .gray
        }
    }

    private func nativeRevenueColor(for source: RevenueSourceType) -> Color {
        switch source {
        case .salary: return .green
        case .freelance: return .teal
        case .realEstate: return .indigo
        case .dividends: return .mint
        case .misc: return .gray
        }
    }

    private func formatAmount(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencySymbol = userSettings.selectedCurrencySymbol
        return formatter.string(from: NSNumber(value: value))
            ?? "\(userSettings.selectedCurrencySymbol)\(String(format: "%.2f", value))"
    }
}

#Preview {
    @MainActor in
    CategoryTrendAnalyticsSheet(
        highlightedCategory: .food,
        expenseStreams: [],
        userSettings: PreviewModelContainer.defaultSettings,
        throughMonth: Date()
    )
}

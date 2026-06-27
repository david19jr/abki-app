//
//  SecureBleedDetailSheet.swift
//  BudgetKiller
//

import SwiftUI
import Charts
import LocalAuthentication

struct SecureBleedDetailSheet: View {
    @Environment(\.dismiss) private var dismiss

    let userSettings: UserProfileSettings
    let revenueStreams: [RevenueStream]
    let expenseStreams: [ExpenseStream]
    let selectedMonthDate: Date

    @State private var isUnlocked = false
    @State private var isAuthenticating = false
    @State private var cashSnapshot: CashStatusSnapshot?
    @State private var authFailed = false

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerSection

                        ZStack {
                            detailContent
                                .blur(radius: isUnlocked ? 0 : 14)
                                .allowsHitTesting(isUnlocked)

                            if !isUnlocked {
                                lockedOverlay
                            }
                        }
                        .padding(16)
                        .liquidGlassCard()

                        Button(action: { dismiss() }) {
                            Text("Dismiss")
                                .font(.headline)
                                .fontWeight(.semibold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Color.orange.opacity(0.9))
                                .cornerRadius(12)
                        }
                        .padding(.top, 4)
                    }
                    .padding()
                }
            }
            .navigationTitle("Capital Bleed")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear(perform: authenticateOnAppear)
        .onDisappear {
            isUnlocked = false
            cashSnapshot = nil
        }
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title3)
                .foregroundColor(.orange)

            VStack(alignment: .leading, spacing: 4) {
                Text("Secure Vault Detail")
                    .font(.headline)
                Text("Your cumulative liquid cash vault is below zero. Authenticate to review your protected financial snapshot.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .liquidGlassCard()
    }

    @ViewBuilder
    private var detailContent: some View {
        if let cashSnapshot {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "lock.shield.fill")
                        .foregroundColor(.green)
                    Text("analytics.cash_status")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Spacer()
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundColor(.green)
                }

                metricRow(
                    title: "analytics.liquid_cash",
                    amount: cashSnapshot.totalLiquidCash,
                    color: cashSnapshot.totalLiquidCash >= 0 ? .green : .red
                )
                metricRow(
                    title: "analytics.tax_reserves",
                    amount: cashSnapshot.accumulatedTaxReserves,
                    color: .orange
                )
                metricRow(
                    title: "analytics.savings",
                    amount: cashSnapshot.accumulatedSavings,
                    color: .blue
                )

                allocationChart(for: cashSnapshot)

                Divider()
                    .padding(.vertical, 4)

                expenseCategoryChart
            }
        } else {
            placeholderMetrics
        }
    }

    private var expenseCategoryTotals: [ExpenseCategoryTotal] {
        ExpenseBreakdownMathEngine.categoryTotals(
            expenses: expenseStreams,
            scope: .thisMonth,
            selectedMonth: selectedMonthDate
        )
    }

    @ViewBuilder
    private var expenseCategoryChart: some View {
        HStack {
            Image(systemName: "chart.pie.fill")
                .foregroundColor(.purple)
            Text("analytics.expense_breakdown")
                .font(.subheadline)
                .fontWeight(.semibold)
            Spacer()
        }

        Text("scope.this_month")
            .font(.caption2)
            .foregroundColor(.secondary)

        let slices = expenseChartSlices
        if slices.isEmpty {
            Text("analytics.no_expense_data")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 4)
        } else {
            Chart(slices) { slice in
                SectorMark(
                    angle: .value("Amount", slice.amount),
                    innerRadius: .ratio(0.58),
                    angularInset: 1.5
                )
                .foregroundStyle(slice.color)
                .cornerRadius(4)
            }
            .chartLegend(.hidden)
            .frame(height: 180)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(slices) { slice in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(slice.color)
                            .frame(width: 8, height: 8)
                        Text(slice.label)
                            .font(.caption2)
                        Spacer()
                        Text(formatAmount(slice.amount))
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundColor(slice.color)
                    }
                }
            }
        }
    }

    private var expenseChartSlices: [BleedExpenseChartSlice] {
        expenseCategoryTotals.map { total in
            BleedExpenseChartSlice(
                id: total.id,
                label: total.label,
                amount: total.amount,
                color: categoryColor(total.category)
            )
        }
    }

    private func categoryColor(_ category: ExpenseCategory) -> Color {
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

    private var lockedOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: isAuthenticating ? "hourglass" : "faceid")
                .font(.title2)
            Text(isAuthenticating ? "analytics.authenticating" : "analytics.unlock_prompt")
                .font(.footnote)
                .fontWeight(.medium)
                .multilineTextAlignment(.center)

            if authFailed {
                Button(action: authenticateOnAppear) {
                    Text("Try Again")
                        .font(.caption)
                        .fontWeight(.semibold)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .foregroundColor(.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private var placeholderMetrics: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("████████")
                .font(.title3)
                .fontWeight(.bold)
            Text("████████████████")
                .font(.caption)
            Text("████████████████████")
                .font(.caption)

            Divider()
                .padding(.vertical, 8)

            Text("████████")
                .font(.subheadline)
                .fontWeight(.semibold)
            Text("████████████████")
                .font(.caption)
            Text("████████████████████")
                .font(.caption)
        }
    }

    @ViewBuilder
    private func allocationChart(for snapshot: CashStatusSnapshot) -> some View {
        let slices = chartSlices(from: snapshot)
        if slices.isEmpty {
            Text("analytics.no_chart_data")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            Chart(slices) { slice in
                SectorMark(
                    angle: .value("Amount", slice.amount),
                    innerRadius: .ratio(0.58),
                    angularInset: 1.5
                )
                .foregroundStyle(slice.color)
                .cornerRadius(4)
            }
            .chartLegend(.hidden)
            .frame(height: 180)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(slices) { slice in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(slice.color)
                            .frame(width: 8, height: 8)
                        Text(slice.label)
                            .font(.caption2)
                        Spacer()
                        Text(formatAmount(slice.amount))
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundColor(slice.color)
                    }
                }
            }
        }
    }

    private func metricRow(title: LocalizedStringKey, amount: Double, color: Color) -> some View {
        HStack {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
            Spacer()
            Text(formatAmount(amount))
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(color)
        }
    }

    private func chartSlices(from snapshot: CashStatusSnapshot) -> [BleedAllocationSlice] {
        [
            BleedAllocationSlice(
                id: "liquid",
                label: "analytics.liquid_cash",
                amount: max(0, snapshot.totalLiquidCash),
                color: .green
            ),
            BleedAllocationSlice(
                id: "tax",
                label: "analytics.tax_reserves",
                amount: max(0, snapshot.accumulatedTaxReserves),
                color: .orange
            ),
            BleedAllocationSlice(
                id: "savings",
                label: "analytics.savings",
                amount: max(0, snapshot.accumulatedSavings),
                color: .blue
            ),
        ]
        .filter { $0.amount > 0 }
    }

    private func formatAmount(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencySymbol = userSettings.selectedCurrencySymbol
        return formatter.string(from: NSNumber(value: value))
            ?? "\(userSettings.selectedCurrencySymbol)\(String(format: "%.2f", value))"
    }

    private func authenticateOnAppear() {
        guard !isAuthenticating else { return }

        let context = LAContext()
        var error: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            authFailed = true
            return
        }

        isAuthenticating = true
        authFailed = false

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: String(localized: "auth.unlock_reason")
        ) { success, _ in
            DispatchQueue.main.async {
                isAuthenticating = false
                isUnlocked = success
                authFailed = !success
                if success {
                    cashSnapshot = CashStatusMathEngine.calculate(
                        revenues: revenueStreams,
                        expenses: expenseStreams,
                        savingsGoalPercentage: userSettings.monthlySavingsGoalPercentage,
                        asOf: selectedMonthDate
                    )
                } else {
                    cashSnapshot = nil
                }
            }
        }
    }
}

private struct BleedAllocationSlice: Identifiable {
    let id: String
    let label: LocalizedStringKey
    let amount: Double
    let color: Color
}

private struct BleedExpenseChartSlice: Identifiable {
    let id: String
    let label: String
    let amount: Double
    let color: Color
}

#Preview {
    @MainActor in
    SecureBleedDetailSheet(
        userSettings: PreviewModelContainer.defaultSettings,
        revenueStreams: [],
        expenseStreams: [],
        selectedMonthDate: Date()
    )
}

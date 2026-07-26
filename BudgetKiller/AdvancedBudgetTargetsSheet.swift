//
//  AdvancedBudgetTargetsSheet.swift
//  BudgetKiller
//

import SwiftUI

struct AdvancedBudgetTargetsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var userSettings: UserProfileSettings

    @State private var draftExpenseTargets: [ExpenseCategory: String] = [:]
    @State private var draftIncomeTargets: [RevenueSourceType: String] = [:]
    @State private var annualSavingsGoalDraftText = ""
    @State private var isAnnualSavingsGoalLocked = false
    @FocusState private var isAnnualSavingsGoalFieldFocused: Bool

    private let rowCornerRadius: CGFloat = 12
    private let capsuleCornerRadius: CGFloat = 10
    private let capsuleWidth: CGFloat = 130
    private let annualSavingsLockButtonWidth: CGFloat = 36

    private var parsedAnnualSavingsDraftValue: Double {
        Self.parseAmount(annualSavingsGoalDraftText)
    }

    private var isAnnualSavingsGoalLockActive: Bool {
        isAnnualSavingsGoalLocked
            && parsedAnnualSavingsDraftValue == userSettings.annualSavingsGoal
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Advanced Savings Targets")
                                .font(.headline)
                            Text("Set your ultimate yearly savings milestone alongside monthly income and spending goals for each master category. These power your traffic-light budget indicators and trend baselines.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(16)
                        .liquidGlassCard()

                        annualSavingsGoalRowCard

                        targetSection(
                            title: "Income Targets",
                            rows: {
                                ForEach(RevenueSourceType.allCases) { source in
                                    targetRowCard(
                                        title: source.localizedTitle,
                                        subtitle: "Monthly Expected Inflow",
                                        text: incomeDraftBinding(for: source)
                                    )
                                }
                            }
                        )

                        targetSection(
                            title: "Expense Targets",
                            rows: {
                                ForEach(ExpenseCategory.allCases) { category in
                                    targetRowCard(
                                        title: category.localizedTitle,
                                        subtitle: "Monthly Outflow Limit",
                                        text: expenseDraftBinding(for: category)
                                    )
                                }
                            }
                        )
                    }
                    .padding()
                }
            }
            .navigationTitle("Budget Targets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear(perform: seedDraftTargets)
        }
    }

    private var annualSavingsGoalRowCard: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Set Annual Savings Goal")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)

                Text("Ultimate Yearly Savings Milestone")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                numericInputCapsule(text: $annualSavingsGoalDraftText)
                    .focused($isAnnualSavingsGoalFieldFocused)

                annualSavingsGoalLockButton
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: rowCornerRadius, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        }
        .onChange(of: annualSavingsGoalDraftText) { _, newValue in
            let sanitized = Self.sanitizeDecimalInput(newValue)
            if sanitized != newValue {
                annualSavingsGoalDraftText = sanitized
            }
            if parsedAnnualSavingsDraftValue != userSettings.annualSavingsGoal {
                isAnnualSavingsGoalLocked = false
            }
        }
    }

    private var annualSavingsGoalLockButton: some View {
        Button(action: commitAnnualSavingsGoal) {
            Image(
                systemName: isAnnualSavingsGoalLockActive
                    ? "checkmark.circle.fill"
                    : "checkmark.circle"
            )
            .font(.body.weight(.semibold))
            .foregroundStyle(
                isAnnualSavingsGoalLockActive ? Color.white : Color.secondary
            )
            .frame(width: annualSavingsLockButtonWidth, height: 32)
            .background {
                Capsule(style: .continuous)
                    .fill(
                        isAnnualSavingsGoalLockActive
                            ? Color.blue
                            : Color.secondary.opacity(0.15)
                    )
            }
        }
        .buttonStyle(.plain)
        .disabled(isAnnualSavingsGoalLockActive)
        .animation(.spring(), value: isAnnualSavingsGoalLockActive)
        .accessibilityLabel(
            isAnnualSavingsGoalLockActive
                ? "Annual savings goal locked"
                : "Lock annual savings goal"
        )
    }

    private func targetSection<Rows: View>(
        title: String,
        @ViewBuilder rows: () -> Rows
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)
                .fontWeight(.bold)
                .padding(.horizontal, 4)

            VStack(spacing: 10) {
                rows()
            }
        }
    }

    private func targetRowCard(title: String, subtitle: String, text: Binding<String>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)

                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            Spacer()

            numericInputCapsule(text: text)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: rowCornerRadius, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        }
    }

    private func numericInputCapsule(text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            Text(userSettings.selectedCurrencySymbol)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.secondary)

            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .font(.subheadline)
                .fontWeight(.semibold)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: capsuleWidth)
        .background {
            RoundedRectangle(cornerRadius: capsuleCornerRadius, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
                .overlay {
                    RoundedRectangle(cornerRadius: capsuleCornerRadius, style: .continuous)
                        .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                }
        }
    }

    private func seedDraftTargets() {
        syncAnnualSavingsGoalDraftFromSettings()

        for category in ExpenseCategory.allCases {
            let stored = userSettings.budgetTarget(for: category)
            draftExpenseTargets[category] = stored > 0 ? Self.displayText(for: stored) : ""
        }

        for source in RevenueSourceType.allCases {
            let stored = userSettings.revenueBudgetTarget(for: source)
            draftIncomeTargets[source] = stored > 0 ? Self.displayText(for: stored) : ""
        }
    }

    private func expenseDraftBinding(for category: ExpenseCategory) -> Binding<String> {
        Binding(
            get: {
                draftExpenseTargets[category] ?? ""
            },
            set: { newText in
                let sanitized = Self.sanitizeDecimalInput(newText)
                draftExpenseTargets[category] = sanitized
                userSettings.setBudgetTarget(Self.parseAmount(sanitized), for: category)
            }
        )
    }

    private func incomeDraftBinding(for source: RevenueSourceType) -> Binding<String> {
        Binding(
            get: {
                draftIncomeTargets[source] ?? ""
            },
            set: { newText in
                let sanitized = Self.sanitizeDecimalInput(newText)
                draftIncomeTargets[source] = sanitized
                userSettings.setRevenueBudgetTarget(Self.parseAmount(sanitized), for: source)
            }
        )
    }

    private func syncAnnualSavingsGoalDraftFromSettings() {
        let value = userSettings.annualSavingsGoal
        annualSavingsGoalDraftText = value > 0 ? Self.displayText(for: value) : ""
        isAnnualSavingsGoalLocked = value > 0
    }

    private func commitAnnualSavingsGoal() {
        isAnnualSavingsGoalFieldFocused = false
        withAnimation(.spring()) {
            userSettings.annualSavingsGoal = parsedAnnualSavingsDraftValue
            isAnnualSavingsGoalLocked = true
        }
        HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
    }

    private static func sanitizeDecimalInput(_ input: String) -> String {
        var result = ""
        var hasDecimal = false

        for character in input {
            if character.isNumber {
                result.append(character)
            } else if character == "." && !hasDecimal {
                hasDecimal = true
                result.append(character)
            }
        }

        return result
    }

    private static func parseAmount(_ text: String) -> Double {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "." else { return 0 }
        return Double(trimmed) ?? 0
    }

    private static func displayText(for value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.2f", value)
    }
}

#Preview {
    @MainActor in
    AdvancedBudgetTargetsSheet(userSettings: PreviewModelContainer.defaultSettings)
}

import SwiftUI
import SwiftData
import LocalAuthentication

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var userSettingsList: [UserProfileSettings]

    @State private var activeSettings: UserProfileSettings?
    @State private var didAttemptBootstrap = false

    var body: some View {
        if let settings = activeSettings ?? userSettingsList.first {
            ContentRoot(userSettings: settings)
        } else {
            launchShell
        }
    }

    private var launchShell: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                ProgressView("app.starting_up")
            }
            .navigationTitle("ABKI")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear(perform: resolveSettingsSynchronously)
    }

    private func resolveSettingsSynchronously() {
        guard !didAttemptBootstrap else { return }
        didAttemptBootstrap = true

        if let existing = userSettingsList.first {
            existing.syncTrialExpirationFlag()
            try? modelContext.save()
            activeSettings = existing
            return
        }

        let settings = UserProfileSettings()
        settings.syncTrialExpirationFlag()
        modelContext.insert(settings)
        saveContext()
        activeSettings = settings
    }

    private func saveContext() {
        do {
            try modelContext.save()
        } catch {
            print("SwiftData save failed: \(error)")
        }
    }
}

// MARK: - Main UI (only mounted once persisted settings exist)

private struct QuickAmountEditTarget: Identifiable {
    let id: String
    let isExpense: Bool
    let title: String
    let initialAmount: Double
}

private struct ContentRoot: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var userSettings: UserProfileSettings

    @Query(sort: \RevenueStream.grossAmount, order: .reverse) private var revenueStreams: [RevenueStream]
    @Query(sort: \ExpenseStream.amount, order: .reverse) private var expenseStreams: [ExpenseStream]

    @State private var selectedMode: AppMode = .home
    @State private var activeDisplayAmount: String = "0"

    @State private var isLoggingExpense: Bool = false
    @State private var selectedRevenueSource: RevenueSourceType = .salary
    @State private var selectedExpenseCategory: ExpenseCategory = .housing
    @State private var selectedSubCategory: ExpenseSubCategory = ExpenseCategory.housing.defaultSubCategory
    @State private var selectedCadence: CashCadence = .recurring
    @State private var selectedFrequency: RecurrenceFrequency = .monthly
    @State private var isTaxed: Bool = false
    @State private var taxPercentage: Double = 0.15
    @State private var isShowingKeypadSheet: Bool = false
    @State private var isShowingBleedDetailSheet: Bool = false
    @State private var editingStreamId: String? = nil
    @State private var selectedMonthDate: Date = Date()
    @State private var isBootAuthenticated = false
    @State private var isBootAuthenticating = false
    @State private var didApplyDefaultLaunchScreen = false
    @State private var quickAmountEditTarget: QuickAmountEditTarget?
    @State private var isShowingOnboardingCarousel = false

    private var theme: AppAssetPalette {
        AppAssetPalette()
    }

    private var filteredRevenueStreams: [RevenueStream] {
        revenueStreams.filter {
            FinancialTimelineHelper.occurrencesInMonth(
                startDate: $0.startDate,
                endDate: $0.endDate,
                cadence: $0.cadence,
                frequency: $0.frequency,
                targetMonth: selectedMonthDate
            ) > 0
        }
    }

    private var filteredExpenseStreams: [ExpenseStream] {
        expenseStreams.filter {
            FinancialTimelineHelper.occurrencesInMonth(
                startDate: $0.startDate,
                endDate: $0.endDate,
                cadence: $0.cadence,
                frequency: $0.frequency,
                targetMonth: selectedMonthDate
            ) > 0
        }
    }

    private var totalMonthlyRevenue: Double {
        filteredRevenueStreams.reduce(0) { total, stream in
            let hits = occurrenceCount(for: stream)
            return total + (stream.netPeriodAmount * Double(hits))
        }
    }

    private var totalMonthlyExpenses: Double {
        filteredExpenseStreams.reduce(0) { total, stream in
            let hits = occurrenceCount(for: stream)
            return total + (stream.amount * Double(hits))
        }
    }

    private var netMonthlyCashflow: Double {
        totalMonthlyRevenue - totalMonthlyExpenses
    }

    /// Historical cumulative `totalLiquidCash` from the Face ID vault engine through the viewed month.
    private var cumulativeTotalLiquidCash: Double {
        CashStatusMathEngine.calculate(
            revenues: revenueStreams,
            expenses: expenseStreams,
            savingsGoalPercentage: userSettings.monthlySavingsGoalPercentage,
            asOf: selectedMonthDate
        ).totalLiquidCash
    }

    private var shouldShowCapitalBleedBanner: Bool {
        cumulativeTotalLiquidCash < 0
    }

    private var resolvedPreferredColorScheme: ColorScheme? {
        switch userSettings.darkModePreference {
        case "dark": .dark
        case "light": .light
        default: nil
        }
    }

    private var shouldShowTrialExpirationPaywall: Bool {
        !userSettings.isSilverUser && userSettings.hasExceededTrialWindow
    }

    var body: some View {
        Group {
            if userSettings.isBiometricBootEnabled && !isBootAuthenticated {
                BiometricBootGateView(
                    isAuthenticating: isBootAuthenticating,
                    onAuthenticate: { authenticateForBoot() }
                )
            } else {
                ZStack {
                    mainNavigationContent
                        .allowsHitTesting(!shouldShowTrialExpirationPaywall)

                    if shouldShowTrialExpirationPaywall {
                        TrialExpirationPaywallOverlay(
                            userSettings: userSettings,
                            onPurchaseSilver: handlePaywallSilverPurchase
                        )
                        .transition(.opacity)
                        .zIndex(10)
                    }

                    if isShowingOnboardingCarousel {
                        OnboardingCarouselOverlay(userSettings: userSettings) {
                            isShowingOnboardingCarousel = false
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                        .zIndex(30)
                    }
                }
                .animation(.spring(response: 0.5, dampingFraction: 0.82), value: isShowingOnboardingCarousel)
            }
        }
        .preferredColorScheme(resolvedPreferredColorScheme)
        .onAppear {
            refreshTrialExpirationState()
            evaluateBootAuthenticationIfNeeded()
            applyDefaultLaunchScreenIfNeeded()
            userSettings.attachOrphanStreams(revenues: revenueStreams, expenses: expenseStreams)
            presentOnboardingIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                refreshTrialExpirationState()
            }
        }
        .onChange(of: userSettings.isBiometricBootEnabled) { _, isEnabled in
            if !isEnabled {
                isBootAuthenticated = true
            } else {
                isBootAuthenticated = false
                evaluateBootAuthenticationIfNeeded()
            }
        }
    }

    private func applyDefaultLaunchScreenIfNeeded() {
        guard !didApplyDefaultLaunchScreen else { return }
        didApplyDefaultLaunchScreen = true
        selectedMode = userSettings.resolvedDefaultLaunchScreen == .chat ? .vault : .home
    }

    private func presentOnboardingIfNeeded() {
        guard !userSettings.hasCompletedOnboarding else { return }
        isShowingOnboardingCarousel = true
    }

    private func refreshTrialExpirationState() {
        userSettings.syncTrialExpirationFlag()
        try? modelContext.save()
    }

    private func handlePaywallSilverPurchase() {
        HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
        userSettings.hasLifetimeBasicAccess = true
        userSettings.syncTrialExpirationFlag()
        try? modelContext.save()
        selectedMode = .setup
    }

    private var mainNavigationContent: some View {
        NavigationView {
            ZStack {
                theme.fillBackground
                    .ignoresSafeArea()

                VStack(spacing: 12) {
                    appModeSegmentBar

                    switch selectedMode {
                    case .home:
                        financialDashboardView
                    case .business:
                        BusinessPlaceholderView(userSettings: userSettings)
                    case .vault:
                        AssistantChatView(
                            userSettings: userSettings,
                            selectedMonthDate: selectedMonthDate
                        )
                    case .setup:
                        SetupView(
                            userSettings: userSettings,
                            selectedMonthDate: selectedMonthDate
                        )
                    }
                }
            }
            .navigationTitle("ABKI")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isShowingKeypadSheet) {
                StreamEntrySheet(
                    theme: theme,
                    userSettings: userSettings,
                    selectedMonthDate: selectedMonthDate,
                    activeDisplayAmount: $activeDisplayAmount,
                    isLoggingExpense: $isLoggingExpense,
                    selectedRevenueSource: $selectedRevenueSource,
                    selectedExpenseCategory: $selectedExpenseCategory,
                    selectedSubCategory: $selectedSubCategory,
                    selectedCadence: $selectedCadence,
                    selectedFrequency: $selectedFrequency,
                    isTaxed: $isTaxed,
                    taxPercentage: $taxPercentage,
                    editingStreamId: $editingStreamId
                )
            }
            .sheet(isPresented: $isShowingBleedDetailSheet) {
                SecureBleedDetailSheet(
                    userSettings: userSettings,
                    revenueStreams: revenueStreams,
                    expenseStreams: expenseStreams,
                    selectedMonthDate: selectedMonthDate
                )
            }
            .sheet(item: $quickAmountEditTarget) { target in
                QuickAmountEditSheet(
                    target: target,
                    userSettings: userSettings,
                    onSave: { saveQuickAmountEdit(target: target, amount: $0) }
                )
            }
        }
    }

    private func evaluateBootAuthenticationIfNeeded() {
        guard userSettings.isBiometricBootEnabled else {
            isBootAuthenticated = true
            return
        }

        guard !isBootAuthenticated else { return }
        authenticateForBoot()
    }

    private var appModeSegmentBar: some View {
        HStack(spacing: 2) {
            ForEach(AppMode.allCases) { mode in
                Button {
                    guard selectedMode != mode else { return }
                    selectedMode = mode
                    HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
                } label: {
                    appModeSegmentLabel(for: mode)
                        .font(.footnote.weight(selectedMode == mode ? .semibold : .regular))
                        .foregroundStyle(selectedMode == mode ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if selectedMode == mode {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color(.systemBackground))
                                    .shadow(color: Color.black.opacity(0.06), radius: 1, x: 0, y: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode == .vault ? "AI Vault, Beta" : mode.localizedTitle)
                .accessibilityAddTraits(selectedMode == mode ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color(.tertiarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "picker.app_mode"))
    }

    @ViewBuilder
    private func appModeSegmentLabel(for mode: AppMode) -> some View {
        if mode == .vault {
            HStack(spacing: 4) {
                Text("AI Vault")
                Text(verbatim: "BETA")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.purple.opacity(0.15))
                    .cornerRadius(4)
            }
        } else {
            Text(mode.localizedTitle)
        }
    }

    private func authenticateForBoot() {
        guard !isBootAuthenticating else { return }

        let context = LAContext()
        var error: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            isBootAuthenticated = false
            return
        }

        isBootAuthenticating = true

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: String(localized: "auth.boot_reason")
        ) { success, _ in
            DispatchQueue.main.async {
                isBootAuthenticating = false
                if success {
                    HapticFeedbackEngine.triggerSuccessDoublePulse(enabled: userSettings.isHapticFeedbackEnabled)
                }
                isBootAuthenticated = success
            }
        }
    }

    // MARK: - Extracted Financial Dashboard Component
    private var financialDashboardView: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 12) {
            HStack {
                Button(action: { shiftMonth(by: -1) }) {
                    Image(systemName: "chevron.left.circle.fill")
                        .font(.title2)
                        .foregroundColor(isLoggingExpense ? theme.outflowRecurrent : theme.inflowRecurrent)
                }
                Spacer()
                Text(formatSelectedMonthYear(selectedMonthDate))
                    .font(.headline)
                    .fontWeight(.bold)
                    .frame(minWidth: 140)
                    .multilineTextAlignment(.center)
                Spacer()
                Button(action: { shiftMonth(by: 1) }) {
                    Image(systemName: "chevron.right.circle.fill")
                        .font(.title2)
                        .foregroundColor(isLoggingExpense ? theme.outflowRecurrent : theme.inflowRecurrent)
                }
            }
            .padding(.horizontal)
            .padding(.top, 4)

            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    summaryCard(title: "dashboard.total_inflow", amount: totalMonthlyRevenue, color: theme.inflowRecurrent)
                    summaryCard(title: "dashboard.total_outflow", amount: totalMonthlyExpenses, color: theme.outflowRecurrent)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("dashboard.net_cash_flow")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(formatAmountAsCurrency(netMonthlyCashflow))
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundColor(netMonthlyCashflow >= 0 ? .green : .red)
                    }
                    Spacer()
                    Image(systemName: netMonthlyCashflow >= 0 ? "arrow.up.forward.circle.fill" : "arrow.down.forward.circle.fill")
                        .font(.title)
                        .foregroundColor(netMonthlyCashflow >= 0 ? .green : .red)
                }
                .padding()
                .liquidGlassCard()
            }
            .padding(.horizontal)

            HStack(spacing: 16) {
                Button(action: {
                    isLoggingExpense = false
                    editingStreamId = nil
                    activeDisplayAmount = "0"
                    isTaxed = false
                    taxPercentage = 0.15
                    selectedCadence = .recurring
                    selectedFrequency = .monthly
                    selectedSubCategory = selectedExpenseCategory.defaultSubCategory
                    isShowingKeypadSheet = true
                }) {
                    Label("action.income", systemImage: "plus.circle.fill")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(theme.inflowRecurrent)
                        .cornerRadius(12)
                }

                Button(action: {
                    isLoggingExpense = true
                    editingStreamId = nil
                    activeDisplayAmount = "0"
                    selectedCadence = .recurring
                    selectedFrequency = .monthly
                    selectedExpenseCategory = .housing
                    selectedSubCategory = ExpenseCategory.housing.defaultSubCategory
                    isShowingKeypadSheet = true
                }) {
                    Label("action.expense", systemImage: "minus.circle.fill")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(theme.outflowRecurrent)
                        .cornerRadius(12)
                }
            }
            .padding(.horizontal)
            .padding(.top, 4)

            Text("Financial Streams")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)

            if shouldShowCapitalBleedBanner {
                Button(action: { isShowingBleedDetailSheet = true }) {
                    capitalBleedBanner
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
            }

            activeTransactionsFeedList
            }
        }
    }

    private var activeTransactionsFeedList: some View {
        List {
            Section(header: Text("streams.active_inflows_count \(filteredRevenueStreams.count)")) {
                if filteredRevenueStreams.isEmpty {
                    Text("No active income streams logged.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(filteredRevenueStreams, id: \.id) { stream in
                        Button(action: { prepareEditingContext(for: stream) }) {
                            revenueStreamRow(for: stream)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button {
                                HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
                                presentQuickAmountEdit(for: stream)
                            } label: {
                                Label("streams.edit_amount", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
                                deleteRevenueStream(stream)
                            } label: {
                                Label("streams.delete", systemImage: "trash.fill")
                            }
                            .tint(.red)
                        }
                    }
                }
            }
            Section(header: Text("Active Outflows (\(filteredExpenseStreams.count))")) {
                if filteredExpenseStreams.isEmpty {
                    Text("No active expenditures logged.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(filteredExpenseStreams, id: \.id) { stream in
                        Button(action: { prepareEditingContext(for: stream) }) {
                            expenseStreamRow(for: stream)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button {
                                HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
                                presentQuickAmountEdit(for: stream)
                            } label: {
                                Label("streams.edit_amount", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
                                deleteExpenseStream(stream)
                            } label: {
                                Label("streams.delete", systemImage: "trash.fill")
                            }
                            .tint(.red)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var capitalBleedBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundColor(.orange.opacity(0.85))

            Text("⚠️ Capital Bleed: You are currently spending from your rollover savings balance this month.")
                .font(.footnote)
                .foregroundColor(.primary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .liquidGlassCard()
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.orange.opacity(0.25), lineWidth: 1)
        }
    }

    private func occurrenceCount(for stream: RevenueStream) -> Int {
        FinancialTimelineHelper.occurrencesInMonth(
            startDate: stream.startDate,
            endDate: stream.endDate,
            cadence: stream.cadence,
            frequency: stream.frequency,
            targetMonth: selectedMonthDate
        )
    }

    private func occurrenceCount(for stream: ExpenseStream) -> Int {
        FinancialTimelineHelper.occurrencesInMonth(
            startDate: stream.startDate,
            endDate: stream.endDate,
            cadence: stream.cadence,
            frequency: stream.frequency,
            targetMonth: selectedMonthDate
        )
    }

    private func revenueMonthTotal(for stream: RevenueStream) -> Double {
        stream.netPeriodAmount * Double(occurrenceCount(for: stream))
    }

    private func expenseMonthTotal(for stream: ExpenseStream) -> Double {
        stream.amount * Double(occurrenceCount(for: stream))
    }

    private func revenueRateLabel(for stream: RevenueStream) -> String {
        let amount = formatAmountAsCurrency(stream.grossAmount)
        guard stream.cadence == .recurring else { return amount }
        return "\(amount) / \(frequencyRateSuffix(for: stream.frequency))"
    }

    private func expenseRateLabel(for stream: ExpenseStream) -> String {
        let amount = formatAmountAsCurrency(stream.amount)
        guard stream.cadence == .recurring else { return amount }
        return "\(amount) / \(frequencyRateSuffix(for: stream.frequency))"
    }

    private func frequencyRateSuffix(for frequency: RecurrenceFrequency) -> String {
        switch frequency {
        case .weekly: "week"
        case .biWeekly: "2 weeks"
        case .monthly: "month"
        case .yearly: "year"
        }
    }

    private func summaryCard(title: LocalizedStringKey, amount: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(formatAmountAsCurrency(amount))
                .font(.headline)
                .fontWeight(.bold)
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .liquidGlassCard()
    }

    @ViewBuilder
    private func revenueStreamRow(for stream: RevenueStream) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stream.sourceType.localizedTitle)
                        .foregroundColor(.primary)
                    Text(stream.cadence.localizedTitle)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text(revenueRateLabel(for: stream))
                    .fontWeight(.semibold)
                    .foregroundColor(theme.inflowRecurrent)
                    .multilineTextAlignment(.trailing)
            }

            Text("Total this month: \(formatAmountAsCurrency(revenueMonthTotal(for: stream)))")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private func expenseStreamRow(for stream: ExpenseStream) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ExpenseSubCategory.localizedTitle(stored: stream.subCategory, in: stream.mainCategory))
                        .foregroundColor(.primary)
                    Text("\(stream.mainCategory.localizedTitle) · \(stream.cadence == .recurring ? stream.frequency.localizedTitle : stream.cadence.localizedTitle)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text(expenseRateLabel(for: stream))
                    .fontWeight(.semibold)
                    .foregroundColor(theme.outflowRecurrent)
                    .multilineTextAlignment(.trailing)
            }

            Text("Total this month: \(formatAmountAsCurrency(expenseMonthTotal(for: stream)))")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func presentQuickAmountEdit(for stream: RevenueStream) {
        quickAmountEditTarget = QuickAmountEditTarget(
            id: stream.id,
            isExpense: false,
            title: stream.sourceType.localizedTitle,
            initialAmount: stream.grossAmount
        )
    }

    private func presentQuickAmountEdit(for stream: ExpenseStream) {
        quickAmountEditTarget = QuickAmountEditTarget(
            id: stream.id,
            isExpense: true,
            title: ExpenseSubCategory.localizedTitle(stored: stream.subCategory, in: stream.mainCategory),
            initialAmount: stream.amount
        )
    }

    private func saveQuickAmountEdit(target: QuickAmountEditTarget, amount: Double) {
        let streamId = target.id

        if target.isExpense {
            var descriptor = FetchDescriptor<ExpenseStream>(
                predicate: #Predicate { $0.id == streamId }
            )
            descriptor.fetchLimit = 1
            guard let stream = try? modelContext.fetch(descriptor).first else { return }
            stream.amount = max(0, amount)
        } else {
            var descriptor = FetchDescriptor<RevenueStream>(
                predicate: #Predicate { $0.id == streamId }
            )
            descriptor.fetchLimit = 1
            guard let stream = try? modelContext.fetch(descriptor).first else { return }
            stream.grossAmount = max(0, amount)
        }

        try? modelContext.save()
        quickAmountEditTarget = nil
    }

    private func deleteRevenueStream(_ stream: RevenueStream) {
        modelContext.delete(stream)
        try? modelContext.save()
    }

    private func deleteExpenseStream(_ stream: ExpenseStream) {
        modelContext.delete(stream)
        try? modelContext.save()
    }

    private func prepareEditingContext(for stream: RevenueStream) {
        isLoggingExpense = false
        editingStreamId = stream.id
        activeDisplayAmount = String(format: "%.2f", stream.grossAmount)
        selectedRevenueSource = stream.sourceType
        selectedCadence = stream.cadence
        selectedFrequency = stream.frequency
        isTaxed = stream.isTaxed
        taxPercentage = stream.taxPercentage
        selectedSubCategory = selectedExpenseCategory.defaultSubCategory
        isShowingKeypadSheet = true
    }

    private func prepareEditingContext(for stream: ExpenseStream) {
        isLoggingExpense = true
        editingStreamId = stream.id
        activeDisplayAmount = String(format: "%.2f", stream.amount)
        selectedExpenseCategory = stream.mainCategory
        selectedSubCategory = ExpenseSubCategory.resolve(stored: stream.subCategory, in: stream.mainCategory)
        selectedCadence = stream.cadence
        selectedFrequency = stream.frequency
        isShowingKeypadSheet = true
    }

    private func shiftMonth(by value: Int) {
        if let newDate = Calendar.current.date(byAdding: .month, value: value, to: selectedMonthDate) {
            selectedMonthDate = newDate
        }
    }

    private func formatAmountAsCurrency(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencySymbol = userSettings.selectedCurrencySymbol
        return formatter.string(from: NSNumber(value: value)) ?? "\(userSettings.selectedCurrencySymbol)\(value)"
    }

    private func formatSelectedMonthYear(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }
}

// MARK: - Entry Payload (value types only — no @Query access during commit)
private struct StreamEntryPayload {
    let amount: Double
    let isExpense: Bool
    let editingStreamId: String?
    let revenueSource: RevenueSourceType
    let expenseCategory: ExpenseCategory
    let subCategory: ExpenseSubCategory
    let cadence: CashCadence
    let frequency: RecurrenceFrequency
    let isTaxed: Bool
    let taxPercentage: Double
    let monthStart: Date
}

// MARK: - Isolated Entry Sheet (dismisses before persistence)
private struct StreamEntrySheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let theme: AppAssetPalette
    let userSettings: UserProfileSettings
    let selectedMonthDate: Date

    @Binding var activeDisplayAmount: String
    @Binding var isLoggingExpense: Bool
    @Binding var selectedRevenueSource: RevenueSourceType
    @Binding var selectedExpenseCategory: ExpenseCategory
    @Binding var selectedSubCategory: ExpenseSubCategory
    @Binding var selectedCadence: CashCadence
    @Binding var selectedFrequency: RecurrenceFrequency
    @Binding var isTaxed: Bool
    @Binding var taxPercentage: Double
    @Binding var editingStreamId: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                sheetHeader
                amountDisplay
                formInputPickersView
                CustomKeypadView(display: $activeDisplayAmount, theme: theme)
                actionButtonsPanel
            }
            .padding()
        }
        .presentationDetents([.fraction(0.85)])
        .presentationDragIndicator(.visible)
        .onAppear {
            syncSubCategoryToCategory()
        }
    }

    private var validatedSubCategoryBinding: Binding<ExpenseSubCategory> {
        Binding(
            get: {
                let options = selectedExpenseCategory.subCategories
                return options.contains(selectedSubCategory)
                    ? selectedSubCategory
                    : selectedExpenseCategory.defaultSubCategory
            },
            set: { selectedSubCategory = $0 }
        )
    }

    private var taxRatePercentBinding: Binding<Int> {
        Binding(
            get: { Int((taxPercentage * 100).rounded()) },
            set: { taxPercentage = Double($0) / 100.0 }
        )
    }

    private func syncSubCategoryToCategory() {
        guard isLoggingExpense else { return }
        let options = selectedExpenseCategory.subCategories
        if !options.contains(selectedSubCategory) {
            selectedSubCategory = selectedExpenseCategory.defaultSubCategory
        }
    }

    private var sheetHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(editingStreamId != nil
                    ? "entry.editing_lifecycle"
                    : (isLoggingExpense ? "entry.expense_block" : "entry.revenue_block"))
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(isLoggingExpense ? theme.outflowRecurrent : theme.inflowRecurrent)

                Group {
                    if isLoggingExpense {
                        Text("entry.category_format \(selectedExpenseCategory.localizedTitle) \(selectedSubCategory.localizedTitle)")
                    } else {
                        Text(selectedRevenueSource.localizedTitle)
                    }
                }
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            }
            Spacer()
            Button(action: { dismiss() }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.top)
    }

    private var amountDisplay: some View {
        HStack {
            Text(formatDisplayAsCurrency(activeDisplayAmount))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
            Spacer()
        }
        .padding()
        .background(theme.surfaceCard)
        .cornerRadius(12)
    }

    private var formInputPickersView: some View {
        VStack(spacing: 12) {
            if !isLoggingExpense {
                Picker("picker.source", selection: $selectedRevenueSource) {
                    ForEach(RevenueSourceType.allCases, id: \.self) { option in
                        Text(option.localizedTitle)
                            .tag(option)
                    }
                }
                .pickerStyle(.menu)
            } else {
                Picker("picker.category", selection: $selectedExpenseCategory) {
                    ForEach(ExpenseCategory.allCases, id: \.self) { option in
                        Text(option.localizedTitle)
                            .tag(option)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: selectedExpenseCategory) { _, newCategory in
                    selectedSubCategory = newCategory.defaultSubCategory
                }

                Picker("picker.subcategory", selection: validatedSubCategoryBinding) {
                    ForEach(selectedExpenseCategory.subCategories, id: \.self) { option in
                        Text(option.localizedTitle)
                            .tag(option)
                    }
                }
                .pickerStyle(.menu)
                .id(selectedExpenseCategory)
            }

            Divider()

            Picker("picker.cadence", selection: $selectedCadence) {
                ForEach(CashCadence.allCases, id: \.self) { option in
                    Text(option.localizedTitle)
                        .tag(option)
                }
            }
            .pickerStyle(.segmented)

            if selectedCadence == .recurring {
                Picker("picker.frequency", selection: $selectedFrequency) {
                    ForEach(RecurrenceFrequency.allCases, id: \.self) { option in
                        Text(option.localizedTitle)
                            .tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }

            if !isLoggingExpense {
                Toggle(isOn: $isTaxed) {
                    Text("entry.apply_tax")
                        .font(.subheadline)
                }

                if isTaxed {
                    VStack(spacing: 4) {
                        HStack {
                            Text("entry.tax_rate_label")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                            Spacer()
                            Text("\(taxRatePercentBinding.wrappedValue)%")
                                .font(.footnote)
                                .fontWeight(.bold)
                                .foregroundColor(theme.inflowRecurrent)
                        }

                        Picker("picker.tax_rate", selection: taxRatePercentBinding) {
                            ForEach(1...40, id: \.self) { rate in
                                Text("\(rate)%")
                                    .tag(rate)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(height: 100)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding()
        .background(theme.surfaceCard)
        .cornerRadius(12)
    }

    private var actionButtonsPanel: some View {
        VStack(spacing: 8) {
            Button(action: confirmEntry) {
                Text(editingStreamId != nil ? "entry.update_recurrences" : "entry.confirm_save")
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background((Double(activeDisplayAmount) ?? 0) > 0
                        ? (isLoggingExpense ? theme.outflowRecurrent : theme.inflowRecurrent)
                        : Color.gray)
                    .cornerRadius(12)
            }
            .disabled((Double(activeDisplayAmount) ?? 0) <= 0)

            if editingStreamId != nil {
                Button(action: deleteFutureEntry) {
                    Text("entry.delete_recurrences")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color(.systemGray6))
                        .cornerRadius(12)
                }
            }
        }
    }

    @MainActor
    private func confirmEntry() {
        guard let value = Double(activeDisplayAmount), value > 0 else { return }

        let payload = StreamEntryPayload(
            amount: value,
            isExpense: isLoggingExpense,
            editingStreamId: editingStreamId,
            revenueSource: selectedRevenueSource,
            expenseCategory: selectedExpenseCategory,
            subCategory: selectedSubCategory,
            cadence: selectedCadence,
            frequency: selectedFrequency,
            isTaxed: isTaxed,
            taxPercentage: taxPercentage,
            monthStart: startOfSelectedMonth
        )

        editingStreamId = nil
        dismiss()

        Task { @MainActor in
            await Task.yield()
            persistEntry(payload)
        }
    }

    @MainActor
    private func deleteFutureEntry() {
        guard let streamId = editingStreamId else { return }
        let isExpense = isLoggingExpense
        let month = selectedMonthDate

        editingStreamId = nil
        dismiss()

        Task { @MainActor in
            await Task.yield()
            if isExpense {
                sealOrDeleteExpenseStream(id: streamId, selectedMonth: month)
            } else {
                sealOrDeleteRevenueStream(id: streamId, selectedMonth: month)
            }
        }
    }

    private var startOfSelectedMonth: Date {
        Calendar.current.date(
            from: Calendar.current.dateComponents([.year, .month], from: selectedMonthDate)
        ) ?? selectedMonthDate
    }

    @MainActor
    private func persistEntry(_ payload: StreamEntryPayload) {
        if let streamId = payload.editingStreamId {
            if payload.isExpense {
                sealOrDeleteExpenseStream(id: streamId, selectedMonth: payload.monthStart)
                insertExpense(from: payload)
            } else {
                sealOrDeleteRevenueStream(id: streamId, selectedMonth: payload.monthStart)
                insertRevenue(from: payload)
            }
        } else if payload.isExpense {
            insertExpense(from: payload)
        } else {
            insertRevenue(from: payload)
        }
    }

    @MainActor
    private func insertExpense(from payload: StreamEntryPayload) {
        let stream = ExpenseStream(
            mainCategory: payload.expenseCategory,
            subCategory: payload.subCategory.rawValue,
            amount: payload.amount,
            cadence: payload.cadence,
            frequency: payload.frequency,
            startDate: payload.monthStart,
            endDate: nil
        )
        userSettings.attachExpenseStream(stream)
        modelContext.insert(stream)
    }

    @MainActor
    private func insertRevenue(from payload: StreamEntryPayload) {
        let stream = RevenueStream(
            name: payload.revenueSource.rawValue,
            sourceType: payload.revenueSource,
            grossAmount: payload.amount,
            isTaxed: payload.isTaxed,
            taxPercentage: payload.taxPercentage,
            cadence: payload.cadence,
            frequency: payload.frequency,
            startDate: payload.monthStart,
            endDate: nil
        )
        userSettings.attachRevenueStream(stream)
        modelContext.insert(stream)
    }

    @MainActor
    private func sealOrDeleteExpenseStream(id: String, selectedMonth: Date) {
        var descriptor = FetchDescriptor<ExpenseStream>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        guard let existing = try? modelContext.fetch(descriptor).first else { return }

        if existing.cadence == .recurring {
            if let historicalEnd = FinancialTimelineHelper.getPriorMonthEnd(for: selectedMonth) {
                existing.endDate = historicalEnd
            }
        } else {
            modelContext.delete(existing)
        }
    }

    @MainActor
    private func sealOrDeleteRevenueStream(id: String, selectedMonth: Date) {
        var descriptor = FetchDescriptor<RevenueStream>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        guard let existing = try? modelContext.fetch(descriptor).first else { return }

        if existing.cadence == .recurring {
            if let historicalEnd = FinancialTimelineHelper.getPriorMonthEnd(for: selectedMonth) {
                existing.endDate = historicalEnd
            }
        } else {
            modelContext.delete(existing)
        }
    }

    private func formatDisplayAsCurrency(_ text: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencySymbol = userSettings.selectedCurrencySymbol
        return formatter.string(from: NSNumber(value: Double(text) ?? 0))
            ?? "\(userSettings.selectedCurrencySymbol)\(text)"
    }
}

// MARK: - Quick Amount Edit Sheet

private struct QuickAmountEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    let target: QuickAmountEditTarget
    let userSettings: UserProfileSettings
    let onSave: (Double) -> Void

    @State private var amountText: String
    @FocusState private var isAmountFocused: Bool

    init(
        target: QuickAmountEditTarget,
        userSettings: UserProfileSettings,
        onSave: @escaping (Double) -> Void
    ) {
        self.target = target
        self.userSettings = userSettings
        self.onSave = onSave
        _amountText = State(initialValue: String(format: "%.2f", target.initialAmount))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(target.title)
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Text(userSettings.selectedCurrencySymbol)
                        .font(.title2)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)

                    TextField("streams.quick_amount_placeholder", text: $amountText)
                        .keyboardType(.decimalPad)
                        .font(.title2)
                        .fontWeight(.bold)
                        .focused($isAmountFocused)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .liquidGlassCard()

                Button(action: saveAmount) {
                    Text("streams.save_amount")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                        .background(Color.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .disabled(parsedAmount == nil)

                Spacer()
            }
            .padding(20)
            .navigationTitle("streams.edit_amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("alert.cancel") { dismiss() }
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    isAmountFocused = true
                }
            }
        }
        .presentationDetents([.height(240)])
        .presentationDragIndicator(.visible)
    }

    private var parsedAmount: Double? {
        let normalized = amountText
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(normalized), value >= 0 else { return nil }
        return value
    }

    private func saveAmount() {
        guard let amount = parsedAmount else { return }
        onSave(amount)
        dismiss()
    }
}

// MARK: - Trial Expiration Paywall

private struct TrialExpirationPaywallOverlay: View {
    @Bindable var userSettings: UserProfileSettings
    let onPurchaseSilver: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.clear)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                Image(systemName: "lock.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.purple, .orange],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("paywall.trial_concluded_title")
                    .font(.title3)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("paywall.trial_concluded_subtitle")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onPurchaseSilver) {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "infinity.circle.fill")
                            .foregroundColor(.purple)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("paywall.get_silver_access")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundColor(.primary)
                                .multilineTextAlignment(.leading)

                            Text("setup.lifetime_unlock_subtitle")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            Text("setup.silver_tier_price")
                                .font(.footnote)
                                .fontWeight(.bold)
                                .foregroundColor(.secondary)

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                        .multilineTextAlignment(.trailing)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.purple.opacity(0.25), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .liquidGlassCard()
            .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - Biometric Boot Gate
private struct BiometricBootGateView: View {
    let isAuthenticating: Bool
    let onAuthenticate: () -> Void

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "faceid")
                    .font(.system(size: 56))
                    .foregroundStyle(.blue)

                Text("app.title")
                    .font(.title2)
                    .fontWeight(.bold)

                Text("auth.boot_gate_message")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Button(action: onAuthenticate) {
                    Label("auth.boot_unlock", systemImage: "lock.open.fill")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.blue)
                        .cornerRadius(12)
                }
                .padding(.horizontal, 40)
                .disabled(isAuthenticating)
            }
            .padding()
            .liquidGlassCard()
            .padding(.horizontal, 24)

            if isAuthenticating {
                ProgressView("auth.boot_unlock")
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
    }
}

#Preview("Dashboard") {
    @MainActor in
    ContentView()
        .modelContainer(PreviewModelContainer.shared)
}

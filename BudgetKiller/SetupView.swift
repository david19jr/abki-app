import SwiftUI
import SwiftData
import LocalAuthentication
import UIKit
import Charts

struct SetupView: View {
    @Bindable var userSettings: UserProfileSettings
    let selectedMonthDate: Date
    @Query private var revenueStreams: [RevenueStream]
    @Query private var expenseStreams: [ExpenseStream]
    
    // Local presentation alerts
    @State private var showingAuthAlert: Bool = false
    @State private var authAlertMessage: String = ""
    @State private var showClassyToast: Bool = false
    @State private var classyToastMessage: String = ""
    @State private var showSecureHandshakeSheet: Bool = false
    @State private var subscriptionColorCycleStep: Int? = nil
    @State private var isCashStatusUnlocked: Bool = false
    @State private var isEvaluatingBiometrics: Bool = false
    @State private var expenseBreakdownScope: ExpenseBreakdownScope = .thisMonth
    @State private var showingLanguageAlert: Bool = false
    @State private var isShowingTipsReferenceGuide: Bool = false

    private var expenseCategoryTotals: [ExpenseCategoryTotal] {
        guard isCashStatusUnlocked else { return [] }
        return ExpenseBreakdownMathEngine.categoryTotals(
            expenses: expenseStreams,
            scope: expenseBreakdownScope,
            selectedMonth: selectedMonthDate
        )
    }

    private var countryCurrencySelectionBinding: Binding<String> {
        Binding(
            get: {
                CountryCurrencyCatalog.resolvedID(for: userSettings.selectedCurrencyCode)
            },
            set: { newID in
                userSettings.selectedCurrencyCode = newID
                if let match = CountryCurrencyCatalog.option(for: newID) {
                    userSettings.selectedCurrencySymbol = match.symbol
                }
            }
        )
    }

    private var darkModePreferenceBinding: Binding<String> {
        Binding(
            get: { userSettings.darkModePreference },
            set: { userSettings.darkModePreference = $0 }
        )
    }

    private var defaultLaunchScreenBinding: Binding<String> {
        Binding(
            get: { userSettings.defaultLaunchScreen },
            set: { userSettings.defaultLaunchScreen = $0 }
        )
    }

    private var themeIconName: String {
        switch userSettings.resolvedDarkModePreference {
        case .dark: "moon.stars.fill"
        case .light: "sun.max.fill"
        case .system: "circle.lefthalf.filled"
        }
    }

    private var themeIconColor: Color {
        switch userSettings.resolvedDarkModePreference {
        case .dark: .purple
        case .light: .orange
        case .system: .blue
        }
    }

    @ViewBuilder
    private func preferenceCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlassCard()
    }
    
    var body: some View {
        ZStack(alignment: .top) {
            setupList

            if showClassyToast {
                classyTopToast
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }

            if showSecureHandshakeSheet {
                SecureHandshakeCompleteOverlay {
                    beginSilverTierRevealCeremony()
                }
                .transition(.scale(scale: 0.94).combined(with: .opacity))
                .zIndex(2)
            }

            if isShowingTipsReferenceGuide {
                OnboardingCarouselOverlay(userSettings: userSettings) {
                    isShowingTipsReferenceGuide = false
                }
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
                .zIndex(20)
            }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0), value: showClassyToast)
        .animation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0), value: showSecureHandshakeSheet)
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: isShowingTipsReferenceGuide)
        .alert(isPresented: $showingAuthAlert) {
            Alert(title: Text("alert.system_title"), message: Text(authAlertMessage), dismissButton: .default(Text("alert.dismiss")))
        }
        .alert("alert.language_title", isPresented: $showingLanguageAlert) {
            Button("alert.open_settings") {
                openSystemLanguageSettings()
            }
            Button("alert.cancel", role: .cancel) { }
        } message: {
            Text("alert.language_message")
        }
    }

    private var setupList: some View {
        List {
            // MARK: - 1. USER PROFILE & ACCOUNT BLOCK
            Section(header: Text("setup.profile_auth")) {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill.badge.checkmark")
                        .font(.system(size: 40))
                        .foregroundColor(.blue)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(userSettings.userName)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Text(userSettings.userEmail.isEmpty ? "setup.local_profile" : LocalizedStringKey(userSettings.userEmail))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
                
                Button(action: { triggerMockAuthFlow() }) {
                    HStack {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(userSettings.userEmail.isEmpty ? "setup.link_account" : "setup.switch_account")
                    }
                    .font(.footnote)
                    .fontWeight(.medium)
                }
            }
            
            // MARK: - 2. SUBSCRIPTION BLUEPRINT
            Section(header: Text("setup.subscription")) {
                SubscriptionBlueprintCard(
                    userSettings: userSettings,
                    colorCycleStep: subscriptionColorCycleStep,
                    isCeremonyPending: showSecureHandshakeSheet && subscriptionColorCycleStep == nil
                ) {
                    handleSilverTierPurchaseSuccess()
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            
            // MARK: - 3. MANDATORY SECURITY PROTOCOLS
            Section(header: Text("setup.security")) {
                preferenceCard {
                    Toggle(isOn: $userSettings.isBiometricBootEnabled) {
                        HStack {
                            Image(systemName: "faceid")
                                .foregroundColor(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("setup.biometrics_boot")
                                    .font(.subheadline)
                                Text("setup.biometrics_hint")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            // MARK: - 3b. SECURE FINANCIAL ANALYTICS (unified)
            Section(header: Text("analytics.title")) {
                SecureAnalyticsDashboard(
                    userSettings: userSettings,
                    isUnlocked: isCashStatusUnlocked,
                    isAuthenticating: isEvaluatingBiometrics,
                    savingsGoalPercentage: $userSettings.monthlySavingsGoalPercentage,
                    expenseScope: $expenseBreakdownScope,
                    categoryTotals: expenseCategoryTotals,
                    expenseStreams: expenseStreams,
                    revenueStreams: revenueStreams,
                    selectedMonthDate: selectedMonthDate,
                    onTapAuthenticate: { authenticateForCashStatus() }
                )
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .onDisappear {
                isCashStatusUnlocked = false
                expenseBreakdownScope = .thisMonth
            }
            
            // MARK: - 4. REGIONAL LOCALIZATION VALUES
            Section(header: Text("setup.global_prefs")) {
                preferenceCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "coloncurrencysign.circle")
                                .foregroundColor(.orange)
                            Text("setup.currency_context")
                                .font(.subheadline)
                            Spacer()
                            Text(userSettings.selectedCurrencySymbol)
                                .font(.subheadline)
                                .fontWeight(.bold)
                                .foregroundColor(.orange)
                        }

                        Picker(selection: countryCurrencySelectionBinding, label: Text("setup.currency_context")) {
                            ForEach(CountryCurrencyCatalog.all) { option in
                                Text("\(option.label) · \(option.symbol)")
                                    .tag(option.id)
                            }
                        }
                        .labelsHidden()
                        .onAppear {
                            persistCanonicalCurrencySelectionIfNeeded()
                        }
                        .onChange(of: userSettings.selectedCurrencyCode) { _, _ in
                            persistCanonicalCurrencySelectionIfNeeded()
                        }
                    }
                }

                preferenceCard {
                    Button(action: { showingLanguageAlert = true }) {
                        HStack(spacing: 12) {
                            Image(systemName: "globe")
                                .foregroundColor(.blue)
                                .font(.title3)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("setup.app_language")
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                                Text("setup.language_options")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                preferenceCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: themeIconName)
                                .foregroundColor(themeIconColor)
                            Text("setup.appearance")
                                .font(.subheadline)
                        }

                        Picker(selection: darkModePreferenceBinding, label: Text("setup.appearance")) {
                            ForEach(DarkModePreference.allCases) { option in
                                Text(option.localizedTitle).tag(option.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                }

                preferenceCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "arrow.triangle.branch")
                                .foregroundColor(.teal)
                            Text("setup.default_launch_screen")
                                .font(.subheadline)
                        }

                        Picker(selection: defaultLaunchScreenBinding, label: Text("setup.default_launch_screen")) {
                            ForEach(DefaultLaunchScreen.allCases) { option in
                                Text(option.localizedTitle).tag(option.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                }

                preferenceCard {
                    Toggle(isOn: $userSettings.isHapticFeedbackEnabled) {
                        HStack {
                            Image(systemName: "waveform.path")
                                .foregroundColor(.indigo)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("setup.haptic_feedback")
                                    .font(.subheadline)
                                Text("setup.haptic_feedback_hint")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            // MARK: - 5. DATA MANAGEMENT
            Section(header: Text("setup.data_management")) {
                preferenceCard {
                    Button(action: { exportFinancialLedger() }) {
                        HStack(spacing: 12) {
                            Image(systemName: "square.and.arrow.up")
                                .foregroundColor(.blue)
                                .font(.title3)

                            Text("setup.export_ledger_csv")
                                .font(.subheadline)
                                .foregroundColor(.primary)

                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            // MARK: - 5b. TIPS & TRICKS REFERENCE
            Section {
                preferenceCard {
                    Button(action: { isShowingTipsReferenceGuide = true }) {
                        HStack(spacing: 12) {
                            Text("💡 Tips & Tricks Reference Guide")
                                .font(.subheadline)
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            // MARK: - 5c. ABOUT ABKI
            Section(header: Text("ABOUT ABKI")) {
                aboutABKISectionCard
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            // MARK: - 6. LEGAL
            Section(header: Text("setup.privacy_policy_title")) {
                Text("setup.privacy_policy_body")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .listStyle(.insetGrouped)
        .scrollIndicators(.visible)
        .contentShape(Rectangle())
        .onChange(of: userSettings.darkModePreference) { _, _ in
            HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
        }
        .onChange(of: userSettings.defaultLaunchScreen) { _, _ in
            HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
        }
        .onChange(of: userSettings.selectedCurrencyCode) { _, _ in
            HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
        }
    }

    private var appSoftwareVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var appBuildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    private var aboutABKISectionCard: some View {
        preferenceCard {
            VStack(alignment: .leading, spacing: 16) {
                Text("ABKI")
                    .font(.system(.title2, design: .rounded))
                    .fontWeight(.bold)
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text("ABKI was built from the heart around 3 core pillars to help you easily take total control of your money:")
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 12) {
                    aboutPillarRow(
                        emoji: "✨",
                        title: "Simplicity",
                        detail: "Clean, zero-friction tracking"
                    )
                    aboutPillarRow(
                        emoji: "🛡️",
                        title: "Security",
                        detail: "100% on-device local sovereignty, zero external data scraping"
                    )
                    aboutPillarRow(
                        emoji: "📊",
                        title: "Granularity",
                        detail: "Clean category tracking for every single detail of your wealth."
                    )
                }

                Text("We hope you love using our platform as much as we loved creating it, and that it helps you confidently hit every single one of your financial milestones.")
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Designed and Developed with ❤️ in Panama 🇵🇦")
                    .font(.system(.caption, design: .rounded))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)

                Divider()
                    .padding(.vertical, 2)

                HStack(alignment: .firstTextBaseline) {
                    Text("Software Version")
                        .font(.system(.subheadline, design: .rounded))
                        .fontWeight(.medium)
                        .foregroundColor(.primary)

                    Spacer(minLength: 12)

                    Text("\(appSoftwareVersion) (\(appBuildNumber))")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.trailing)
                }

                Button(action: checkForAppStoreUpdates) {
                    HStack(spacing: 12) {
                        Text("🔄 Check for Updates")
                            .font(.system(.subheadline, design: .rounded))
                            .fontWeight(.medium)
                            .foregroundColor(.primary)

                        Spacer()

                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func aboutPillarRow(emoji: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(emoji)
                .font(.system(.body, design: .rounded))
                .frame(width: 24, alignment: .center)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)

                Text(detail)
                    .font(.system(.caption, design: .rounded))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func checkForAppStoreUpdates() {
        HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
        guard let url = URL(string: "itms-apps://://apple.com") else { return }
        UIApplication.shared.open(url)
    }

    private var classyTopToast: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.body.weight(.semibold))
                .foregroundColor(Color(red: 0.0, green: 0.78, blue: 0.42))

            Text(classyToastMessage)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .overlay {
            Capsule()
                .stroke(Color.white.opacity(0.6), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 6)
        .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
        .accessibilityAddTraits(.isStaticText)
    }

    private func presentClassyPurchaseToast(_ message: String) {
        classyToastMessage = message
        withAnimation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0)) {
            showClassyToast = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0)) {
                showClassyToast = false
            }
        }
    }

    /// Simulates a successful StoreKit lifetime purchase token and opens the verification sheet.
    private func handleSilverTierPurchaseSuccess() {
        userSettings.hasLifetimeBasicAccess = true
        withAnimation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0)) {
            showSecureHandshakeSheet = true
        }
    }

    private func beginSilverTierRevealCeremony() {
        withAnimation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0)) {
            showSecureHandshakeSheet = false
        }

        let stepInterval = 0.25
        for step in 0..<6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + stepInterval * Double(step)) {
                withAnimation(.easeInOut(duration: 0.22)) {
                    subscriptionColorCycleStep = step
                }
            }
        }

        let completionDelay = stepInterval * 6 + 0.35
        DispatchQueue.main.asyncAfter(deadline: .now() + completionDelay) {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0)) {
                subscriptionColorCycleStep = nil
            }
            presentClassyPurchaseToast(String(localized: "setup.silver_tier_toast"))
        }
    }
    
    // MARK: - Simulated Federated Verification Sign-In Method
    private func triggerMockAuthFlow() {
        userSettings.userName = "Alex Pro"
        userSettings.userEmail = "alex.pro@budgetkiller.com"
        authAlertMessage = String(localized: "alert.account_linked")
        showingAuthAlert = true
    }

    private func exportFinancialLedger() {
        HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)

        let csv = LedgerCSVExportEngine.generateLedgerCSV(
            profile: userSettings,
            revenueStreams: revenueStreams,
            expenseStreams: expenseStreams
        )

        do {
            let fileURL = try LedgerCSVExportEngine.writeTemporaryCSVFile(csv: csv)
            ShareSheetPresenter.present(activityItems: [fileURL])
        } catch {
            authAlertMessage = String(localized: "setup.export_failed")
            showingAuthAlert = true
        }
    }

    private func authenticateForCashStatus() {
        guard !isEvaluatingBiometrics else { return }

        if isCashStatusUnlocked {
            isCashStatusUnlocked = false
            return
        }

        let context = LAContext()
        var error: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            authAlertMessage = String(localized: "alert.biometrics_unavailable")
            showingAuthAlert = true
            isCashStatusUnlocked = false
            return
        }

        isEvaluatingBiometrics = true

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: String(localized: "auth.unlock_reason")
        ) { success, _ in
            DispatchQueue.main.async {
                isEvaluatingBiometrics = false
                isCashStatusUnlocked = success
                if success {
                    HapticFeedbackEngine.triggerSuccessDoublePulse(enabled: userSettings.isHapticFeedbackEnabled)
                }
            }
        }
    }

    private func persistCanonicalCurrencySelectionIfNeeded() {
        let canonical = CountryCurrencyCatalog.canonicalize(
            storedID: userSettings.selectedCurrencyCode,
            symbol: userSettings.selectedCurrencySymbol
        )
        userSettings.selectedCurrencyCode = canonical.id
        userSettings.selectedCurrencySymbol = canonical.symbol
    }

    private func openSystemLanguageSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

private struct BudgetTrafficStyle {
    let color: Color
    let arrow: String
    let isWealthExplosion: Bool

    private static let coral = Color(red: 0.9, green: 0.35, blue: 0.3)

    static let wealthExplosionPrismGradient = LinearGradient(
        colors: [.orange, .yellow, Color.teal, .purple, .pink],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let noTarget = BudgetTrafficStyle(
        color: .secondary,
        arrow: " ↔ N/A",
        isWealthExplosion: false
    )

    static func evaluateExpense(spent: Double, target: Double) -> BudgetTrafficStyle {
        guard target > 0 else { return noTarget }
        let ratio = spent / target
        if ratio <= 0.8 {
            return BudgetTrafficStyle(color: .secondary, arrow: " ↓", isWealthExplosion: false)
        }
        if ratio <= 1.1 {
            return BudgetTrafficStyle(color: .green, arrow: " ↔", isWealthExplosion: false)
        }
        return BudgetTrafficStyle(color: coral, arrow: " ↑", isWealthExplosion: false)
    }

    static func evaluateIncome(earned: Double, target: Double) -> BudgetTrafficStyle {
        guard target > 0 else { return noTarget }
        let ratio = earned / target
        if ratio < 0.8 {
            return BudgetTrafficStyle(color: coral, arrow: " ↓", isWealthExplosion: false)
        }
        if ratio <= 1.15 {
            return BudgetTrafficStyle(color: .green, arrow: " ↔", isWealthExplosion: false)
        }
        return BudgetTrafficStyle(color: .green, arrow: " ↑", isWealthExplosion: true)
    }
}

private enum CashStatusChartMode: String, CaseIterable, Identifiable {
    case currentFlow
    case incomeType
    case ytdReserve

    var id: String { rawValue }

    var localizedTitle: LocalizedStringKey {
        switch self {
        case .currentFlow: "cash_status.current_flow"
        case .incomeType: "cash_status.income_type"
        case .ytdReserve: "cash_status.ytd_reserve"
        }
    }

    var isPrivacyProtected: Bool {
        self == .ytdReserve
    }
}

private enum TrendAnalyticsSelection: Identifiable {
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
}

private enum BudgetStatusKind {
    case expense
    case income
}

private struct CashAllocationSlice: Identifiable {
    let id: String
    let label: LocalizedStringKey
    let amount: Double
    let color: Color
    var usesPrismGradient: Bool = false
}

private struct ExpenseCategoryChartSlice: Identifiable {
    let id: String
    let category: ExpenseCategory
    let label: String
    let amount: Double
    let color: Color
}

private struct RevenueSourceChartSlice: Identifiable {
    let id: String
    let source: RevenueSourceType
    let label: String
    let amount: Double
    let color: Color
}

private struct SecureAnalyticsDashboard: View {
    @Bindable var userSettings: UserProfileSettings
    let isUnlocked: Bool
    let isAuthenticating: Bool
    @Binding var savingsGoalPercentage: Double
    @Binding var expenseScope: ExpenseBreakdownScope
    let categoryTotals: [ExpenseCategoryTotal]
    let expenseStreams: [ExpenseStream]
    let revenueStreams: [RevenueStream]
    let selectedMonthDate: Date
    let onTapAuthenticate: () -> Void

    @State private var showingBudgetTargetsSheet = false
    @State private var selectedTrend: TrendAnalyticsSelection?
    @State private var cashStatusChartMode: CashStatusChartMode = .currentFlow
    @State private var hasOpenedFinancialAnalytics = false
    @State private var annualSavingsGoalDraftText = ""
    @State private var isAnnualSavingsGoalLocked = false
    @FocusState private var isAnnualSavingsGoalFieldFocused: Bool

    private let statusCapsuleWidth: CGFloat = 130
    private let annualSavingsLockButtonWidth: CGFloat = 36
    private let lockedCardMinHeight: CGFloat = 132
    private let cashStatusPickerMinHeight: CGFloat = 32

    private var currentFlowSnapshot: CashStatusSnapshot {
        CashStatusMathEngine.currentMonthFlow(
            revenues: revenueStreams,
            expenses: expenseStreams,
            savingsGoalPercentage: savingsGoalPercentage,
            targetMonth: selectedMonthDate
        )
    }

    private var ytdReserveSnapshot: CashStatusSnapshot {
        CashStatusMathEngine.ytdReserve(
            revenues: revenueStreams,
            expenses: expenseStreams,
            savingsGoalPercentage: savingsGoalPercentage,
            throughMonth: selectedMonthDate
        )
    }

    /// YTD compound reserve mirror: gross inflows minus outflows through the selected timeline month.
    private var ytdReserveCombinedTotal: Double {
        let snapshot = ytdReserveSnapshot
        return snapshot.totalLiquidCash
            + snapshot.accumulatedTaxReserves
            + snapshot.accumulatedSavings
    }

    private var annualSavingsProgressRatio: Double {
        guard userSettings.annualSavingsGoal > 0 else { return 0 }
        return ytdReserveSnapshot.accumulatedSavings / userSettings.annualSavingsGoal
    }

    private var isAnnualSavingsMilestoneAchieved: Bool {
        userSettings.annualSavingsGoal > 0 && annualSavingsProgressRatio >= 1.0
    }

    private var showMonthEndReviewBanner: Bool {
        hasOpenedFinancialAnalytics
            && isUnlocked
            && cashStatusChartMode == .ytdReserve
            && userSettings.monthEndReviewStatus == "visible"
            && userSettings.annualSavingsGoal > 0
    }

    private var parsedAnnualSavingsDraftValue: Double {
        let sanitized = annualSavingsGoalDraftText.filter { "0123456789.".contains($0) }
        guard !sanitized.isEmpty else { return 0 }
        return Double(sanitized) ?? 0
    }

    private var isAnnualSavingsGoalLockActive: Bool {
        isAnnualSavingsGoalLocked
            && parsedAnnualSavingsDraftValue == userSettings.annualSavingsGoal
    }

    private var isFutureTimelineMonth: Bool {
        let calendar = Calendar.current
        guard
            let selectedMonthStart = calendar.date(
                from: calendar.dateComponents([.year, .month], from: selectedMonthDate)
            ),
            let currentMonthStart = calendar.date(
                from: calendar.dateComponents([.year, .month], from: Date())
            )
        else {
            return false
        }
        return selectedMonthStart > currentMonthStart
    }

    private var accumulatedScopeContextHeader: some View {
        HStack(spacing: 8) {
            Text(
                ExpenseBreakdownScope.accumulatedTotal.localizedTitle(
                    isFutureTimelineMonth: isFutureTimelineMonth
                )
            )
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundColor(.primary)

            if isFutureTimelineMonth {
                predictiveTrajectoryBadge
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var predictiveTrajectoryBadge: some View {
        Text("🔮 PREDICTIVE")
            .font(.caption2.bold())
            .foregroundColor(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.orange.opacity(0.12))
                    .background {
                        Capsule(style: .continuous)
                            .fill(.ultraThinMaterial)
                    }
            }
            .overlay {
                Capsule(style: .continuous)
                    .stroke(Color.white.opacity(0.4), lineWidth: 1)
            }
    }

    private var expenseChartSlices: [ExpenseCategoryChartSlice] {
        categoryTotals.map { total in
            ExpenseCategoryChartSlice(
                id: total.id,
                category: total.category,
                label: total.label,
                amount: total.amount,
                color: categoryColor(total.category)
            )
        }
    }

    private var revenueSourceTotals: [RevenueSourceTotal] {
        RevenueBreakdownMathEngine.sourceTotals(
            revenues: revenueStreams,
            selectedMonth: selectedMonthDate
        )
    }

    private var incomeChartSlices: [RevenueSourceChartSlice] {
        revenueSourceTotals.map { total in
            RevenueSourceChartSlice(
                id: total.id,
                source: total.source,
                label: total.label,
                amount: total.amount,
                color: revenueSourceColor(total.source)
            )
        }
    }

    private var incomeLegendSlices: [RevenueSourceChartSlice] {
        let recordedSlices = incomeChartSlices
        let presentSources = Set(recordedSlices.map(\.source))

        let zeroTargetPlaceholders = RevenueSourceType.allCases
            .filter { source in
                userSettings.revenueBudgetTarget(for: source) > 0 && !presentSources.contains(source)
            }
            .map { source in
                RevenueSourceChartSlice(
                    id: "\(source.rawValue)-budget-target",
                    source: source,
                    label: source.localizedTitle,
                    amount: 0,
                    color: revenueSourceColor(source)
                )
            }
            .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }

        return recordedSlices + zeroTargetPlaceholders
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            dashboardContent
                .blur(radius: isUnlocked ? 0 : 8)
                .allowsHitTesting(isUnlocked)

            if !isUnlocked {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .allowsHitTesting(false)

                Button(action: onTapAuthenticate) {
                    VStack(spacing: 6) {
                        Image(systemName: isAuthenticating ? "hourglass" : "faceid")
                            .font(.title2)
                        Text(isAuthenticating ? "analytics.authenticating" : "analytics.unlock_prompt")
                            .font(.footnote)
                            .fontWeight(.medium)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
                .buttonStyle(.plain)
                .disabled(isAuthenticating)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: isUnlocked ? 0 : lockedCardMinHeight, alignment: .topLeading)
        .compositingGroup()
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard()
        .overlay(alignment: .top) {
            if showMonthEndReviewBanner {
                monthEndReviewBanner
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .accessibilityLabel("analytics.title")
        .accessibilityHint(isUnlocked ? "analytics.unlocked_hint" : "analytics.locked_hint")
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: showMonthEndReviewBanner)
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: cashStatusChartMode)
        .onAppear {
            hasOpenedFinancialAnalytics = true
        }
        .onChange(of: isUnlocked) { _, unlocked in
            if unlocked {
                hasOpenedFinancialAnalytics = true
            }
        }
        .sheet(isPresented: $showingBudgetTargetsSheet) {
            AdvancedBudgetTargetsSheet(userSettings: userSettings)
        }
        .sheet(item: $selectedTrend) { selection in
            Group {
                switch selection {
                case .expense(let category):
                    CategoryTrendAnalyticsSheet(
                        highlightedCategory: category,
                        expenseStreams: expenseStreams,
                        revenueStreams: revenueStreams,
                        userSettings: userSettings,
                        throughMonth: selectedMonthDate,
                        chartViewMode: expenseScope == .accumulatedTotal ? .cumulative : .current
                    )
                case .revenue(let source):
                    CategoryTrendAnalyticsSheet(
                        highlightedRevenueSource: source,
                        expenseStreams: expenseStreams,
                        revenueStreams: revenueStreams,
                        userSettings: userSettings,
                        throughMonth: selectedMonthDate
                    )
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private var dashboardContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isUnlocked {
                cashStatusSection

                Divider().padding(.vertical, 4)

                savingsSliderSection

                Divider().padding(.vertical, 4)

                expenseBreakdownSection
            } else {
                lockedPlaceholder
            }
        }
    }

    private var lockedPlaceholder: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .frame(width: 112, height: 16)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .frame(maxWidth: .infinity)
                .frame(height: 12)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .frame(width: 160, height: 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var cashStatusSection: some View {
        VStack(alignment: .leading, spacing: 8) {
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

            cashStatusChartPicker

            switch cashStatusChartMode {
            case .currentFlow:
                allocationDonutContent(snapshot: currentFlowSnapshot)
            case .incomeType:
                incomeTypesContent
            case .ytdReserve:
                ytdReserveContent
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cashStatusChartPicker: some View {
        Picker("Cash Status View", selection: $cashStatusChartMode) {
            ForEach(CashStatusChartMode.allCases) { mode in
                Text(mode.localizedTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: .infinity, minHeight: cashStatusPickerMinHeight, alignment: .center)
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(1)
        .onChange(of: cashStatusChartMode) { _, _ in
            HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
        }
    }

    @ViewBuilder
    private var ytdReserveContent: some View {
        reserveChartContextHeader

        allocationDonutContent(
            snapshot: ytdReserveSnapshot,
            reserveCenterTotal: ytdReserveCombinedTotal
        )
    }

    private var reserveChartContextHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.caption2)
                    .foregroundColor(.green)

                Text("cash_status.ytd_reserve")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)

                if isFutureTimelineMonth {
                    predictiveTrajectoryBadge
                }

                Spacer(minLength: 0)
            }

            Text("cash_status.ytd_privacy_caption")
                .font(.caption2)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func allocationDonutContent(
        snapshot: CashStatusSnapshot,
        reserveCenterTotal: Double? = nil
    ) -> some View {
        let isReserveContext = reserveCenterTotal != nil
        let slices = cashChartSlices(from: snapshot, isReserveContext: isReserveContext)

        if slices.isEmpty {
            Text("analytics.no_chart_data")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            let donutInnerRadiusRatio = reserveCenterTotal == nil ? 0.58 : 0.76

            Chart(slices) { slice in
                SectorMark(
                    angle: .value("Amount", slice.amount),
                    innerRadius: .ratio(donutInnerRadiusRatio),
                    angularInset: 1.5
                )
                .foregroundStyle(
                    slice.usesPrismGradient
                        ? AnyShapeStyle(BudgetTrafficStyle.wealthExplosionPrismGradient)
                        : AnyShapeStyle(slice.color)
                )
                .cornerRadius(4)
            }
            .chartLegend(.hidden)
            .frame(height: 150)
            .overlay(alignment: .center) {
                if let reserveCenterTotal {
                    reserveDonutCenterStack(total: reserveCenterTotal)
                }
            }
        }

        cashRow(
            title: "analytics.liquid_cash",
            amount: snapshot.totalLiquidCash,
            color: snapshot.totalLiquidCash >= 0 ? .green : .red
        )
        cashRow(
            title: "analytics.tax_reserves",
            amount: snapshot.accumulatedTaxReserves,
            color: .orange
        )
        reserveSavingsLegendRow(
            amount: snapshot.accumulatedSavings,
            isReserveContext: isReserveContext
        )
    }

    @ViewBuilder
    private var incomeTypesContent: some View {
        if incomeLegendSlices.isEmpty {
            Text("analytics.no_revenue_data")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 4)
        } else {
            if !incomeChartSlices.isEmpty {
                Chart(incomeChartSlices) { slice in
                    SectorMark(
                        angle: .value("Amount", slice.amount),
                        innerRadius: .ratio(0.58),
                        angularInset: 1.5
                    )
                    .foregroundStyle(slice.color)
                    .cornerRadius(4)
                }
                .chartLegend(.hidden)
                .frame(height: 150)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(incomeLegendSlices) { slice in
                    Button(action: { selectedTrend = .revenue(slice.source) }) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(slice.color)
                                .frame(width: 8, height: 8)
                            Text(slice.label)
                                .font(.caption2)
                                .foregroundColor(.primary)
                            Spacer()
                            budgetStatusLabel(
                                amount: slice.amount,
                                target: userSettings.revenueBudgetTarget(for: slice.source),
                                kind: .income,
                                fallbackColor: slice.color
                            )
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundColor(.secondary.opacity(0.6))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var savingsSliderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "target")
                    .foregroundColor(.green)
                Text("analytics.savings_allocation")
                    .font(.caption)
                    .fontWeight(.semibold)
                Spacer()
                Text(String(format: "%.0f%%", savingsGoalPercentage * 100))
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(.green)
            }

            Slider(value: $savingsGoalPercentage, in: 0.0...0.50, step: 0.05)
                .tint(.green)

            if savingsGoalPercentage > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Set Annual Savings Goal")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    HStack(spacing: 8) {
                        TextField("0", text: $annualSavingsGoalDraftText)
                            .keyboardType(.decimalPad)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .focused($isAnnualSavingsGoalFieldFocused)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                            .background {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            }
                            .onChange(of: annualSavingsGoalDraftText) { _, newValue in
                                let sanitized = newValue.filter { "0123456789.".contains($0) }
                                if sanitized != newValue {
                                    annualSavingsGoalDraftText = sanitized
                                }
                                if parsedAnnualSavingsDraftValue != userSettings.annualSavingsGoal {
                                    isAnnualSavingsGoalLocked = false
                                }
                            }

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
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .onAppear {
                    syncAnnualSavingsGoalDraftFromSettings()
                }
            }

            Toggle(isOn: $userSettings.isAdvancedSavingsEnabled) {
                Text("Advanced Savings")
                    .font(.caption)
                    .fontWeight(.semibold)
            }
            .tint(.purple)
            .onChange(of: userSettings.isAdvancedSavingsEnabled) { _, enabled in
                if enabled {
                    showingBudgetTargetsSheet = true
                }
            }

            if userSettings.isAdvancedSavingsEnabled {
                Button(action: { showingBudgetTargetsSheet = true }) {
                    Label("Edit Category Targets", systemImage: "slider.horizontal.3")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundColor(.purple)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: savingsGoalPercentage > 0)
    }

    @ViewBuilder
    private var expenseBreakdownSection: some View {
        HStack {
            Image(systemName: "chart.pie.fill")
                .foregroundColor(.purple)
            Text("analytics.expense_breakdown")
                .font(.subheadline)
                .fontWeight(.semibold)
            Spacer()
        }

        Picker("picker.expense_scope", selection: $expenseScope) {
            ForEach(ExpenseBreakdownScope.allCases) { option in
                Text(option.localizedTitle(isFutureTimelineMonth: isFutureTimelineMonth))
                    .tag(option)
            }
        }
        .pickerStyle(.segmented)
        .onChange(of: expenseScope) { _, _ in
            HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
        }

        if expenseScope == .accumulatedTotal {
            accumulatedScopeContextHeader
        }

        if expenseChartSlices.isEmpty {
            Text("analytics.no_expense_data")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 4)
        } else {
            Chart(expenseChartSlices) { slice in
                SectorMark(
                    angle: .value("Amount", slice.amount),
                    innerRadius: .ratio(0.58),
                    angularInset: 1.5
                )
                .foregroundStyle(slice.color)
                .cornerRadius(4)
            }
            .chartLegend(.hidden)
            .frame(height: 150)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(expenseChartSlices) { slice in
                    Button(action: { selectedTrend = .expense(slice.category) }) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(slice.color)
                                .frame(width: 8, height: 8)
                            Text(slice.label)
                                .font(.caption2)
                                .foregroundColor(.primary)
                            Spacer()
                            budgetStatusLabel(
                                amount: slice.amount,
                                target: userSettings.budgetTarget(for: slice.category),
                                kind: .expense,
                                fallbackColor: slice.color
                            )
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundColor(.secondary.opacity(0.6))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func budgetStatusLabel(
        amount: Double,
        target: Double,
        kind: BudgetStatusKind,
        fallbackColor: Color
    ) -> some View {
        let shouldEvaluate = userSettings.isAdvancedSavingsEnabled
            && (kind == .income || expenseScope == .thisMonth)

        if shouldEvaluate {
            let traffic: BudgetTrafficStyle = switch kind {
            case .expense:
                BudgetTrafficStyle.evaluateExpense(spent: amount, target: target)
            case .income:
                BudgetTrafficStyle.evaluateIncome(earned: amount, target: target)
            }

            if traffic.isWealthExplosion {
                Text("\(formatAmount(amount))\(traffic.arrow)")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(BudgetTrafficStyle.wealthExplosionPrismGradient)
                    .frame(width: statusCapsuleWidth, alignment: .trailing)
            } else {
                Text("\(formatAmount(amount))\(traffic.arrow)")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.trailing)
                    .foregroundColor(traffic.color)
                    .frame(width: statusCapsuleWidth, alignment: .trailing)
            }
        } else {
            Text(formatAmount(amount))
                .font(.caption2)
                .fontWeight(.semibold)
                .multilineTextAlignment(.trailing)
                .foregroundColor(fallbackColor)
                .frame(width: statusCapsuleWidth, alignment: .trailing)
        }
    }

    private func reserveDonutCenterStack(total: Double) -> some View {
        VStack(spacing: 2) {
            Text("cash_status.reserve_total_center")
                .font(.caption2.bold())
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)

            Text(formatAmount(total))
                .font(.caption2.bold())
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 100)
        .padding(.horizontal, 6)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Reserve total \(formatAmount(total))")
    }

    private func cashRow(title: LocalizedStringKey, amount: Double, color: Color) -> some View {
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

    @ViewBuilder
    private func reserveSavingsLegendRow(amount: Double, isReserveContext: Bool) -> some View {
        let tracksAnnualGoal = isReserveContext && userSettings.annualSavingsGoal > 0
        let isMilestone = tracksAnnualGoal && isAnnualSavingsMilestoneAchieved

        HStack(spacing: 8) {
            if tracksAnnualGoal {
                Circle()
                    .fill(
                        isMilestone
                            ? AnyShapeStyle(BudgetTrafficStyle.wealthExplosionPrismGradient)
                            : AnyShapeStyle(Color.blue)
                    )
                    .frame(width: 8, height: 8)
            }

            Text("analytics.savings")
                .font(.caption2)
                .foregroundColor(.secondary)

            Spacer()

            if isMilestone {
                Text(formatAmount(amount))
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(BudgetTrafficStyle.wealthExplosionPrismGradient)
            } else {
                Text(formatAmount(amount))
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(.blue)
            }
        }
    }

    private var monthEndReviewBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .font(.caption2)
                        .foregroundColor(.green)
                    Text("Confidential Month-End Review")
                        .font(.caption)
                        .fontWeight(.semibold)
                }

                Text("Year-to-date savings progress")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                monthEndReviewAmountLabel
            }

            Spacer(minLength: 0)

            Button(action: dismissMonthEndReview) {
                Image(systemName: "xmark.circle.fill")
                    .font(.body)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss month-end review")
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.35), lineWidth: 1)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var monthEndReviewAmountLabel: some View {
        let amount = ytdReserveSnapshot.accumulatedSavings
        let ratio = annualSavingsProgressRatio

        if ratio >= 1.0 {
            Text(formatAmount(amount))
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundStyle(BudgetTrafficStyle.wealthExplosionPrismGradient)
        } else if ratio >= 0.8 {
            Text(formatAmount(amount))
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundColor(.green)
        } else {
            Text(formatAmount(amount))
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundColor(.red)
        }
    }

    private func dismissMonthEndReview() {
        userSettings.monthEndReviewStatus = "hidden"
        HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
    }

    private func syncAnnualSavingsGoalDraftFromSettings() {
        let value = userSettings.annualSavingsGoal
        annualSavingsGoalDraftText = value == 0
            ? ""
            : formatAnnualSavingsDraftValue(value)
        isAnnualSavingsGoalLocked = value > 0
    }

    private func formatAnnualSavingsDraftValue(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.2f", value)
    }

    private func commitAnnualSavingsGoal() {
        isAnnualSavingsGoalFieldFocused = false
        withAnimation(.spring()) {
            userSettings.annualSavingsGoal = parsedAnnualSavingsDraftValue
            isAnnualSavingsGoalLocked = true
        }
        HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
    }

    private func cashChartSlices(
        from snapshot: CashStatusSnapshot,
        isReserveContext: Bool = false
    ) -> [CashAllocationSlice] {
        let tracksAnnualGoal = isReserveContext && userSettings.annualSavingsGoal > 0
        let savingsMilestone = tracksAnnualGoal && isAnnualSavingsMilestoneAchieved

        return [
            CashAllocationSlice(
                id: "liquid",
                label: "analytics.liquid_cash",
                amount: max(0, snapshot.totalLiquidCash),
                color: .green
            ),
            CashAllocationSlice(
                id: "tax",
                label: "analytics.tax_reserves",
                amount: max(0, snapshot.accumulatedTaxReserves),
                color: .orange
            ),
            CashAllocationSlice(
                id: "savings",
                label: "analytics.savings",
                amount: max(0, snapshot.accumulatedSavings),
                color: .blue,
                usesPrismGradient: savingsMilestone
            ),
        ]
        .filter { $0.amount > 0 }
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

    private func revenueSourceColor(_ source: RevenueSourceType) -> Color {
        switch source {
        case .salary: return .green
        case .freelance: return Color(red: 0.12, green: 0.32, blue: 0.85)
        case .realEstate: return .purple
        case .dividends: return .cyan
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

private struct SubscriptionBlueprintCard: View {
    @Bindable var userSettings: UserProfileSettings
    let colorCycleStep: Int?
    let isCeremonyPending: Bool
    let onLifetimePurchase: () -> Void

    private static let dashboardGreen = Color(red: 0.0, green: 0.78, blue: 0.42)

    private var remainingTrialDays: Int {
        userSettings.trialDaysRemaining
    }

    private var showsActiveTrial: Bool {
        !userSettings.isSubscribed && remainingTrialDays > 0
    }

    private var isSilverTierMember: Bool {
        userSettings.hasLifetimeBasicAccess && !userSettings.isSubscribed
    }

    private var activeMasterTier: SubscriptionBlueprintMasterTier {
        if userSettings.isSubscribed {
            return .gold
        }
        if isSilverTierMember {
            return .silver
        }
        return .standard
    }

    private var displayedMasterTier: SubscriptionBlueprintMasterTier {
        if colorCycleStep != nil || isCeremonyPending {
            return .standard
        }
        return activeMasterTier
    }

    var body: some View {
        subscriptionCardContent
            .subscriptionBlueprintMasterCardChrome(
                activeTier: displayedMasterTier,
                colorCycleStep: colorCycleStep
            )
            .animation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0), value: displayedMasterTier)
            .animation(.easeInOut(duration: 0.22), value: colorCycleStep)
            .onAppear {
                guard !userSettings.isSubscribed else { return }
                userSettings.syncTrialExpirationFlag()
            }
    }

    private var subscriptionCardContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsActiveTrial {
                trialActiveBanner
            }

            proTierForecastRow

            lifetimeAccessRow
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.primary)
    }

    private var trialActiveBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("setup.trial_active_title")
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundColor(Self.dashboardGreen)

            Text("setup.trial_days_remaining \(remainingTrialDays)")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var proTierForecastRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "crown.fill")
                .foregroundColor(.purple)

            Text("setup.pro_tier_title")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.primary)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Text("setup.pro_tier_price")
                    .font(.footnote)
                    .fontWeight(.bold)
                    .foregroundColor(.secondary)

                Text("setup.pro_tier_coming_soon")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background {
                        Capsule()
                            .fill(Color.secondary.opacity(0.12))
                    }
            }
            .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder
    private var lifetimeAccessRow: some View {
        if userSettings.hasLifetimeBasicAccess {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundColor(Self.dashboardGreen)

                Text("setup.lifetime_member")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)

                Spacer(minLength: 8)

                Text("setup.silver_tier_receipt")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .transition(.opacity.combined(with: .move(edge: .trailing)))
        } else {
            Button(action: onLifetimePurchase) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "infinity.circle.fill")
                        .foregroundColor(.purple)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("setup.lifetime_unlock")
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
            }
            .buttonStyle(.plain)
        }
    }
}

private enum SubscriptionBlueprintMasterTier: Equatable {
    case standard
    case silver
    case gold
}

private enum SubscriptionBlueprintColorCycleStep: Int, CaseIterable {
    case flowGrey = 0
    case trackerGreen
    case deficitCoral
    case incomeOrange
    case vaultPurple
    case platinumSilver
}

private struct SecureHandshakeCompleteOverlay: View {
    let onReveal: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.clear)
                .background(.ultraThinMaterial.opacity(0.45))
                .ignoresSafeArea()
                .onTapGesture { }

            VStack(spacing: 20) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.green, Color(red: 0.0, green: 0.78, blue: 0.42)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Text("setup.secure_handshake_title")
                    .font(.title3)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onReveal) {
                    Text("setup.reveal_workspace")
                        .font(.subheadline)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.orange)
                        .clipShape(Capsule())
                        .overlay {
                            Capsule()
                                .stroke(Color.white.opacity(0.35), lineWidth: 1)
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

private extension View {
    func subscriptionBlueprintMasterCardChrome(
        activeTier: SubscriptionBlueprintMasterTier,
        colorCycleStep: Int? = nil
    ) -> some View {
        background {
            ZStack {
                subscriptionBlueprintCardShape
                    .fill(Color(.secondarySystemGroupedBackground))

                subscriptionBlueprintCardShape
                    .fill(.ultraThinMaterial)

                if let colorCycleStep,
                   let cycleStep = SubscriptionBlueprintColorCycleStep(rawValue: colorCycleStep) {
                    subscriptionBlueprintColorCycleLayer(for: cycleStep)
                        .clipShape(subscriptionBlueprintCardShape)
                        .transition(.opacity)
                } else {
                    subscriptionBlueprintSilverCardFaceGradient
                        .opacity(activeTier == .silver ? 1 : 0)

                    LinearGradient(
                        colors: [
                            Color(hex: 0xFFD700).opacity(0.25),
                            Color(hex: 0xDAA520).opacity(0.15),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .opacity(activeTier == .gold ? 1 : 0)
                }
            }
            .clipShape(subscriptionBlueprintCardShape)
            .animation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0), value: activeTier)
            .animation(.easeInOut(duration: 0.22), value: colorCycleStep)
        }
        .clipShape(subscriptionBlueprintCardShape)
        .overlay {
            subscriptionBlueprintMasterCardBorder(
                activeTier: activeTier,
                colorCycleStep: colorCycleStep
            )
        }
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 6)
        .shadow(color: Color.black.opacity(0.02), radius: 3, x: 0, y: 2)
    }
}

private let subscriptionBlueprintCardShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

private enum SubscriptionBlueprintNeonPalette {
    static let hotPink = Color(red: 1.0, green: 0.08, blue: 0.58)
    static let neonPurple = Color(red: 0.75, green: 0.0, blue: 1.0)
    static let cyberCyan = Color(red: 0.0, green: 0.92, blue: 1.0)
    static let proTierGold = Color(red: 0.82, green: 0.62, blue: 0.18)
    static let electricBlue = Color(red: 0.0, green: 0.48, blue: 1.0)

    static var rainbowLoopColors: [Color] {
        [
            hotPink,
            neonPurple,
            cyberCyan,
            electricBlue,
            proTierGold,
            hotPink,
        ]
    }
}

private var subscriptionBlueprintSilverCardFaceGradient: LinearGradient {
    LinearGradient(
        colors: [
            Color(white: 0.85).opacity(0.35),
            Color(white: 0.65).opacity(0.35),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

private var subscriptionBlueprintPermanentColorfulBorderGradient: LinearGradient {
    LinearGradient(
        colors: [
            SubscriptionBlueprintNeonPalette.hotPink.opacity(0.95),
            SubscriptionBlueprintNeonPalette.neonPurple.opacity(0.95),
            SubscriptionBlueprintNeonPalette.cyberCyan.opacity(0.90),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

@ViewBuilder
private func subscriptionBlueprintPermanentColorfulBorderStroke() -> some View {
    subscriptionBlueprintCardShape
        .stroke(subscriptionBlueprintPermanentColorfulBorderGradient, lineWidth: 1.5)
        .shadow(
            color: SubscriptionBlueprintNeonPalette.neonPurple.opacity(0.35),
            radius: 10,
            x: 0,
            y: 0
        )
        .shadow(
            color: SubscriptionBlueprintNeonPalette.cyberCyan.opacity(0.28),
            radius: 8,
            x: 0,
            y: 4
        )
}

private struct SubscriptionBlueprintRainbowLoopBorder: View {
    let isLockedColorful: Bool

    var body: some View {
        Group {
            if isLockedColorful {
                subscriptionBlueprintPermanentColorfulBorderStroke()
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let elapsed = timeline.date.timeIntervalSinceReferenceDate
                    let rotation = (elapsed.truncatingRemainder(dividingBy: 2.4) / 2.4) * 360

                    subscriptionBlueprintCardShape
                        .stroke(
                            AngularGradient(
                                colors: SubscriptionBlueprintNeonPalette.rainbowLoopColors,
                                center: .center,
                                startAngle: .degrees(rotation),
                                endAngle: .degrees(rotation + 360)
                            ),
                            lineWidth: 1.5
                        )
                        .shadow(
                            color: SubscriptionBlueprintNeonPalette.neonPurple.opacity(0.35),
                            radius: 10,
                            x: 0,
                            y: 0
                        )
                        .shadow(
                            color: SubscriptionBlueprintNeonPalette.cyberCyan.opacity(0.28),
                            radius: 8,
                            x: 0,
                            y: 4
                        )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

@ViewBuilder
private func subscriptionBlueprintMasterCardBorder(
    activeTier: SubscriptionBlueprintMasterTier,
    colorCycleStep: Int?
) -> some View {
    if let colorCycleStep,
       let cycleStep = SubscriptionBlueprintColorCycleStep(rawValue: colorCycleStep) {
        SubscriptionBlueprintRainbowLoopBorder(isLockedColorful: cycleStep == .platinumSilver)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.22), value: colorCycleStep)
    } else {
        subscriptionBlueprintSettledTierBorder(for: activeTier)
            .animation(.spring(response: 0.6, dampingFraction: 0.7, blendDuration: 0), value: activeTier)
    }
}

@ViewBuilder
private func subscriptionBlueprintSettledTierBorder(for tier: SubscriptionBlueprintMasterTier) -> some View {
    switch tier {
    case .silver:
        subscriptionBlueprintPermanentColorfulBorderStroke()
    case .gold:
        subscriptionBlueprintCardShape
            .stroke(
                LinearGradient(
                    colors: [
                        Color(hex: 0xFFD700).opacity(0.85),
                        Color(hex: 0xDAA520).opacity(0.65),
                        Color(hex: 0xFFE8A3).opacity(0.80),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.5
            )
    case .standard:
        subscriptionBlueprintCardShape
            .stroke(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.6),
                        Color.white.opacity(0.2),
                        Color.white.opacity(0.45),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
    }
}

@ViewBuilder
private func subscriptionBlueprintColorCycleLayer(for step: SubscriptionBlueprintColorCycleStep) -> some View {
    switch step {
    case .flowGrey:
        Color.secondary.opacity(0.20)
    case .trackerGreen:
        Color.green.opacity(0.25)
    case .deficitCoral:
        Color.red.opacity(0.20)
    case .incomeOrange:
        Color.orange.opacity(0.25)
    case .vaultPurple:
        Color.purple.opacity(0.25)
    case .platinumSilver:
        subscriptionBlueprintSilverCardFaceGradient
    }
}

private extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

// MARK: - Onboarding Carousel

struct OnboardingCarouselOverlay: View {
    @Bindable var userSettings: UserProfileSettings
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            OnboardingCarouselView(userSettings: userSettings, onDismiss: onDismiss)
                .padding(.horizontal, 20)
                .padding(.vertical, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}

private struct OnboardingCarouselPage: Identifiable {
    let id: Int
    let imageName: String
    let bodyText: String
    var isPLSummaryCard: Bool = false
}

struct OnboardingCarouselView: View {
    @Bindable var userSettings: UserProfileSettings
    let onDismiss: () -> Void

    @State private var currentPage = 0

    private static let statusCoral = Color(red: 0.9, green: 0.35, blue: 0.3)
    private static let onboardingDescriptionFont = Font.system(.body, design: .rounded).bold()
    private static let onboardingEasterEggFont = Font.system(.footnote, design: .rounded).bold()
    private static let floatingCardCornerRadius: CGFloat = 28
    private static let floatingCardSilverSlate = Color(.systemGray6).opacity(0.92)
    private static let floatingCardSilverVeil = Color(.systemGray6).opacity(0.38)
    private static let onboardingDescriptionMaxWidth: CGFloat = 310
    private static let onboardingImageHorizontalInset: CGFloat = 20

    private static let pages: [OnboardingCarouselPage] = [
        OnboardingCarouselPage(
            id: 0,
            imageName: "tips_manual_entry",
            bodyText: "Your Daily Driver. Tap any category and type an amount. Fast, manual entry fields with smart decimal pads let you log numbers in seconds flat."
        ),
        OnboardingCarouselPage(
            id: 1,
            imageName: "tips_budget_matrix",
            bodyText: "Set Your Safe Zones. Lock in your expected monthly income and spending boundaries to build your personal tracking fortress."
        ),
        OnboardingCarouselPage(
            id: 2,
            imageName: "tips_predictive_trajectory",
            bodyText: "Peer Into the Future. Simply swipe to upcoming months to see your future recurring commitments automatically stack into a clear projected trajectory."
        ),
        OnboardingCarouselPage(
            id: 3,
            imageName: "tips_ai_vault",
            bodyText: "Talk to Your App. Tap the mic and speak naturally in English, Spanish, or Portuguese. Your local AI Assistant handles all the heavy lifting."
        ),
        OnboardingCarouselPage(
            id: 4,
            imageName: "tips_swipe_gestures",
            bodyText: "Kinetic Shortcuts. Swipe left on any recorded transaction row to instantly clear a mistake, or swipe right to quickly adjust an amount."
        ),
        OnboardingCarouselPage(
            id: 5,
            imageName: "tips_ledger_guide",
            bodyText: "",
            isPLSummaryCard: true
        ),
    ]

    private var isOnFinalOnboardingPage: Bool {
        currentPage == Self.pages.count - 1
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Tips & Tricks")
                .font(.system(.headline, design: .rounded).weight(.bold))
                .foregroundColor(.primary)
                .padding(.top, 18)
                .padding(.bottom, 10)

            TabView(selection: $currentPage) {
                ForEach(Self.pages) { page in
                    Group {
                        if page.isPLSummaryCard {
                            plSummaryCard
                        } else {
                            onboardingCard(for: page)
                        }
                    }
                    .tag(page.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            onboardingPageIndicator

            if isOnFinalOnboardingPage {
                onboardingCloseButton
                    .padding(.horizontal, 28)
                    .padding(.top, 18)
                    .padding(.bottom, 20)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Self.floatingCardCornerRadius, style: .continuous)
                .fill(Self.floatingCardSilverSlate)
        }
        .background {
            RoundedRectangle(cornerRadius: Self.floatingCardCornerRadius, style: .continuous)
                .fill(Self.floatingCardSilverVeil)
        }
        .background {
            RoundedRectangle(cornerRadius: Self.floatingCardCornerRadius, style: .continuous)
                .fill(.ultraThinMaterial)
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.floatingCardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.floatingCardCornerRadius, style: .continuous)
                .stroke(.white.opacity(0.5), lineWidth: 1.5)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 24, x: 0, y: 12)
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: isOnFinalOnboardingPage)
    }

    private var onboardingPageIndicator: some View {
        HStack(spacing: 6) {
            ForEach(0..<Self.pages.count, id: \.self) { index in
                Circle()
                    .fill(
                        index == currentPage
                            ? Color.primary
                            : Color.primary.opacity(0.25)
                    )
                    .frame(width: 5, height: 5)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func onboardingCard(for page: OnboardingCarouselPage) -> some View {
        VStack(spacing: 20) {
            Spacer(minLength: 8)

            onboardingImage(named: page.imageName)

            onboardingDescriptionText(page.bodyText)

            Spacer(minLength: 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var plSummaryCard: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                onboardingImage(named: "tips_ledger_guide")

                plSectorBlock(
                    title: "INFLOWS (INCOME)",
                    rows: [
                        ("🔴 ↓", "Under target baseline", Self.statusCoral),
                        ("🟢 ↔", "On-track matching goals", .green),
                    ]
                )

                plSectorBlock(
                    title: "OUTFLOWS (EXPENSES)",
                    rows: [
                        ("⚪ ↓", "Low spending win state", .secondary),
                        ("🟢 ↔", "Planned on-track target zone", .green),
                        ("🔴 ↑", "Over-budget warning alarm", Self.statusCoral),
                    ]
                )

                Text("🔒 Secret Achievement: Reach 100% of your annual savings goal to unlock a hidden, surprise color scheme! Achieve your goals to reveal the secret. 🤫")
                    .font(Self.onboardingEasterEggFont)
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .frame(maxWidth: Self.onboardingDescriptionMaxWidth)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func plSectorBlock(title: String, rows: [(String, String, Color)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    plStatusRow(indicator: row.0, label: row.1, color: row.2)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard()
    }

    private func plStatusRow(indicator: String, label: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(indicator)
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundColor(color)
                .frame(width: 40, alignment: .leading)

            Text(label)
                .font(.system(.caption, design: .rounded).weight(.medium))
                .foregroundColor(.primary)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func onboardingDescriptionText(_ text: String) -> some View {
        Text(text)
            .font(Self.onboardingDescriptionFont)
            .foregroundColor(.primary)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .frame(maxWidth: Self.onboardingDescriptionMaxWidth)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private var onboardingCloseButton: some View {
        Button(action: completeOnboarding) {
            Text("Close")
                .font(.system(.headline, design: .rounded).weight(.semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background {
                    Capsule(style: .continuous)
                        .fill(Color.blue)
                }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func onboardingImage(named assetName: String) -> some View {
        Group {
            if UIImage(named: assetName) != nil {
                Image(assetName)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.blue.opacity(0.14), Color.teal.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.title)
                                .foregroundStyle(.secondary)
                            Text(assetName)
                                .font(.system(.caption2, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .aspectRatio(4.0 / 3.0, contentMode: .fit)
            }
        }
        .padding(.horizontal, Self.onboardingImageHorizontalInset)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 200, maxHeight: 280)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 1)
        }
    }

    private func completeOnboarding() {
        HapticFeedbackEngine.triggerImpact(.medium, enabled: userSettings.isHapticFeedbackEnabled)
        userSettings.hasCompletedOnboarding = true
        onDismiss()
    }
}

#Preview {
    @MainActor in
    SetupView(
        userSettings: PreviewModelContainer.defaultSettings,
        selectedMonthDate: Date()
    )
        .modelContainer(PreviewModelContainer.shared)
}

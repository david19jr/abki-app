//
//  AppModels.swift
//  BudgetKiller
//

import Foundation
import SwiftData

// MARK: - App Navigation Mode
enum AppMode: String, CaseIterable, Identifiable {
    case home = "Personal"
    case business = "Business"
    case vault = "AI Vault"
    case setup = "Setup"

    var id: String { self.rawValue }

    var localizedTitle: String {
        switch self {
        case .home: String(localized: "mode.personal")
        case .business: String(localized: "mode.business")
        case .vault: String(localized: "mode.ai_vault")
        case .setup: String(localized: "mode.setup")
        }
    }
}

// MARK: - Cash Flow Structural Enums

enum CashCadence: String, Codable, CaseIterable {
    case recurring = "Recurring Stream"
    case oneTime = "One-Time Isolated"

    var localizedTitle: String {
        switch self {
        case .recurring: String(localized: "cadence.recurring")
        case .oneTime: String(localized: "cadence.one_time")
        }
    }
}

enum RecurrenceFrequency: String, Codable, CaseIterable {
    case weekly = "Weekly"
    case biWeekly = "Bi-Weekly"
    case monthly = "Monthly"
    case yearly = "Yearly"

    var localizedTitle: String {
        switch self {
        case .weekly: String(localized: "frequency.weekly")
        case .biWeekly: String(localized: "frequency.biweekly")
        case .monthly: String(localized: "frequency.monthly")
        case .yearly: String(localized: "frequency.yearly")
        }
    }
}

enum RevenueSourceType: String, Codable, CaseIterable, Hashable, Identifiable {
    var id: String { rawValue }
    case salary = "Primary Salary"
    case freelance = "Freelance Project"
    case realEstate = "Rental Income"
    case dividends = "Dividend Cash"
    case misc = "Miscellaneous"

    var localizedTitle: String {
        switch self {
        case .salary: String(localized: "revenue.salary")
        case .freelance: String(localized: "revenue.freelance")
        case .realEstate: String(localized: "revenue.real_estate")
        case .dividends: String(localized: "revenue.dividends")
        case .misc: String(localized: "revenue.misc")
        }
    }

    var analyticsTransactionKind: FinancialAnalyticsTransactionKind { .income }

    var ledgerDescriptor: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let stored = try container.decode(String.self)
        self = Self.resolve(stored: stored)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    static func resolve(stored: String) -> RevenueSourceType {
        switch stored {
        case FinancialRentLedgerDescriptor.rentalIncome,
             FinancialRentLedgerDescriptor.legacyRentalIncome:
            return .realEstate
        default:
            return RevenueSourceType(rawValue: stored) ?? .misc
        }
    }
}

enum FinancialAnalyticsTransactionKind: String, Hashable {
    case income
    case expense
}

enum FinancialRentLedgerDescriptor {
    static let rentalIncome = "Rental Income"
    static let rentPayout = "Rent Payout"
    static let legacyRentalIncome = "Real Estate Rent"
}

enum ExpenseSubCategory: String, Codable, CaseIterable, Hashable, Identifiable {
    case rentPayout = "Rent Payout"
    case homeRepair = "Home Repair"
    case mortgage = "Mortgage"
    case propertyTax = "Property Tax"
    case miscellaneous = "Miscellaneous"
    case gasFuel = "Gas Fuel"
    case uberRideshare = "Uber/Rideshare"
    case carInsurance = "Car Insurance"
    case carMaintenance = "Vehicle Maintenance"
    case busTrainPass = "Bus/Train Pass"
    case coffeeRun = "Coffee Run"
    case groceries = "Groceries"
    case restaurantDinner = "Restaurant Dinner"
    case fastFood = "Fast Food"
    case diningMiscellaneous = "Dining Miscellaneous"
    case electricBill = "Electric Bill"
    case waterUtility = "Water Utility"
    case internetPlan = "Internet Plan"
    case phoneBill = "Phone Bill"
    case gasBill = "Gas Bill"
    case netflixStreaming = "Netflix/Streaming"
    case spotify = "Spotify"
    case sportCourtRental = "Sport Court Rental"
    case gymMembership = "Gym Membership"
    case movieNight = "Movie Night"
    case travelFlightHotel = "Travel Flight/Hotel"
    case leisureMiscellaneous = "Leisure Miscellaneous"
    case lifeInsurance = "Life Insurance"
    case healthInsurance = "Health Insurance"
    case medicalExpenses = "Medical Expenses"
    case supplements = "Supplements"
    case uncategorizedBlock = "Uncategorized Block"
    case emergencyCash = "Emergency Cash"
    case oneOffGift = "One-off Gift"
    case donation = "Donation"
    case customMisc = "Custom"

    var id: Self { self }

    var analyticsTransactionKind: FinancialAnalyticsTransactionKind { .expense }

    var ledgerDescriptor: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .rentPayout: String(localized: "subcategory.rent_payout")
        case .homeRepair: String(localized: "subcategory.home_repair")
        case .mortgage: String(localized: "subcategory.mortgage")
        case .propertyTax: String(localized: "subcategory.property_tax")
        case .miscellaneous: String(localized: "subcategory.miscellaneous")
        case .gasFuel: String(localized: "subcategory.gas_fuel")
        case .uberRideshare: String(localized: "subcategory.uber_rideshare")
        case .carInsurance: String(localized: "subcategory.car_insurance")
        case .carMaintenance: String(localized: "subcategory.car_maintenance")
        case .busTrainPass: String(localized: "subcategory.bus_train_pass")
        case .coffeeRun: String(localized: "subcategory.coffee_run")
        case .groceries: String(localized: "subcategory.groceries")
        case .restaurantDinner: String(localized: "subcategory.restaurant_dinner")
        case .fastFood: String(localized: "subcategory.fast_food")
        case .diningMiscellaneous: String(localized: "subcategory.dining_miscellaneous")
        case .electricBill: String(localized: "subcategory.electric_bill")
        case .waterUtility: String(localized: "subcategory.water_utility")
        case .internetPlan: String(localized: "subcategory.internet_plan")
        case .phoneBill: String(localized: "subcategory.phone_bill")
        case .gasBill: String(localized: "subcategory.gas_bill")
        case .netflixStreaming: String(localized: "subcategory.netflix_streaming")
        case .spotify: String(localized: "subcategory.spotify")
        case .sportCourtRental: String(localized: "subcategory.sport_court_rental")
        case .gymMembership: String(localized: "subcategory.gym_membership")
        case .movieNight: String(localized: "subcategory.movie_night")
        case .travelFlightHotel: String(localized: "subcategory.travel_flight_hotel")
        case .leisureMiscellaneous: String(localized: "subcategory.leisure_miscellaneous")
        case .lifeInsurance: String(localized: "subcategory.life_insurance")
        case .healthInsurance: String(localized: "subcategory.health_insurance")
        case .medicalExpenses: String(localized: "subcategory.medical_expenses")
        case .supplements: String(localized: "subcategory.supplements")
        case .uncategorizedBlock: String(localized: "subcategory.uncategorized")
        case .emergencyCash: String(localized: "subcategory.emergency_cash")
        case .oneOffGift: String(localized: "subcategory.one_off_gift")
        case .donation: String(localized: "subcategory.donation")
        case .customMisc: String(localized: "subcategory.custom_misc")
        }
    }

    var parentCategory: ExpenseCategory {
        switch self {
        case .rentPayout, .homeRepair, .mortgage, .propertyTax, .miscellaneous:
            return .housing
        case .gasFuel, .uberRideshare, .carInsurance, .carMaintenance, .busTrainPass:
            return .transport
        case .coffeeRun, .groceries, .restaurantDinner, .fastFood, .diningMiscellaneous:
            return .food
        case .electricBill, .waterUtility, .internetPlan, .phoneBill, .gasBill:
            return .utilities
        case .netflixStreaming, .spotify, .sportCourtRental, .gymMembership, .movieNight,
             .travelFlightHotel, .leisureMiscellaneous:
            return .entertainment
        case .lifeInsurance, .healthInsurance, .medicalExpenses, .supplements:
            return .healthAndBeauty
        case .uncategorizedBlock, .emergencyCash, .oneOffGift, .donation, .customMisc:
            return .misc
        }
    }

    static func options(for category: ExpenseCategory) -> [ExpenseSubCategory] {
        switch category {
        case .housing:
            return [.rentPayout, .homeRepair, .mortgage, .propertyTax, .miscellaneous]
        case .transport:
            return [.gasFuel, .uberRideshare, .carInsurance, .carMaintenance, .busTrainPass]
        case .food:
            return [.groceries, .restaurantDinner, .fastFood, .coffeeRun, .diningMiscellaneous]
        case .utilities:
            return [.electricBill, .waterUtility, .internetPlan, .phoneBill, .gasBill]
        case .entertainment:
            return [
                .movieNight, .gymMembership, .netflixStreaming, .sportCourtRental,
                .travelFlightHotel, .leisureMiscellaneous
            ]
        case .healthAndBeauty:
            return [.lifeInsurance, .healthInsurance, .medicalExpenses, .supplements, .miscellaneous]
        case .misc:
            return [.emergencyCash, .uncategorizedBlock, .oneOffGift, .donation, .customMisc]
        }
    }

    static func defaultOption(for category: ExpenseCategory) -> ExpenseSubCategory {
        options(for: category)[0]
    }

    static func resolve(stored: String, in category: ExpenseCategory) -> ExpenseSubCategory {
        let options = options(for: category)
        if let match = options.first(where: { $0.rawValue == stored }) {
            return match
        }
        if let legacy = allCases.first(where: { $0.rawValue == stored && $0.parentCategory == category }) {
            return legacy
        }
        return options[0]
    }

    static func localizedTitle(stored: String, in category: ExpenseCategory) -> String {
        resolve(stored: stored, in: category).localizedTitle
    }
}

enum ExpenseCategory: String, Codable, CaseIterable, Hashable, Identifiable {
    case housing = "Housing & Rent"
    case transport = "Transportation"
    case food = "Groceries & Dining"
    case utilities = "Utilities & Bills"
    case entertainment = "Leisure & Fun"
    case healthAndBeauty = "Health & Beauty"
    case misc = "Miscellaneous"

    var id: Self { self }

    var analyticsTransactionKind: FinancialAnalyticsTransactionKind { .expense }

    var localizedTitle: String {
        switch self {
        case .housing: String(localized: "category.housing")
        case .transport: String(localized: "category.transport")
        case .food: String(localized: "category.food")
        case .utilities: String(localized: "category.utilities")
        case .entertainment: String(localized: "category.entertainment")
        case .healthAndBeauty: String(localized: "category.health_and_beauty")
        case .misc: String(localized: "category.misc")
        }
    }

    var subCategories: [ExpenseSubCategory] {
        ExpenseSubCategory.options(for: self)
    }

    var defaultSubCategory: ExpenseSubCategory {
        ExpenseSubCategory.defaultOption(for: self)
    }
}

// MARK: - Country-First Currency Catalog

struct CountryCurrencyOption: Identifiable, Hashable {
    let id: String
    let countryName: String
    let currencyCode: String
    let symbol: String

    var label: String { "\(countryName) (\(currencyCode))" }
}

enum CountryCurrencyCatalog {
    static let all: [CountryCurrencyOption] = [
        CountryCurrencyOption(id: "US-USD", countryName: "United States", currencyCode: "USD", symbol: "$"),
        CountryCurrencyOption(id: "AR-ARS", countryName: "Argentina", currencyCode: "ARS", symbol: "$"),
        CountryCurrencyOption(id: "BO-BOB", countryName: "Bolivia", currencyCode: "BOB", symbol: "Bs"),
        CountryCurrencyOption(id: "BR-BRL", countryName: "Brazil", currencyCode: "BRL", symbol: "R$"),
        CountryCurrencyOption(id: "CL-CLP", countryName: "Chile", currencyCode: "CLP", symbol: "$"),
        CountryCurrencyOption(id: "CO-COP", countryName: "Colombia", currencyCode: "COP", symbol: "$"),
        CountryCurrencyOption(id: "CR-CRC", countryName: "Costa Rica", currencyCode: "CRC", symbol: "₡"),
        CountryCurrencyOption(id: "CU-CUP", countryName: "Cuba", currencyCode: "CUP", symbol: "$"),
        CountryCurrencyOption(id: "DO-DOP", countryName: "Dominican Republic", currencyCode: "DOP", symbol: "$"),
        CountryCurrencyOption(id: "EC-USD", countryName: "Ecuador", currencyCode: "USD", symbol: "$"),
        CountryCurrencyOption(id: "SV-USD", countryName: "El Salvador", currencyCode: "USD", symbol: "$"),
        CountryCurrencyOption(id: "GT-GTQ", countryName: "Guatemala", currencyCode: "GTQ", symbol: "Q"),
        CountryCurrencyOption(id: "HT-HTG", countryName: "Haiti", currencyCode: "HTG", symbol: "G"),
        CountryCurrencyOption(id: "HN-HNL", countryName: "Honduras", currencyCode: "HNL", symbol: "L"),
        CountryCurrencyOption(id: "MX-MXN", countryName: "Mexico", currencyCode: "MXN", symbol: "$"),
        CountryCurrencyOption(id: "NI-NIO", countryName: "Nicaragua", currencyCode: "NIO", symbol: "C$"),
        CountryCurrencyOption(id: "NI-USD", countryName: "Nicaragua", currencyCode: "USD", symbol: "$"),
        CountryCurrencyOption(id: "PA-PAB", countryName: "Panamá", currencyCode: "PAB", symbol: "B/."),
        CountryCurrencyOption(id: "PA-USD", countryName: "Panamá", currencyCode: "USD", symbol: "$"),
        CountryCurrencyOption(id: "PY-PYG", countryName: "Paraguay", currencyCode: "PYG", symbol: "₲"),
        CountryCurrencyOption(id: "PE-PEN", countryName: "Peru", currencyCode: "PEN", symbol: "S/"),
        CountryCurrencyOption(id: "UY-UYU", countryName: "Uruguay", currencyCode: "UYU", symbol: "$"),
        CountryCurrencyOption(id: "VE-VES", countryName: "Venezuela", currencyCode: "VES", symbol: "Bs.D"),
        CountryCurrencyOption(id: "DE-EUR", countryName: "Germany", currencyCode: "EUR", symbol: "€"),
        CountryCurrencyOption(id: "GB-GBP", countryName: "United Kingdom", currencyCode: "GBP", symbol: "£"),
        CountryCurrencyOption(id: "JP-JPY", countryName: "Japan", currencyCode: "JPY", symbol: "¥"),
    ]

    static let defaultID = "US-USD"

    static func option(for id: String) -> CountryCurrencyOption? {
        all.first { $0.id == id }
    }

    private static let legacyISOToDefaultCountryID: [String: String] = [
        "USD": "US-USD",
        "ARS": "AR-ARS",
        "BOB": "BO-BOB",
        "BRL": "BR-BRL",
        "CLP": "CL-CLP",
        "COP": "CO-COP",
        "CRC": "CR-CRC",
        "CUP": "CU-CUP",
        "DOP": "DO-DOP",
        "GTQ": "GT-GTQ",
        "HNL": "HN-HNL",
        "HTG": "HT-HTG",
        "MXN": "MX-MXN",
        "NIO": "NI-NIO",
        "PAB": "PA-PAB",
        "PYG": "PY-PYG",
        "PEN": "PE-PEN",
        "UYU": "UY-UYU",
        "VES": "VE-VES",
        "EUR": "DE-EUR",
        "GBP": "GB-GBP",
        "JPY": "JP-JPY",
    ]

    static func resolvedID(for stored: String) -> String {
        if option(for: stored) != nil {
            return stored
        }
        if let legacy = legacyISOToDefaultCountryID[stored] {
            return legacy
        }
        return defaultID
    }

    static func canonicalize(storedID: String, symbol: String) -> (id: String, symbol: String) {
        let resolved = resolvedID(for: storedID)
        guard let match = option(for: resolved) else {
            let fallback = option(for: defaultID)!
            return (fallback.id, fallback.symbol)
        }
        return (match.id, match.symbol)
    }
}

enum DarkModePreference: String, CaseIterable, Identifiable, Codable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .system: String(localized: "theme.system")
        case .light: String(localized: "theme.light")
        case .dark: String(localized: "theme.dark")
        }
    }
}

enum DefaultLaunchScreen: String, CaseIterable, Identifiable, Codable {
    case dashboard = "dashboard"
    case chat = "chat"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .dashboard: String(localized: "launch.dashboard")
        case .chat: String(localized: "launch.ai_vault")
        }
    }
}

// MARK: - Robust Profile Configuration

@Model
final class UserProfileSettings {
    @Attribute(.unique) var id: String = UUID().uuidString
    var userName: String = "Local User"
    var userEmail: String = ""
    var selectedCurrencyCode: String = CountryCurrencyCatalog.defaultID
    var selectedCurrencySymbol: String = "$"
    var monthlyBudgetGoal: Double = 0.0
    var isSubscribed: Bool = false
    var isTrialExpired: Bool = false
    var trialStartDate: Date = Date()
    var hasLifetimeBasicAccess: Bool = false
    var isBiometricBootEnabled: Bool = false
    var monthlySavingsGoalPercentage: Double = 0.10
    var annualSavingsGoal: Double = 0.0
    var darkModePreference: String = DarkModePreference.system.rawValue
    var defaultLaunchScreen: String = DefaultLaunchScreen.dashboard.rawValue
    var welcomeMessageStatus: String = "visible"
    var monthEndReviewStatus: String = "visible"
    var isHapticFeedbackEnabled: Bool = true
    var isBusinessNotifyEnabled: Bool = false
    var isAdvancedSavingsEnabled: Bool = false
    var hasCompletedOnboarding: Bool = false
    var categoryBudgetTargetsJSON: String = "{}"
    var revenueBudgetTargetsJSON: String = "{}"

    @Relationship(deleteRule: .cascade, inverse: \RevenueStream.ownerProfile)
    var revenueStreams: [RevenueStream] = []

    @Relationship(deleteRule: .cascade, inverse: \ExpenseStream.ownerProfile)
    var expenseStreams: [ExpenseStream] = []

    @Relationship(deleteRule: .cascade, inverse: \AIVaultRecord.ownerProfile)
    var vaultRecords: [AIVaultRecord] = []

    init(
        id: String = UUID().uuidString,
        userName: String = "Local User",
        userEmail: String = "",
        selectedCurrencyCode: String = CountryCurrencyCatalog.defaultID,
        selectedCurrencySymbol: String = "$",
        monthlyBudgetGoal: Double = 0.0,
        isSubscribed: Bool = false,
        isTrialExpired: Bool = false,
        trialStartDate: Date = Date(),
        hasLifetimeBasicAccess: Bool = false,
        isBiometricBootEnabled: Bool = false,
        monthlySavingsGoalPercentage: Double = 0.10,
        annualSavingsGoal: Double = 0.0,
        darkModePreference: String = DarkModePreference.system.rawValue,
        defaultLaunchScreen: String = DefaultLaunchScreen.dashboard.rawValue,
        welcomeMessageStatus: String = "visible",
        monthEndReviewStatus: String = "visible",
        isHapticFeedbackEnabled: Bool = true,
        isBusinessNotifyEnabled: Bool = false,
        isAdvancedSavingsEnabled: Bool = false,
        hasCompletedOnboarding: Bool = false,
        categoryBudgetTargetsJSON: String = "{}",
        revenueBudgetTargetsJSON: String = "{}"
    ) {
        self.id = id
        self.userName = userName
        self.userEmail = userEmail
        self.selectedCurrencyCode = selectedCurrencyCode
        self.selectedCurrencySymbol = selectedCurrencySymbol
        self.monthlyBudgetGoal = monthlyBudgetGoal
        self.isSubscribed = isSubscribed
        self.isTrialExpired = isTrialExpired
        self.trialStartDate = trialStartDate
        self.hasLifetimeBasicAccess = hasLifetimeBasicAccess
        self.isBiometricBootEnabled = isBiometricBootEnabled
        self.monthlySavingsGoalPercentage = monthlySavingsGoalPercentage
        self.annualSavingsGoal = annualSavingsGoal
        self.darkModePreference = darkModePreference
        self.defaultLaunchScreen = defaultLaunchScreen
        self.welcomeMessageStatus = welcomeMessageStatus
        self.monthEndReviewStatus = monthEndReviewStatus
        self.isHapticFeedbackEnabled = isHapticFeedbackEnabled
        self.isBusinessNotifyEnabled = isBusinessNotifyEnabled
        self.isAdvancedSavingsEnabled = isAdvancedSavingsEnabled
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.categoryBudgetTargetsJSON = categoryBudgetTargetsJSON
        self.revenueBudgetTargetsJSON = revenueBudgetTargetsJSON
    }

    var resolvedDarkModePreference: DarkModePreference {
        DarkModePreference(rawValue: darkModePreference) ?? .system
    }

    var resolvedDefaultLaunchScreen: DefaultLaunchScreen {
        DefaultLaunchScreen(rawValue: defaultLaunchScreen) ?? .dashboard
    }

    var isWelcomeMessageVisible: Bool {
        welcomeMessageStatus == "visible"
    }

    static let trialWindowDays = 30

    /// Silver Tier lifetime access — maps to product `isSilverUser` gate checks.
    var isSilverUser: Bool {
        hasLifetimeBasicAccess
    }

    var trialDaysRemaining: Int {
        let calendar = Calendar.current
        let trialStart = calendar.startOfDay(for: trialStartDate)
        guard let trialEnd = calendar.date(
            byAdding: .day,
            value: Self.trialWindowDays,
            to: trialStart
        ) else {
            return 0
        }
        let today = calendar.startOfDay(for: Date())
        let days = calendar.dateComponents([.day], from: today, to: trialEnd).day ?? 0
        return max(0, days)
    }

    /// True when the 30-day trial has elapsed and the user lacks Silver or Gold access.
    var hasExceededTrialWindow: Bool {
        !isSilverUser && !isSubscribed && trialDaysRemaining <= 0
    }

    func syncTrialExpirationFlag() {
        isTrialExpired = hasExceededTrialWindow
    }

    /// Links orphan financial streams to this profile for CloudKit relationship integrity.
    func attachOrphanStreams(revenues: [RevenueStream], expenses: [ExpenseStream]) {
        for stream in revenues where stream.ownerProfile == nil {
            stream.ownerProfile = self
            if !revenueStreams.contains(where: { $0.id == stream.id }) {
                revenueStreams.append(stream)
            }
        }
        for stream in expenses where stream.ownerProfile == nil {
            stream.ownerProfile = self
            if !expenseStreams.contains(where: { $0.id == stream.id }) {
                expenseStreams.append(stream)
            }
        }
    }

    func attachRevenueStream(_ stream: RevenueStream) {
        stream.ownerProfile = self
        if !revenueStreams.contains(where: { $0.id == stream.id }) {
            revenueStreams.append(stream)
        }
    }

    func attachExpenseStream(_ stream: ExpenseStream) {
        stream.ownerProfile = self
        if !expenseStreams.contains(where: { $0.id == stream.id }) {
            expenseStreams.append(stream)
        }
    }

    func attachVaultRecord(_ record: AIVaultRecord) {
        record.ownerProfile = self
        if !vaultRecords.contains(where: { $0.id == record.id }) {
            vaultRecords.append(record)
        }
    }

    /// Non-persisted wrapper — reads/writes the JSON string backing store.
    @Transient
    var categoryBudgetTargets: [ExpenseCategory: Double] {
        get {
            let raw = Self.decodeRawTargets(from: categoryBudgetTargetsJSON)
            return Dictionary(uniqueKeysWithValues: ExpenseCategory.allCases.map { category in
                (category, raw[category.rawValue] ?? 0)
            })
        }
        set {
            let raw = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.rawValue, $0.value) })
            categoryBudgetTargetsJSON = Self.encodeRawTargets(raw)
        }
    }

    func budgetTarget(for category: ExpenseCategory) -> Double {
        let raw = Self.decodeRawTargets(from: categoryBudgetTargetsJSON)
        return raw[category.rawValue] ?? 0
    }

    func setBudgetTarget(_ value: Double, for category: ExpenseCategory) {
        var raw = Self.decodeRawTargets(from: categoryBudgetTargetsJSON)
        raw[category.rawValue] = max(0, value)
        categoryBudgetTargetsJSON = Self.encodeRawTargets(raw)
    }

    /// Non-persisted wrapper — reads/writes the revenue JSON backing store.
    @Transient
    var revenueBudgetTargets: [RevenueSourceType: Double] {
        get {
            let raw = Self.decodeRawTargets(from: revenueBudgetTargetsJSON)
            return Dictionary(uniqueKeysWithValues: RevenueSourceType.allCases.map { source in
                (source, raw[source.rawValue] ?? 0)
            })
        }
        set {
            let raw = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.rawValue, $0.value) })
            revenueBudgetTargetsJSON = Self.encodeRawTargets(raw)
        }
    }

    func revenueBudgetTarget(for source: RevenueSourceType) -> Double {
        let raw = Self.decodeRawTargets(from: revenueBudgetTargetsJSON)
        return raw[source.rawValue] ?? 0
    }

    func setRevenueBudgetTarget(_ value: Double, for source: RevenueSourceType) {
        var raw = Self.decodeRawTargets(from: revenueBudgetTargetsJSON)
        raw[source.rawValue] = max(0, value)
        revenueBudgetTargetsJSON = Self.encodeRawTargets(raw)
    }

    private static func decodeRawTargets(from json: String) -> [String: Double] {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data)
        else {
            return [:]
        }
        return decoded
    }

    private static func encodeRawTargets(_ raw: [String: Double]) -> String {
        guard let data = try? JSONEncoder().encode(raw),
              let json = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return json
    }
}

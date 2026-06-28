import SwiftUI
import SwiftData
import Combine
import AVFoundation
import Speech
import LocalAuthentication

// MARK: - Local Chat Message Schema

enum ChatBubbleTone {
    case user
    case assistantStandard
    case incomeConfirmation
    case expenseConfirmation
    case futureProjection
    case warning
}

enum AssistantConversationLanguage {
    case english
    case spanish
    case portuguese

    static func detect(from text: String) -> AssistantConversationLanguage {
        let lower = text
            .lowercased()
            .folding(options: .diacriticInsensitive, locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let portugueseMarkers = [
            "recebi", "ganhei", "faturei", "me pagaram", "gastei", "paguei", "comprei", "perdi",
            "proximo mes", "mes que vem", "mensal", "quinzenal", "semanal", "anual",
            "voce", "você", "nao", "não", "orçamento", "orçamento", "lançamento", "lancamento",
            "restaurante", "jantar", "doação", "doacao", "assinaturas",
        ]
        let spanishMarkers = [
            "gané", "gane", "recibí", "recibi", "conseguí", "consegui", "me pagaron",
            "gasté", "gaste", "pagué", "pague", "compré", "compre", "perdí", "perdi",
            "proximo mes", "próximo mes", "mensual", "quincenal", "semanal", "anual",
            "presupuesto", "anotado", "restaurante", "donación", "donacion", "suscripciones",
            "podrías", "podrias", "cuánto", "cuanto",
        ]

        let ptScore = portugueseMarkers.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }
        let esScore = spanishMarkers.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }

        if ptScore > esScore, ptScore >= 1 { return .portuguese }
        if esScore > ptScore, esScore >= 1 { return .spanish }
        return .english
    }
}

struct ChatMessage: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
    var tone: ChatBubbleTone
    var quotedReply: String?
    let timestamp: Date = Date()

    init(
        isUser: Bool,
        text: String,
        tone: ChatBubbleTone? = nil,
        isWarning: Bool = false,
        quotedReply: String? = nil
    ) {
        self.isUser = isUser
        self.text = text
        self.quotedReply = quotedReply
        if let tone {
            self.tone = tone
        } else if isUser {
            self.tone = .user
        } else {
            self.tone = Self.resolveAssistantTone(text: text, isWarning: isWarning)
        }
    }

    private static func resolveAssistantTone(text: String, isWarning: Bool) -> ChatBubbleTone {
        if isWarning { return .warning }
        if isLoggedConfirmation(text) {
            if isIncomeConfirmationText(text) { return .incomeConfirmation }
            if isExpenseConfirmationText(text) { return .expenseConfirmation }
        }
        if text.contains("🔒")
            || text.localizedCaseInsensitiveContains("access denied")
            || text.localizedCaseInsensitiveContains("acceso denegado")
            || text.localizedCaseInsensitiveContains("acesso negado")
        {
            return .warning
        }
        return .assistantStandard
    }

    private static func isLoggedConfirmation(_ text: String) -> Bool {
        text.hasPrefix("Logged ")
            || text.hasPrefix("Registré ")
            || text.hasPrefix("Registrei ")
    }

    static func isIncomeConfirmationText(_ text: String) -> Bool {
        (text.hasPrefix("Logged ") && text.contains(" from "))
            || (text.hasPrefix("Registré ") && text.contains(" de "))
            || (text.hasPrefix("Registrei ") && text.contains(" de "))
    }

    static func isExpenseConfirmationText(_ text: String) -> Bool {
        (text.hasPrefix("Logged ") && text.contains(" to "))
            || (text.hasPrefix("Registré ") && text.contains(" en "))
            || (text.hasPrefix("Registrei ") && text.contains(" em "))
    }

    static func toneForConfirmation(_ text: String) -> ChatBubbleTone {
        if text.hasPrefix("🔮 Future Projection Logged:")
            || text.contains("Proyección Futura Registrada:")
            || text.contains("Projeção Futura Registrada:")
        {
            return .futureProjection
        }
        if isIncomeConfirmationText(text) { return .incomeConfirmation }
        if isExpenseConfirmationText(text) { return .expenseConfirmation }
        return .assistantStandard
    }

    static func isConversationExpirationMessage(_ text: String) -> Bool {
        text == String(localized: "assistant.entry_expired")
            || text == String(localized: "assistant.entry_interrupted")
            || text == "Tu entrada pendiente expiró por inactividad. Puedes empezar de nuevo cuando quieras."
            || text == "Seu lançamento pendente expirou por inatividade. Você pode recomeçar quando quiser."
    }
}

// MARK: - Search-and-Mutate Modification State

enum ModificationProposalKind: Equatable {
    case inPlaceUpdate
    case historicalProjection(projectedStartDate: Date, targetMonthLabel: String)
}

struct PendingModificationRecord: Equatable {
    let kind: ModificationProposalKind
    let streamID: String
    let isExpense: Bool
    let itemName: String
    let oldAmount: Double
    let originPhrase: String
}

struct ModificationProposal: Equatable {
    let kind: ModificationProposalKind
    let streamID: String
    let isExpense: Bool
    let itemName: String
    let oldAmount: Double
    let newAmount: Double
}

// MARK: - Pending Conversation Memory State

enum AIFollowUpContext: Equatable {
    case none
    case awaitingCadence(partial: AssistantPartialEntry)
    case awaitingRevenueSource(
        amount: Double,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        sourcePhrase: String
    )
    case awaitingExpenseSubcategory(
        category: ExpenseCategory,
        amount: Double,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        sourcePhrase: String
    )
}

enum AssistantPartialEntry: Equatable {
    case expense(amount: Double, subcategory: ExpenseSubCategory?, sourcePhrase: String)
    case revenue(amount: Double, source: RevenueSourceType?, sourcePhrase: String)
}

struct PendingEntry: Identifiable, Equatable {
    let id: UUID
    var sourcePhrase: String
    let originalSourcePhrase: String
    var labelHint: String
    var partial: AssistantPartialEntry?
    var expenseCategory: ExpenseCategory?
    var amount: Double?
    var cadence: CashCadence?
    var frequency: RecurrenceFrequency?
    var revenueSource: RevenueSourceType?
    var missingKind: PendingMissingKind

    enum PendingMissingKind: Equatable {
        case cadence
        case amount
        case revenueSource
        case expenseSubcategory
        case unrecognized
    }

    init(
        id: UUID = UUID(),
        sourcePhrase: String,
        labelHint: String,
        partial: AssistantPartialEntry? = nil,
        expenseCategory: ExpenseCategory? = nil,
        amount: Double? = nil,
        cadence: CashCadence? = nil,
        frequency: RecurrenceFrequency? = nil,
        revenueSource: RevenueSourceType? = nil,
        missingKind: PendingMissingKind
    ) {
        self.id = id
        self.sourcePhrase = sourcePhrase
        self.originalSourcePhrase = sourcePhrase
        self.labelHint = labelHint
        self.partial = partial
        self.expenseCategory = expenseCategory
        self.amount = amount
        self.cadence = cadence
        self.frequency = frequency
        self.revenueSource = revenueSource
        self.missingKind = missingKind
    }

    var warningLine: String {
        switch missingKind {
        case .cadence:
            if let amount {
                let formatted = amount.truncatingRemainder(dividingBy: 1) == 0
                    ? String(format: "%.0f", amount)
                    : String(format: "%.2f", amount)
                return "I've noted your $\(formatted) entry! 📝 What is the recurrence cadence for this transaction?"
            }
            return "I've noted your entry! 📝 What is the recurrence cadence for this transaction?"
        case .amount:
            return "\"\(sourcePhrase)\" — missing amount."
        case .revenueSource:
            return "\"\(sourcePhrase)\" — missing income source type."
        case .expenseSubcategory:
            return "\"\(sourcePhrase)\" — missing expense subcategory for \(labelHint)."
        case .unrecognized:
            return "\"\(sourcePhrase)\" — could not identify a budget entry."
        }
    }
}

private enum VaultPanelMode: String, CaseIterable, Identifiable {
    case assistant = "Assistant"
    case vaultRecords = "Vault Records"

    var id: String { rawValue }
}

private struct VaultLedgerMonthSection: Identifiable {
    let id: Date
    let monthIdentifier: String
    let title: String
    let entries: [VaultLedgerEntry]
}

private struct VaultLedgerEntry: Identifiable {
    enum EntryKind {
        case insert
        case update
    }

    let id: String
    let kind: EntryKind
    let amount: Double
    let previousAmount: Double?
    let isIncome: Bool
    let categoryName: String
    let timestamp: Date
    let sourcePhrase: String
    let summaryLine: String?
    let isFutureProjected: Bool
    let futureMonthLabel: String?
}

// MARK: - NLP Engine

private enum AssistantCommitAction {
    case expense(
        amount: Double,
        subcategory: ExpenseSubCategory,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        startDate: Date,
        sourcePhrase: String
    )
    case revenue(
        amount: Double,
        source: RevenueSourceType,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        startDate: Date,
        sourcePhrase: String
    )
}

private enum AssistantPrimaryIntent {
    case inquiryBreakdown
    case runwayHealth
    case categoryStatus
    case logger
    case offTopic
}

private enum SecureQueryRoute {
    case streamBreakdown(queryText: String)
    case runway(queryText: String)
    case categoryStatus(queryText: String)
}

private enum StreamBreakdownFocus {
    case revenue
    case expense
    case both
}

private struct AssistantBatchResult {
    var commits: [AssistantCommitAction] = []
    var confirmations: [String] = []
    var warnings: [String] = []
    var pendingEntries: [PendingEntry] = []
    var followUpQuestion: String?
    var followUpContext: AIFollowUpContext = .none
    var statusReports: [String] = []
    var pendingSecureQuery: SecureQueryRoute?
    var offTopicKind: AssistantOffTopicKind = .none
    var modificationProposal: ModificationProposal?
    var responseLanguage: AssistantConversationLanguage = .english
}

private enum AssistantOffTopicKind {
    case none
    case softRedirect
    case guardrail
}

private struct AssistantNLPEngine {

    private static let guardrailMessage =
        "I am programmed exclusively to help you manage your budget. Let me know when you have an entry to log or a budget status to check."

    private static let oneTimeDefaultSubcategories: Set<ExpenseSubCategory> = [
        .homeRepair, .gasFuel, .uberRideshare, .carMaintenance, .groceries, .movieNight,
        .coffeeRun, .restaurantDinner, .fastFood, .diningMiscellaneous, .sportCourtRental,
        .travelFlightHotel, .leisureMiscellaneous, .emergencyCash, .oneOffGift, .donation,
        .customMisc, .uncategorizedBlock,
        .lifeInsurance, .healthInsurance, .medicalExpenses, .supplements,
    ]

    private static let cadenceRequiredExpenseSubcategories: Set<ExpenseSubCategory> = [
        .rentPayout, .mortgage, .propertyTax, .carInsurance, .busTrainPass,
        .netflixStreaming, .gymMembership,
        .electricBill, .waterUtility, .internetPlan, .phoneBill, .gasBill
    ]

    private static let subCategoryAliases: [ExpenseSubCategory: [String]] = [
        .rentPayout: ["rent payout", "pay rent", "rent payment"],
        .homeRepair: ["home repair", "home fix", "house repair"],
        .mortgage: ["mortgage"],
        .propertyTax: ["property tax"],
        .miscellaneous: ["miscellaneous", "misc", "housing misc", "housing miscellaneous"],
        .gasFuel: ["gas fuel", "gas", "fuel", "pump"],
        .uberRideshare: ["uber", "taxi", "rideshare", "lyft", "uber/rideshare", "uber/taxi"],
        .carInsurance: ["car insurance", "auto insurance", "vehicle insurance"],
        .carMaintenance: [
            "vehicle maintenance", "car maintenance", "car repair", "car repairs",
            "auto repair", "auto repairs", "car fix", "mechanic", "tires", "tyres",
            "oil change", "brake repair", "auto shop",
            "reparación de auto", "reparacion de auto", "reparo de carro", "mecánico", "mecanico",
        ],
        .busTrainPass: [
            "bus/metro/train", "bus/metro/train pass", "bus/train pass", "bus pass",
            "metro pass", "train pass", "transit pass", "metro",
            "metro/autobús", "metro/autobus", "autobús", "autobus",
            "metro/ônibus", "metro/onibus", "ônibus", "onibus",
        ],
        .coffeeRun: ["coffee run", "coffee", "café", "cafe"],
        .groceries: ["groceries", "grocery", "supermercado", "comestibles"],
        .restaurantDinner: [
            "restaurant dinner", "restaurant dining", "restaurant", "dining", "dinner",
            "comida/restaurante", "comida", "restaurante/jantar", "restaurante", "jantar",
        ],
        .fastFood: ["fast food", "comida rápida", "comida rapida"],
        .diningMiscellaneous: ["dining misc", "dining miscellaneous", "food misc", "groceries misc"],
        .electricBill: ["electric bill", "electric", "luz", "electricidad"],
        .waterUtility: ["water utility", "water bill", "water", "agua"],
        .internetPlan: ["internet plan", "internet"],
        .phoneBill: ["phone bill", "phone", "teléfono", "telefone", "celular"],
        .gasBill: [
            "gas bill", "gas utility", "natural gas", "natural gas bill", "heating bill",
            "gas natural", "gás utilitário", "gas utilitario", "gás", "gas",
        ],
        .netflixStreaming: [
            "netflix/streaming", "netflix", "streaming", "streaming & subs", "streaming subs",
            "subscriptions", "subs", "suscripciones", "suscripcion", "assinaturas/subs", "assinaturas",
        ],
        .sportCourtRental: [
            "sport court rental", "court rental", "sports court", "sport court",
            "alquiler de cancha", "aluguel de quadra", "cancha", "quadra",
        ],
        .gymMembership: ["gym membership", "gym", "gimnasio", "academia"],
        .movieNight: ["movie night", "movie", "movies", "cine", "película", "filme"],
        .travelFlightHotel: [
            "travel flight/hotel", "flight/hotel", "flight", "hotel", "travel",
            "vuelo/hotel", "vuelo", "voo/hotel", "voo",
        ],
        .leisureMiscellaneous: ["leisure misc", "leisure miscellaneous", "fun misc"],
        .lifeInsurance: [
            "life insurance", "life cover", "life policy",
            "seguro de vida", "cobertura de vida",
        ],
        .healthInsurance: [
            "health insurance", "medical insurance", "health plan", "health coverage",
            "doctor", "dentist", "clinic", "hospital",
            "seguro de salud", "seguro médico", "seguro medico", "plano de saúde", "plano de saude",
            "médico", "medico", "dentista", "clínica", "clinica",
        ],
        .medicalExpenses: [
            "medical expenses", "medical expense", "pharmacy", "medicine", "prescription", "meds",
            "copay", "co-pay", "farmacia", "medicina", "receta", "medicamentos",
            "gastos médicos", "gastos medicos", "despesas médicas", "despesas medicas",
            "farmácia", "medicamento", "receita",
        ],
        .supplements: [
            "supplements", "vitamins", "protein", "creatine",
            "suplementos", "vitaminas", "proteína", "proteina", "creatina",
        ],
        .emergencyCash: ["emergency cash", "efectivo de emergencia", "dinheiro de emergência"],
        .oneOffGift: ["one-off gift", "one-off gifts", "one off gift", "one off gifts", "gift", "regalo", "presente"],
        .donation: ["donation", "donate", "charity", "charitable", "donación", "donacion", "doação", "doacao"],
        .customMisc: ["custom", "custom expense", "custom misc"],
        .uncategorizedBlock: ["uncategorized", "uncategorized expense", "misc expense"]
    ]

    private static let expenseCategoryAliases: [ExpenseCategory: [String]] = [
        .healthAndBeauty: [
            "health and beauty", "health & beauty", "health beauty",
            "salud y belleza", "saúde e beleza", "saude e beleza",
        ],
    ]

    private static let revenueSourceAliases: [RevenueSourceType: [String]] = [
        .salary: ["salary", "primary salary", "paycheck", "wage", "wages", "salario", "salário"],
        .freelance: ["freelance", "freelance project", "project payout", "contract", "contrato"],
        .realEstate: [
            "real estate", "real estate rent", "rental income", "rent income",
            "renta inmobiliaria", "aluguel imobiliario", "aluguel imobiliário",
        ],
        .dividends: ["dividend", "dividends", "dividend cash", "dividendo", "dividendos"],
        .misc: ["miscellaneous income", "misc income", "miscelaneo", "miscelâneo", "diversos"],
    ]

    private static let masterIncomeFallbackKeywords: [String] = [
        "got paid", "earned", "received money", "received payment", "received a payment",
        "money received", "got money", "payment received", "was paid", "pay received",
        "was given", "collected", "that i was owed", "i was owed",
        "gané", "gane", "recibí", "recibi", "conseguí", "consegui", "me pagaron",
        "recebi", "ganhei", "faturei", "me pagaram",
    ]

    private static let outflowVerbKeywords: [String] = [
        "spent", "spend", "paid", "pay ", "bought", "purchase", "cost",
        "gasté", "gaste", "pagué", "pague", "compré", "compre", "perdí", "perdi",
        "gastei", "paguei", "comprei", "perdi",
    ]

    private static let inflowVerbPatterns: [String] = [
        #"\bgot\b"#,
        #"was given"#,
        #"was paid"#,
        #"\bcollected\b"#,
        #"\breceived\b"#,
        #"\bgane\b"#,
        #"\bgané\b"#,
        #"\brecibi\b"#,
        #"\brecibí\b"#,
        #"\bconsegui\b"#,
        #"\bconseguí\b"#,
        #"me pagaron"#,
        #"\brecebi\b"#,
        #"\bganhei\b"#,
        #"\bfaturei\b"#,
        #"me pagaram"#,
    ]

    private static let financialInquiryMarkers: [String] = [
        "how much", "how am i", "how are we", "total", "budget", "status",
        "am i over", "over budget", "under budget", "on target", "balance",
        "doing on", "spent on", "spending on", "earned on", "income from",
        "how much have i spent", "how much did i spend", "budget status",
        "out of my target", "budget health", "category total",
        "expense total", "expense totals", "total expenses", "income total",
        "income position", "income positions", "total income", "spending total"
    ]

    private static let monthNameTokens: [(String, Int)] = [
        ("january", 1), ("jan", 1), ("enero", 1), ("janeiro", 1),
        ("february", 2), ("feb", 2), ("febrero", 2), ("fevereiro", 2),
        ("march", 3), ("mar", 3), ("marzo", 3), ("marco", 3),
        ("april", 4), ("apr", 4), ("abril", 4),
        ("may", 5), ("mayo", 5), ("maio", 5),
        ("june", 6), ("jun", 6), ("junio", 6), ("junho", 6),
        ("july", 7), ("jul", 7), ("julio", 7), ("julho", 7),
        ("august", 8), ("aug", 8), ("agosto", 8),
        ("september", 9), ("sep", 9), ("sept", 9), ("septiembre", 9), ("setembro", 9),
        ("october", 10), ("oct", 10), ("octubre", 10), ("outubro", 10),
        ("november", 11), ("nov", 11), ("noviembre", 11), ("novembro", 11),
        ("december", 12), ("dec", 12), ("diciembre", 12), ("dezembro", 12),
    ]

    private struct ExpenseStatusMatch {
        let category: ExpenseCategory
        let subcategory: ExpenseSubCategory?
    }

    private static let budgetKeywords: [String] = [
        "budget", "spent", "spend", "spending", "expense", "expenses", "income", "earn", "earned",
        "received", "salary", "groceries", "rent", "target", "log", "track", "savings", "cash",
        "payout", "inflow", "outflow", "category", "balance", "afford", "over budget", "under budget"
    ]

    private static let informationalTriggers: [String] = [
        "remind me", "how much", "what are", "show me", "what do", "tell me",
        "what is", "what's", "how many", "give me", "break down", "breakdown"
    ]

    private static let informationalVerbTokens: [String] = [
        "list", "check", "show", "remind", "breakdown", "view"
    ]

    private static let financeDirectionKeywords: [String] = [
        "earned", "earn", "income", "revenue", "streams", "categories",
        "spent", "expenses", "expense", "outflows", "outflow", "costs", "cost",
        "i've earned", "i spent", "inflow", "make", "made", "spending"
    ]

    private static let financeDirectionTokens: [String] = [
        "earned", "earn", "income", "revenue", "streams", "categories",
        "spent", "expenses", "expense", "outflows", "outflow", "costs", "cost",
        "inflow", "make", "made", "spending"
    ]

    private static let revenueInferenceSignals: [String] = [
        "earned", "earn", "income", "revenue", "make", "made", "inflow",
        "i've earned", "paycheck", "salary"
    ]

    private static let expenseInferenceSignals: [String] = [
        "spent", "expenses", "expense", "outflows", "outflow", "costs", "cost",
        "spending", "i spent"
    ]

    private static let runwayGenericHooks: [String] = [
        "my status", "overall status", "financial status", "budget status",
        "how much", "show me my", "check my status", "runway", "health"
    ]

    static func classifyIntent(_ lower: String) -> AssistantPrimaryIntent {
        let text = normalizeSpokenQuery(lower)

        if looksLikeTransactionLog(text) { return .logger }
        if isInquiryBreakdownIntent(text) { return .inquiryBreakdown }
        if isGenericRunwayInquiry(text) { return .runwayHealth }
        if isRunwayHealthIntent(text) { return .runwayHealth }
        if isStatusQuery(text) { return .categoryStatus }
        if containsLoggerDigits(text) { return .logger }
        if isBudgetRelated(text) { return .offTopic }
        return .offTopic
    }

    private static func normalizeSpokenQuery(_ raw: String) -> String {
        var text = raw
            .lowercased()
            .folding(options: .diacriticInsensitive, locale: nil)
        text = text.replacingOccurrences(of: "’", with: "'")
        text = text
            .replacingOccurrences(of: "how much i've i", with: "how much i've")
            .replacingOccurrences(of: "how much i i", with: "how much i")
            .replacingOccurrences(of: "what do i i", with: "what do i")
            .replacingOccurrences(of: "what are my my", with: "what are my")
            .replacingOccurrences(of: "i've i", with: "i've")
            .replacingOccurrences(of: "i i ", with: "i ")

        while text.contains("  ") {
            text = text.replacingOccurrences(of: "  ", with: " ")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractWordTokens(from text: String) -> [String] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.lowercased() }
            .filter { !$0.isEmpty }
    }

    private static func fuzzyTokenMatch(_ token: String, _ keyword: String) -> Bool {
        if token == keyword { return true }
        guard token.count >= 3, keyword.count >= 3 else { return false }
        if token.hasPrefix(String(keyword.prefix(min(4, keyword.count)))) { return true }
        if keyword.hasPrefix(String(token.prefix(min(4, token.count)))) { return true }
        return levenshteinDistance(token, keyword) <= 1
    }

    private static func tokenMatchesAny(_ text: String, words: [String]) -> Bool {
        let tokens = extractWordTokens(from: text)
        for word in words {
            if text.contains(word) { return true }
            for token in tokens where fuzzyTokenMatch(token, word) {
                return true
            }
        }
        return false
    }

    private static func hasInformationalVerb(in text: String) -> Bool {
        informationalTriggers.contains { text.contains($0) }
            || tokenMatchesAny(text, words: informationalVerbTokens)
    }

    private static func hasFinanceDirectionKeyword(in text: String) -> Bool {
        financeDirectionKeywords.contains { text.contains($0) }
            || tokenMatchesAny(text, words: financeDirectionTokens)
    }

    private static func looksLikeTransactionLog(_ text: String) -> Bool {
        guard containsLoggerDigits(text) else { return false }
        let loggingMarkers = [
            "spent", "spend", "paid", "log", "add", "got", "received",
            "earned", "bought", "cost", "charge",
            "gaste", "pague", "compre", "perdi", "ganhe", "ganhe", "gane", "recibi", "consegui",
            "gastei", "paguei", "comprei", "recebi", "ganhei", "faturei",
        ]
        return loggingMarkers.contains { text.contains($0) }
            || outflowVerbKeywords.contains { text.contains($0) }
            || matchesInflowVerbWithAmount(text)
    }

    private static func isGenericRunwayInquiry(_ text: String) -> Bool {
        guard hasInformationalVerb(in: text), !hasFinanceDirectionKeyword(in: text) else { return false }
        return runwayGenericHooks.contains { text.contains($0) }
    }

    private static func isInquiryBreakdownIntent(_ text: String) -> Bool {
        guard hasInformationalVerb(in: text) else { return false }
        if hasFinanceDirectionKeyword(in: text) { return true }

        let listBreakdownTokens = ["streams", "categories", "breakdown", "itemize", "each"]
        return tokenMatchesAny(text, words: listBreakdownTokens)
            || text.contains("break down")
    }

    private static func levenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let left = Array(lhs)
        let right = Array(rhs)
        if left.isEmpty { return right.count }
        if right.isEmpty { return left.count }

        var matrix = Array(repeating: Array(repeating: 0, count: right.count + 1), count: left.count + 1)
        for i in 0...left.count { matrix[i][0] = i }
        for j in 0...right.count { matrix[0][j] = j }

        for i in 1...left.count {
            for j in 1...right.count {
                let cost = left[i - 1] == right[j - 1] ? 0 : 1
                matrix[i][j] = min(
                    matrix[i - 1][j] + 1,
                    matrix[i][j - 1] + 1,
                    matrix[i - 1][j - 1] + cost
                )
            }
        }
        return matrix[left.count][right.count]
    }

    private static let runwayHealthHooks: [String] = [
        "how's my revenue", "hows my revenue", "how is my revenue",
        "can i spend", "can i pay", "should i wait", "should i spend",
        "how are we doing", "how am i doing overall", "financial health",
        "liquidity", "runway", "clear to spend", "freeze spending",
        "is my revenue on target", "overall budget health", "cash flow position",
        "net cash flow", "can i afford"
    ]

    private static func isRunwayHealthIntent(_ text: String) -> Bool {
        if mentionsMasterFinancialCategory(text) {
            return isMacroRevenueOverviewQuery(text) || isAggregateExpenseTotalQuery(text)
        }
        if runwayHealthHooks.contains(where: { text.contains($0) }) { return true }
        if isMacroRevenueOverviewQuery(text), !mentionsSpecificRevenueSource(text) { return true }
        if isAggregateExpenseTotalQuery(text) { return true }
        return false
    }

    private static func containsLoggerDigits(_ text: String) -> Bool {
        extractAmount(from: text) != nil
    }

    private static func breakdownFocus(for text: String) -> StreamBreakdownFocus {
        let normalized = normalizeSpokenQuery(text)
        let hasRevenue = revenueInferenceSignals.contains { normalized.contains($0) }
            || tokenMatchesAny(normalized, words: ["earn", "earned", "income", "revenue", "make", "made"])
        let hasExpense = expenseInferenceSignals.contains { normalized.contains($0) }
            || tokenMatchesAny(normalized, words: ["spent", "expenses", "expense", "costs", "cost", "outflow"])

        if hasRevenue && !hasExpense { return .revenue }
        if hasExpense && !hasRevenue { return .expense }
        return .both
    }

    private static func totalSpentExpenses(
        from expenseStreams: [ExpenseStream],
        queryMonth: Date
    ) -> Double {
        ExpenseBreakdownMathEngine.categoryTotals(
            expenses: expenseStreams,
            scope: .thisMonth,
            selectedMonth: queryMonth
        ).reduce(0) { $0 + $1.amount }
    }

    private static func combinedExpenseTarget(for userSettings: UserProfileSettings) -> Double {
        ExpenseCategory.allCases.reduce(0) { partial, category in
            partial + userSettings.budgetTarget(for: category)
        }
    }

    private static func formatCurrency(_ value: Double, symbol: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencySymbol = symbol
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: value))
            ?? "\(symbol)\(String(format: "%.2f", value))"
    }

    static func buildStreamBreakdownReport(
        from lower: String,
        currencySymbol: String,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        selectedMonth: Date
    ) -> String {
        let normalized = normalizeSpokenQuery(lower)
        let queryMonth = resolveQueryMonth(from: normalized, referenceDate: selectedMonth)
        let periodLabel = monthLabel(for: queryMonth)
        let focus = breakdownFocus(for: normalized)
        var sections: [String] = ["Stream breakdown for \(periodLabel):"]

        if focus == .revenue || focus == .both {
            let revenueTotals = RevenueBreakdownMathEngine.sourceTotals(
                revenues: revenueStreams,
                selectedMonth: queryMonth
            )
            if revenueTotals.isEmpty {
                sections.append("\nIncome Streams:\n• No active revenue streams this month.")
            } else {
                let lines = revenueTotals.map {
                    "🟢 \($0.label): \(formatCurrency($0.amount, symbol: currencySymbol))"
                }
                sections.append("\nIncome Streams:\n" + lines.map { "• \($0)" }.joined(separator: "\n"))
            }
        }

        if focus == .expense || focus == .both {
            let expenseTotals = ExpenseBreakdownMathEngine.categoryTotals(
                expenses: expenseStreams,
                scope: .thisMonth,
                selectedMonth: queryMonth
            )
            if expenseTotals.isEmpty {
                sections.append("\nExpense Categories:\n• No active expense categories this month.")
            } else {
                let lines = expenseTotals.map {
                    "🔴 \($0.label): \(formatCurrency($0.amount, symbol: currencySymbol))"
                }
                sections.append("\nExpense Categories:\n" + lines.map { "• \($0)" }.joined(separator: "\n"))
            }
        }

        return sections.joined(separator: "\n")
    }

    static func buildLiquidityRunwayReport(
        from lower: String,
        currencySymbol: String,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        userSettings: UserProfileSettings,
        selectedMonth: Date
    ) -> String {
        let queryMonth = resolveQueryMonth(from: lower, referenceDate: selectedMonth)
        let periodLabel = monthLabel(for: queryMonth)

        let totalInflow = totalEarnedRevenue(from: revenueStreams, queryMonth: queryMonth)
        let totalOutflow = totalSpentExpenses(from: expenseStreams, queryMonth: queryMonth)
        let netRunway = totalInflow - totalOutflow

        let inflowTarget = combinedRevenueTarget(for: userSettings)
        let outflowTarget = combinedExpenseTarget(for: userSettings)

        let spendToIncomeRatio = totalInflow > 0 ? totalOutflow / totalInflow : (totalOutflow > 0 ? 2.0 : 0)

        let decision: String
        let band: String
        if spendToIncomeRatio <= 0.8 {
            decision = "Clear to spend"
            band = "⚪"
        } else if spendToIncomeRatio <= 1.1 {
            decision = "On track — monitor cash flow"
            band = "🟢"
        } else {
            decision = "Runway alert — Freeze spending"
            band = "🔴"
        }

        var report = """
        \(band) Liquidity Runway — \(periodLabel)

        Total Inflow: \(formatCurrency(totalInflow, symbol: currencySymbol))
        Total Outflow: \(formatCurrency(totalOutflow, symbol: currencySymbol))
        Net Cash Flow: \(formatCurrency(netRunway, symbol: currencySymbol))
        """

        if inflowTarget > 0 || outflowTarget > 0 {
            report += """

            Targets — Inflow: \(formatCurrency(inflowTarget, symbol: currencySymbol)) · Outflow: \(formatCurrency(outflowTarget, symbol: currencySymbol))
            """
        }

        report += """

        Decision: \(decision)
        """

        return report
    }

    static func deliverSecureReport(
        for route: SecureQueryRoute,
        currencySymbol: String,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        userSettings: UserProfileSettings,
        selectedMonth: Date
    ) -> String? {
        let lower = switch route {
        case .streamBreakdown(let text), .runway(let text), .categoryStatus(let text):
            text.lowercased()
        }

        switch route {
        case .streamBreakdown:
            return buildStreamBreakdownReport(
                from: lower,
                currencySymbol: currencySymbol,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams,
                selectedMonth: selectedMonth
            )

        case .runway:
            return buildLiquidityRunwayReport(
                from: lower,
                currencySymbol: currencySymbol,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams,
                userSettings: userSettings,
                selectedMonth: selectedMonth
            )

        case .categoryStatus:
            return buildStatusReport(
                from: lower,
                currencySymbol: currencySymbol,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams,
                userSettings: userSettings,
                selectedMonth: selectedMonth
            )
        }
    }

    static func splitBatchEntries(from text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\n", with: "|")
            .replacingOccurrences(of: ";", with: "|")

        var segments: [String] = []
        for chunk in normalized.components(separatedBy: "|") {
            let trimmedChunk = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedChunk.isEmpty else { continue }

            if trimmedChunk.lowercased().contains(" and ")
                || trimmedChunk.lowercased().contains(" y ")
                || trimmedChunk.lowercased().contains(" e ")
            {
                let separators = [" and ", " y ", " e "]
                var parts: [String] = [trimmedChunk]
                for separator in separators {
                    parts = parts.flatMap { chunk in
                        chunk.components(separatedBy: separator)
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                    }
                }
                segments.append(contentsOf: parts)
            } else {
                segments.append(trimmedChunk)
            }
        }
        return segments
    }

    // MARK: - Search-and-Mutate

    private static let modificationVerbMarkers = [
        "went up to", "went down to", "increased to", "decreased to",
        "increase to", "increase", "decrease to", "decrease",
        "raise to", "raised to", "lower to", "reduced to",
        "changed to", "update to", "set to", "update", "change",
    ]

    private struct LedgerStreamMatch {
        let streamID: String
        let isExpense: Bool
        let itemName: String
        let currentAmount: Double
        let matchScore: Int
    }

    static func isModificationConfirmation(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokens = ["yes", "confirm", "confirmed", "go ahead", "do it", "yup", "yeah", "sure", "ok", "okay"]
        return tokens.contains { token in
            lower == token || lower.hasPrefix("\(token) ") || lower.hasSuffix(" \(token)")
        }
    }

    static func isModificationRejection(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokens = ["no", "cancel", "cancelled", "nope", "stop", "don't", "do not"]
        return tokens.contains { token in
            lower == token || lower.hasPrefix("\(token) ") || lower.hasSuffix(" \(token)")
                || lower.contains("don't") || lower.contains("do not")
        }
    }

    static func modificationProposalMessage(
        itemName: String,
        oldAmount: Double,
        newAmount: Double,
        currencySymbol: String,
        targetMonthLabel: String? = nil
    ) -> String {
        let base = String(
            format: String(localized: "assistant.modification_proposal"),
            itemName,
            currencySymbol,
            formatNumber(oldAmount),
            formatNumber(newAmount)
        )
        guard let targetMonthLabel else { return base }
        return "\(base) (scoped to \(targetMonthLabel))"
    }

    static func historicalProjectionProposalMessage(
        itemName: String,
        oldAmount: Double,
        newAmount: Double,
        currencySymbol: String,
        targetMonthLabel: String
    ) -> String {
        "I found your active \(itemName) baseline set to \(currencySymbol)\(formatNumber(oldAmount)) in your history. Would you like me to project this update to \(currencySymbol)\(formatNumber(newAmount)) starting in \(targetMonthLabel)?"
    }

    static func historicalProjectionSuccessMessage(
        itemName: String,
        newAmount: Double,
        currencySymbol: String,
        targetMonthLabel: String
    ) -> String {
        "🔮 Future Projection Logged: Projected your recurring \(itemName) entry to \(currencySymbol)\(formatNumber(newAmount)) starting in \(targetMonthLabel)! All upcoming runway metrics adjusted."
    }

    static func vaultUpdateSummaryLine(
        itemName: String,
        oldAmount: Double,
        newAmount: Double,
        currencySymbol: String
    ) -> String {
        "\(itemName): \(currencySymbol)\(formatNumber(oldAmount)) ➔ \(currencySymbol)\(formatNumber(newAmount))"
    }

    static func modificationSuccessMessage(
        itemName: String,
        oldAmount: Double,
        newAmount: Double,
        currencySymbol: String
    ) -> String {
        String(
            format: String(localized: "assistant.modification_success"),
            itemName,
            currencySymbol,
            formatNumber(oldAmount),
            formatNumber(newAmount)
        )
    }

    static func modificationRejectionMessage(
        itemName: String,
        oldAmount: Double,
        currencySymbol: String
    ) -> String {
        String(
            format: String(localized: "assistant.modification_rejected"),
            itemName,
            currencySymbol,
            formatNumber(oldAmount)
        )
    }

    private static func isModificationIntent(_ lower: String) -> Bool {
        modificationVerbMarkers.contains { lower.contains($0) }
    }

    private static func extractModificationTargetAmount(from lower: String) -> Double? {
        let prioritizedMarkers = [
            " went up to ", " went down to ", " increased to ", " decreased to ",
            " increase to ", " decrease to ", " raise to ", " raised to ",
            " changed to ", " update to ", " set to ", " to ",
        ]
        for marker in prioritizedMarkers {
            guard let range = lower.range(of: marker) else { continue }
            let tail = String(lower[range.upperBound...])
            if let amount = extractAmount(from: tail) {
                return amount
            }
        }
        return extractAmount(from: lower)
    }

    private static func isStreamActiveInMonth(
        startDate: Date,
        endDate: Date?,
        cadence: CashCadence,
        frequency: RecurrenceFrequency,
        targetMonth: Date
    ) -> Bool {
        FinancialTimelineHelper.occurrencesInMonth(
            startDate: startDate,
            endDate: endDate,
            cadence: cadence,
            frequency: frequency,
            targetMonth: targetMonth
        ) > 0
    }

    private static func searchableExpenseLabels(for expense: ExpenseStream) -> [(String, Int)] {
        var labels: [(String, Int)] = []
        let subcategory = ExpenseSubCategory.resolve(stored: expense.subCategory, in: expense.mainCategory)
        labels.append((subcategory.localizedTitle.lowercased(), 12))
        labels.append((subcategory.rawValue.lowercased(), 10))
        labels.append((expense.mainCategory.localizedTitle.lowercased(), 6))

        if let aliases = subCategoryAliases[subcategory] {
            for alias in aliases {
                labels.append((alias.lowercased(), 11))
            }
        }

        let phrase = expense.aiSourcePhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !phrase.isEmpty {
            labels.append((phrase, 13))
        }

        return labels
    }

    private static func searchableRevenueLabels(for revenue: RevenueStream) -> [(String, Int)] {
        var labels: [(String, Int)] = []
        let name = revenue.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !name.isEmpty {
            labels.append((name, 14))
        }

        labels.append((revenue.sourceType.localizedTitle.lowercased(), 11))
        labels.append((revenue.sourceType.rawValue.lowercased(), 9))

        if let aliases = revenueSourceAliases[revenue.sourceType] {
            for alias in aliases {
                labels.append((alias.lowercased(), 10))
            }
        }

        let phrase = revenue.aiSourcePhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !phrase.isEmpty {
            labels.append((phrase, 13))
        }

        return labels
    }

    private struct RankedLedgerStreamMatch {
        let match: LedgerStreamMatch
        let startDate: Date
    }

    /// Tier 1 — scan strictly within the targeted future month for an anchored match.
    private static func detectModificationProposal(
        text: String,
        lower: String,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        selectedMonth: Date,
        explicitTimeline: TimelineProjection? = nil
    ) -> ModificationProposal? {
        guard isModificationIntent(lower),
              let newAmount = extractModificationTargetAmount(from: lower)
        else {
            return nil
        }

        let timelineProjection = explicitTimeline ?? parseTimelineProjection(from: text)
        let searchMonth = timelineProjection?.startDate ?? monthStart(for: selectedMonth)
        let isScopedToExplicitMonth = timelineProjection != nil
        let scopedMonthStart = isScopedToExplicitMonth ? monthStart(for: searchMonth) : nil

        var candidates: [LedgerStreamMatch] = []

        for expense in expenseStreams {
            if isScopedToExplicitMonth {
                guard monthStart(for: expense.startDate) == scopedMonthStart else { continue }
            } else {
                guard isStreamActiveInMonth(
                    startDate: expense.startDate,
                    endDate: expense.endDate,
                    cadence: expense.cadence,
                    frequency: expense.frequency,
                    targetMonth: searchMonth
                ) else { continue }
            }

            for (label, score) in searchableExpenseLabels(for: expense) where lower.contains(label) {
                let subcategory = ExpenseSubCategory.resolve(stored: expense.subCategory, in: expense.mainCategory)
                candidates.append(
                    LedgerStreamMatch(
                        streamID: expense.id,
                        isExpense: true,
                        itemName: subcategory.localizedTitle,
                        currentAmount: expense.amount,
                        matchScore: score + label.count
                    )
                )
            }
        }

        for revenue in revenueStreams {
            if isScopedToExplicitMonth {
                guard monthStart(for: revenue.startDate) == scopedMonthStart else { continue }
            } else {
                guard isStreamActiveInMonth(
                    startDate: revenue.startDate,
                    endDate: revenue.endDate,
                    cadence: revenue.cadence,
                    frequency: revenue.frequency,
                    targetMonth: searchMonth
                ) else { continue }
            }

            for (label, score) in searchableRevenueLabels(for: revenue) where lower.contains(label) {
                let displayName = revenue.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? revenue.sourceType.localizedTitle
                    : revenue.name
                candidates.append(
                    LedgerStreamMatch(
                        streamID: revenue.id,
                        isExpense: false,
                        itemName: displayName,
                        currentAmount: revenue.grossAmount,
                        matchScore: score + label.count
                    )
                )
            }
        }

        guard let best = candidates.max(by: { $0.matchScore < $1.matchScore }) else {
            return nil
        }

        let tied = candidates.filter { $0.matchScore == best.matchScore }
        guard tied.count == 1 else { return nil }

        return ModificationProposal(
            kind: .inPlaceUpdate,
            streamID: best.streamID,
            isExpense: best.isExpense,
            itemName: best.itemName,
            oldAmount: best.currentAmount,
            newAmount: newAmount
        )
    }

    /// Tier 2 — look back across the full ledger for the most recent recurring parent baseline.
    private static func detectHistoricalProjectionProposal(
        text: String,
        lower: String,
        lockedTimeline: TimelineProjection,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        newAmount: Double
    ) -> ModificationProposal? {
        guard isModificationIntent(lower) else { return nil }

        let scopedMonthStart = monthStart(for: lockedTimeline.startDate)
        var candidates: [RankedLedgerStreamMatch] = []

        for expense in expenseStreams {
            guard expense.cadence == .recurring else { continue }
            guard monthStart(for: expense.startDate) != scopedMonthStart else { continue }

            for (label, score) in searchableExpenseLabels(for: expense) where lower.contains(label) {
                let subcategory = ExpenseSubCategory.resolve(stored: expense.subCategory, in: expense.mainCategory)
                candidates.append(
                    RankedLedgerStreamMatch(
                        match: LedgerStreamMatch(
                            streamID: expense.id,
                            isExpense: true,
                            itemName: subcategory.localizedTitle,
                            currentAmount: expense.amount,
                            matchScore: score + label.count
                        ),
                        startDate: expense.startDate
                    )
                )
            }
        }

        for revenue in revenueStreams {
            guard revenue.cadence == .recurring else { continue }
            guard monthStart(for: revenue.startDate) != scopedMonthStart else { continue }

            for (label, score) in searchableRevenueLabels(for: revenue) where lower.contains(label) {
                let displayName = revenue.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? revenue.sourceType.localizedTitle
                    : revenue.name
                candidates.append(
                    RankedLedgerStreamMatch(
                        match: LedgerStreamMatch(
                            streamID: revenue.id,
                            isExpense: false,
                            itemName: displayName,
                            currentAmount: revenue.grossAmount,
                            matchScore: score + label.count
                        ),
                        startDate: revenue.startDate
                    )
                )
            }
        }

        guard let topScore = candidates.map(\.match.matchScore).max() else { return nil }

        let topCandidates = candidates.filter { $0.match.matchScore == topScore }
        guard let winner = topCandidates.max(by: { $0.startDate < $1.startDate }) else { return nil }

        let tiedAtScoreAndDate = topCandidates.filter { $0.startDate == winner.startDate }
        guard tiedAtScoreAndDate.count == 1 else { return nil }

        return ModificationProposal(
            kind: .historicalProjection(
                projectedStartDate: lockedTimeline.startDate,
                targetMonthLabel: lockedTimeline.monthLabel
            ),
            streamID: winner.match.streamID,
            isExpense: winner.match.isExpense,
            itemName: winner.match.itemName,
            oldAmount: winner.match.currentAmount,
            newAmount: newAmount
        )
    }

    private struct FutureModificationInsert {
        let action: AssistantCommitAction
        let confirmation: String
    }

    private static func futureProjectionInstantiationMessage(
        itemName: String,
        monthLabel: String,
        amount: Double,
        currencySymbol: String
    ) -> String {
        "🔮 Future Projection Logged: Instantiated a new recurring \(itemName) entry for \(monthLabel) at \(currencySymbol)\(formatNumber(amount))! All upcoming runway metrics adjusted."
    }

    /// When a future-month update phrase finds no anchored match, instantiate an independent recurring stream for that month.
    private static func buildFutureScopedModificationInsert(
        text: String,
        lower: String,
        lockedTimeline: TimelineProjection,
        newAmount: Double,
        currencySymbol: String,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream]
    ) -> FutureModificationInsert? {
        let startDate = lockedTimeline.startDate
        let monthLabel = lockedTimeline.monthLabel

        if isRevenueSegment(lower), let source = matchRevenueSource(in: lower) {
            let cadence = profileCadenceForRevenueSource(source, in: revenueStreams)
            let action = AssistantCommitAction.revenue(
                amount: newAmount,
                source: source,
                cadence: cadence.cadence,
                frequency: cadence.frequency,
                startDate: startDate,
                sourcePhrase: text
            )
            return FutureModificationInsert(
                action: action,
                confirmation: futureProjectionInstantiationMessage(
                    itemName: source.localizedTitle,
                    monthLabel: monthLabel,
                    amount: newAmount,
                    currencySymbol: currencySymbol
                )
            )
        }

        if let subcategory = matchSubCategory(in: lower) {
            let cadence = profileCadenceForExpenseSubcategory(subcategory, in: expenseStreams)
            let action = AssistantCommitAction.expense(
                amount: newAmount,
                subcategory: subcategory,
                cadence: cadence.cadence,
                frequency: cadence.frequency,
                startDate: startDate,
                sourcePhrase: text
            )
            return FutureModificationInsert(
                action: action,
                confirmation: futureProjectionInstantiationMessage(
                    itemName: subcategory.localizedTitle,
                    monthLabel: monthLabel,
                    amount: newAmount,
                    currencySymbol: currencySymbol
                )
            )
        }

        return nil
    }

    // MARK: - Timeline Projection Engine

    private struct TimelineProjection {
        let startDate: Date
        let monthLabel: String
    }

    private static let monthTokenTable: [(month: Int, tokens: [String])] = [
        (1, ["january", "jan", "enero", "janeiro"]),
        (2, ["february", "feb", "febrero", "fevereiro"]),
        (3, ["march", "mar", "marzo", "marco"]),
        (4, ["april", "apr", "abril"]),
        (5, ["may", "mayo", "maio"]),
        (6, ["june", "jun", "junio", "junho"]),
        (7, ["july", "jul", "julio", "julho"]),
        (8, ["august", "aug", "agosto"]),
        (9, ["september", "sep", "sept", "septiembre", "setembro"]),
        (10, ["october", "oct", "octubre", "outubro"]),
        (11, ["november", "nov", "noviembre", "novembro"]),
        (12, ["december", "dec", "diciembre", "dezembro"]),
    ]

    private static let nextMonthTemporalPhrases = [
        "for next month",
        "in next month",
        "on next month",
        "starting in next month",
        "starting next month",
        "next month",
        "proximo mes",
        "próximo mes",
        "el proximo mes",
        "para el proximo mes",
        "para o proximo mes",
        "proximo mês",
        "próximo mês",
        "mes que vem",
    ]

    private static func parseTimelineProjection(from text: String, referenceDate: Date = Date()) -> TimelineProjection? {
        let lower = normalizeSpokenQuery(text)
        let calendar = Calendar.current

        for phrase in nextMonthTemporalPhrases where containsTemporalPhrase(lower, phrase) {
            return projectionForMonthOffset(1, from: referenceDate, calendar: calendar)
        }

        var bestMatch: (month: Int, insistNextOccurrence: Bool, tokenLength: Int, position: Int)?

        for entry in monthTokenTable {
            let sortedTokens = entry.tokens.sorted { $0.count > $1.count }
            for token in sortedTokens {
                guard containsMonthToken(token, in: lower) else { continue }

                let insistNextOccurrence = containsTemporalPhrase(lower, "next \(token)")
                let hasExplicitQualifier = [
                    "on \(token)",
                    "in \(token)",
                    "for \(token)",
                    "starting in \(token)",
                    "starting \(token)",
                    "en \(token)",
                    "em \(token)",
                    "para \(token)",
                ].contains { containsTemporalPhrase(lower, $0) }

                // Avoid treating the modal verb "may" as the month of May unless clearly qualified.
                if entry.month == 5, !insistNextOccurrence, !hasExplicitQualifier {
                    continue
                }

                guard
                    let tokenRange = rangeOfMonthToken(token, in: lower),
                    hasExplicitQualifier || insistNextOccurrence || entry.month != 5
                else { continue }

                let position = lower.distance(from: lower.startIndex, to: tokenRange.lowerBound)
                let candidate = (
                    month: entry.month,
                    insistNextOccurrence: insistNextOccurrence,
                    tokenLength: token.count,
                    position: position
                )

                if let current = bestMatch {
                    let candidateScore = (candidate.insistNextOccurrence ? 10_000 : 0)
                        + candidate.tokenLength * 100
                        - candidate.position
                    let currentScore = (current.insistNextOccurrence ? 10_000 : 0)
                        + current.tokenLength * 100
                        - current.position
                    if candidateScore > currentScore {
                        bestMatch = candidate
                    }
                } else {
                    bestMatch = candidate
                }
            }
        }

        guard let match = bestMatch,
              let startDate = resolveMonthStart(
                  month: match.month,
                  referenceDate: referenceDate,
                  insistNextOccurrence: match.insistNextOccurrence,
                  calendar: calendar
              )
        else { return nil }

        return TimelineProjection(
            startDate: startDate,
            monthLabel: displayMonthName(for: startDate, calendar: calendar)
        )
    }

    private static func rangeOfMonthToken(_ token: String, in lower: String) -> Range<String.Index>? {
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: token) + #"\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return lower.range(of: token)
        }
        let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
        guard let match = regex.firstMatch(in: lower, range: range),
              let swiftRange = Range(match.range, in: lower)
        else { return nil }
        return swiftRange
    }

    private static func monthStart(for date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    static func futureMonthLabel(for startDate: Date, referenceDate: Date = Date()) -> String? {
        let calendar = Calendar.current
        guard isFutureCalendarMonth(startDate, referenceDate: referenceDate, calendar: calendar) else {
            return nil
        }
        return displayMonthName(for: startDate, calendar: calendar)
    }

    private static func resolveTransactionStartDate(
        from sourcePhrase: String,
        messageTimeline: TimelineProjection? = nil,
        referenceDate: Date = Date()
    ) -> Date {
        parseTimelineProjection(from: sourcePhrase, referenceDate: referenceDate)?.startDate
            ?? messageTimeline?.startDate
            ?? Date()
    }

    private static func containsTemporalPhrase(_ text: String, _ phrase: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        guard let regex = try? NSRegularExpression(pattern: "\\b\(escaped)\\b") else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    private static func projectionForMonthOffset(
        _ offset: Int,
        from referenceDate: Date,
        calendar: Calendar
    ) -> TimelineProjection? {
        guard
            let targetMonth = calendar.date(byAdding: .month, value: offset, to: referenceDate),
            let startDate = calendar.date(from: calendar.dateComponents([.year, .month], from: targetMonth))
        else { return nil }

        return TimelineProjection(
            startDate: startDate,
            monthLabel: displayMonthName(for: startDate, calendar: calendar)
        )
    }

    private static func firstDayOfMonth(
        month: Int,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
        resolveMonthStart(
            month: month,
            referenceDate: referenceDate,
            insistNextOccurrence: false,
            calendar: calendar
        )
    }

    private static func resolveMonthStart(
        month: Int,
        referenceDate: Date,
        insistNextOccurrence: Bool,
        calendar: Calendar
    ) -> Date? {
        let referenceComponents = calendar.dateComponents([.year, .month], from: referenceDate)
        guard let currentMonth = referenceComponents.month, let currentYear = referenceComponents.year else {
            return nil
        }

        var year = currentYear
        if insistNextOccurrence {
            if month <= currentMonth {
                year += 1
            }
        } else if month < currentMonth {
            year += 1
        }

        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        components.hour = 0
        components.minute = 0
        components.second = 0
        return calendar.date(from: components)
    }

    private static func isFutureCalendarMonth(
        _ targetStart: Date,
        referenceDate: Date,
        calendar: Calendar
    ) -> Bool {
        guard
            let referenceMonthStart = calendar.date(
                from: calendar.dateComponents([.year, .month], from: referenceDate)
            ),
            let targetMonthStart = calendar.date(
                from: calendar.dateComponents([.year, .month], from: targetStart)
            )
        else { return false }

        return targetMonthStart > referenceMonthStart
    }

    private static func displayMonthName(for date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale.current
        formatter.dateFormat = "MMMM"
        return formatter.string(from: date)
    }

    static func parseUserMessage(
        _ text: String,
        currencySymbol: String,
        offTopicTurnCount: Int,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        userSettings: UserProfileSettings,
        selectedMonth: Date,
        responseLanguage: AssistantConversationLanguage? = nil
    ) -> AssistantBatchResult {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = normalizeSpokenQuery(clean)
        let language = responseLanguage ?? AssistantConversationLanguage.detect(from: clean)

        // Order of Operations — Step 1: lock destination month before any category, cadence, or mutate rules.
        let lockedTimeline = parseTimelineProjection(from: clean)

        let intent = classifyIntent(lower)

        switch intent {
        case .inquiryBreakdown:
            var result = AssistantBatchResult()
            result.pendingSecureQuery = .streamBreakdown(queryText: clean)
            result.responseLanguage = language
            return result

        case .runwayHealth:
            var result = AssistantBatchResult()
            result.pendingSecureQuery = .runway(queryText: clean)
            result.responseLanguage = language
            return result

        case .categoryStatus:
            var result = AssistantBatchResult()
            result.pendingSecureQuery = .categoryStatus(queryText: clean)
            result.responseLanguage = language
            return result

        case .logger:
            var result = processLoggerMessage(
                clean: clean,
                lower: lower,
                lockedTimeline: lockedTimeline,
                currencySymbol: currencySymbol,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams,
                selectedMonth: selectedMonth,
                language: language
            )
            result.responseLanguage = language
            return result

        case .offTopic:
            var result = AssistantBatchResult()
            if offTopicTurnCount >= 2 {
                result.offTopicKind = .guardrail
            } else {
                result.offTopicKind = .softRedirect
            }
            result.responseLanguage = language
            return result
        }
    }

    /// Step 2+ — run category matching, mutate search, and cadence defaults against the locked timeline.
    private static func processLoggerMessage(
        clean: String,
        lower: String,
        lockedTimeline: TimelineProjection?,
        currencySymbol: String,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        selectedMonth: Date,
        language: AssistantConversationLanguage
    ) -> AssistantBatchResult {
        if let proposal = detectModificationProposal(
            text: clean,
            lower: lower,
            expenseStreams: expenseStreams,
            revenueStreams: revenueStreams,
            selectedMonth: selectedMonth,
            explicitTimeline: lockedTimeline
        ) {
            var result = AssistantBatchResult()
            result.modificationProposal = proposal
            result.followUpQuestion = modificationProposalMessage(
                itemName: proposal.itemName,
                oldAmount: proposal.oldAmount,
                newAmount: proposal.newAmount,
                currencySymbol: currencySymbol,
                targetMonthLabel: lockedTimeline?.monthLabel
            )
            return result
        }

        if let lockedTimeline,
           isModificationIntent(lower),
           let updateAmount = extractModificationTargetAmount(from: lower),
           let historicalProposal = detectHistoricalProjectionProposal(
               text: clean,
               lower: lower,
               lockedTimeline: lockedTimeline,
               expenseStreams: expenseStreams,
               revenueStreams: revenueStreams,
               newAmount: updateAmount
           ) {
            var result = AssistantBatchResult()
            result.modificationProposal = historicalProposal
            if case .historicalProjection(_, let targetMonthLabel) = historicalProposal.kind {
                result.followUpQuestion = historicalProjectionProposalMessage(
                    itemName: historicalProposal.itemName,
                    oldAmount: historicalProposal.oldAmount,
                    newAmount: historicalProposal.newAmount,
                    currencySymbol: currencySymbol,
                    targetMonthLabel: targetMonthLabel
                )
            }
            return result
        }

        if let lockedTimeline,
           isModificationIntent(lower),
           let updateAmount = extractModificationTargetAmount(from: lower),
           let futureInsert = buildFutureScopedModificationInsert(
               text: clean,
               lower: lower,
               lockedTimeline: lockedTimeline,
               newAmount: updateAmount,
               currencySymbol: currencySymbol,
               expenseStreams: expenseStreams,
               revenueStreams: revenueStreams
           ) {
            var result = AssistantBatchResult()
            result.commits = [futureInsert.action]
            result.confirmations = [futureInsert.confirmation]
            return result
        }

        let segments = splitBatchEntries(from: clean)
        var result = AssistantBatchResult()

        for (index, segment) in segments.enumerated() {
            let entryLabel = "Entry \(index + 1): \"\(segment)\""
            switch parseTransactionSegment(
                segment,
                currencySymbol: currencySymbol,
                messageTimeline: lockedTimeline,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams
            ) {
            case .commit(let action):
                result.commits.append(action)
                result.confirmations.append(confirmation(for: action, currencySymbol: currencySymbol, language: language))

            case .needsCadence(let partial, let label):
                let amount = partialAmount(from: partial)
                if segments.count == 1 {
                    result.followUpQuestion = cadenceClarificationMessage(
                        amount: amount,
                        currencySymbol: currencySymbol,
                        language: language
                    )
                    result.followUpContext = .awaitingCadence(partial: partial)
                } else {
                    result.pendingEntries.append(
                        PendingEntry(
                            sourcePhrase: segment,
                            labelHint: label,
                            partial: partial,
                            amount: amount,
                            missingKind: .cadence
                        )
                    )
                }

            case .needsAmount:
                result.pendingEntries.append(
                    PendingEntry(
                        sourcePhrase: segment,
                        labelHint: "entry",
                        missingKind: .amount
                    )
                )
                result.warnings.append("\(entryLabel) — missing amount.")

            case .needsRevenueSource(let amount, let cadence, let frequency, _):
                if segments.count == 1 {
                    result.followUpQuestion = revenueSourceClarificationMessage(
                        amount: amount,
                        currencySymbol: currencySymbol,
                        language: language
                    )
                    result.followUpContext = .awaitingRevenueSource(
                        amount: amount,
                        cadence: cadence,
                        frequency: frequency,
                        sourcePhrase: segment
                    )
                } else {
                    result.pendingEntries.append(
                        PendingEntry(
                            sourcePhrase: segment,
                            labelHint: "income",
                            partial: .revenue(amount: amount, source: nil, sourcePhrase: segment),
                            amount: amount,
                            cadence: cadence,
                            frequency: frequency,
                            missingKind: .revenueSource
                        )
                    )
                    result.warnings.append("\(entryLabel) — missing income source type.")
                }

            case .needsExpenseSubcategory(let category, let amount, let cadence, let frequency):
                let options = category.subCategories.map(\.localizedTitle).joined(separator: ", ")
                if segments.count == 1 {
                    result.followUpQuestion = expenseSubcategoryClarificationMessage(
                        categoryTitle: category.localizedTitle,
                        options: options,
                        language: language
                    )
                    result.followUpContext = .awaitingExpenseSubcategory(
                        category: category,
                        amount: amount,
                        cadence: cadence,
                        frequency: frequency,
                        sourcePhrase: segment
                    )
                } else {
                    result.pendingEntries.append(
                        PendingEntry(
                            sourcePhrase: segment,
                            labelHint: category.localizedTitle,
                            expenseCategory: category,
                            amount: amount,
                            cadence: cadence,
                            frequency: frequency,
                            missingKind: .expenseSubcategory
                        )
                    )
                    result.warnings.append("\(entryLabel) — missing expense subcategory for \(category.localizedTitle).")
                }

            case .unrecognized:
                let segmentAmount = extractAmount(from: segment.lowercased())
                result.pendingEntries.append(
                    PendingEntry(
                        sourcePhrase: segment,
                        labelHint: "entry",
                        amount: segmentAmount,
                        missingKind: .unrecognized
                    )
                )
                if segments.count == 1, let segmentAmount {
                    result.followUpQuestion = categoryClarificationMessage(
                        amount: segmentAmount,
                        description: segment,
                        currencySymbol: currencySymbol,
                        language: language
                    )
                } else {
                    result.warnings.append("\(entryLabel) — could not identify a budget entry.")
                }
            }
        }

        return result
    }

    static func partialAmount(from partial: AssistantPartialEntry) -> Double {
        switch partial {
        case .expense(let amount, _, _): amount
        case .revenue(let amount, _, _): amount
        }
    }

    static func evaluatePendingEntry(
        _ entry: PendingEntry,
        currencySymbol: String,
        expenseStreams: [ExpenseStream] = [],
        revenueStreams: [RevenueStream] = []
    ) -> (commit: AssistantCommitAction?, updated: PendingEntry?) {
        let preparedPhrase = preparedPhrase(for: entry)
        var normalizedEntry = entry
        normalizedEntry.sourcePhrase = preparedPhrase
        let lockedTimeline = parseTimelineProjection(from: preparedPhrase)
            ?? parseTimelineProjection(from: entry.originalSourcePhrase)

        switch parseTransactionSegment(
            preparedPhrase,
            currencySymbol: currencySymbol,
            messageTimeline: lockedTimeline,
            expenseStreams: expenseStreams,
            revenueStreams: revenueStreams
        ) {
        case .commit(let action):
            return (finalizeExpenseCommitAction(action, originalPhrase: entry.originalSourcePhrase), nil)

        case .needsCadence(let partial, let label):
            var updated = normalizedEntry
            updated.partial = partial
            updated.labelHint = label
            updated.amount = partialAmount(from: partial)
            updated.missingKind = .cadence
            return (nil, updated)

        case .needsAmount:
            var updated = normalizedEntry
            updated.missingKind = .amount
            return (nil, updated)

        case .needsRevenueSource(let amount, let cadence, let frequency, let sourcePhrase):
            var updated = normalizedEntry
            updated.sourcePhrase = sourcePhrase
            updated.amount = amount
            updated.cadence = cadence
            updated.frequency = frequency
            updated.missingKind = .revenueSource
            return (nil, updated)

        case .needsExpenseSubcategory(let category, let amount, let cadence, let frequency):
            var updated = normalizedEntry
            updated.expenseCategory = category
            updated.amount = amount
            updated.cadence = cadence
            updated.frequency = frequency
            updated.labelHint = category.localizedTitle
            updated.missingKind = .expenseSubcategory
            return (nil, updated)

        case .unrecognized:
            if let amount = entry.amount ?? extractAmount(from: entry.originalSourcePhrase.lowercased()) {
                let lockedTimeline = parseTimelineProjection(from: entry.originalSourcePhrase)
                let isUpdatePhrase = isModificationIntent(normalizeSpokenQuery(entry.originalSourcePhrase))
                let parsedCadence = parseCadence(from: entry.originalSourcePhrase.lowercased())
                let startDate = resolveTransactionStartDate(
                    from: entry.originalSourcePhrase,
                    messageTimeline: lockedTimeline
                )
                switch customMiscFallbackResult(
                    amount: amount,
                    segment: entry.originalSourcePhrase,
                    parsedCadence: parsedCadence,
                    messageTimeline: lockedTimeline,
                    isUpdatePhrase: isUpdatePhrase,
                    expenseStreams: expenseStreams,
                    revenueStreams: revenueStreams,
                    startDate: startDate
                ) {
                case .commit(let action):
                    return (finalizeExpenseCommitAction(action, originalPhrase: entry.originalSourcePhrase), nil)
                case .needsCadence(let partial, let label):
                    var updated = normalizedEntry
                    updated.partial = partial
                    updated.labelHint = label
                    updated.amount = amount
                    updated.missingKind = .cadence
                    return (nil, updated)
                case .needsAmount, .needsRevenueSource, .needsExpenseSubcategory, .unrecognized:
                    break
                }
            }
            var updated = normalizedEntry
            updated.missingKind = .unrecognized
            return (nil, updated)
        }
    }

    static func preparedPhrase(for entry: PendingEntry) -> String {
        var phrase = entry.sourcePhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = phrase.lowercased()
        let cadenceInfo = parseCadence(from: lower)

        if !cadenceInfo.isExplicit, let cadence = entry.cadence {
            if cadence == .oneTime {
                phrase += " one time"
            } else if let frequency = entry.frequency {
                phrase += " \(frequency.localizedTitle.lowercased()) recurring"
            } else {
                phrase += " monthly recurring"
            }
        }

        if let source = entry.revenueSource {
            let sourceLabel = source.localizedTitle.lowercased()
            if !phrase.lowercased().contains(sourceLabel) {
                phrase += " \(sourceLabel)"
            }
        }

        if let amount = entry.amount, extractAmount(from: phrase.lowercased()) == nil {
            phrase = "\(amount) \(phrase)"
        }

        return phrase.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func mergeResolutionText(_ text: String, into entry: PendingEntry) -> PendingEntry {
        var updated = entry
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return updated }

        if !updated.sourcePhrase.localizedCaseInsensitiveContains(trimmed) {
            updated.sourcePhrase = "\(updated.sourcePhrase) \(trimmed)"
        }

        let lower = trimmed.lowercased()
        if entry.missingKind == .cadence {
            let resolved = resolveCadenceForFollowUp(from: trimmed)
            updated.cadence = resolved.cadence
            updated.frequency = resolved.frequency
        } else {
            let cadenceInfo = parseCadence(from: lower)
            if cadenceInfo.isExplicit {
                updated.cadence = cadenceInfo.cadence
                updated.frequency = cadenceInfo.frequency
            }
        }

        if let amount = extractAmount(from: lower) {
            updated.amount = amount
            switch updated.partial {
            case .expense(_, let subcategory, let phrase):
                updated.partial = .expense(amount: amount, subcategory: subcategory, sourcePhrase: phrase)
            case .revenue(_, let source, let phrase):
                updated.partial = .revenue(amount: amount, source: source, sourcePhrase: phrase)
            case .none:
                break
            }
        }

        if let source = matchRevenueSource(in: lower) {
            updated.revenueSource = source
        }

        if let subcategory = matchSubCategory(in: lower) {
            updated.partial = .expense(
                amount: updated.amount ?? extractAmount(from: updated.sourcePhrase.lowercased()) ?? 0,
                subcategory: subcategory,
                sourcePhrase: updated.sourcePhrase
            )
            updated.missingKind = .cadence
        } else if let category = matchExpenseCategory(in: lower) {
            updated.expenseCategory = category
        }

        return updated
    }

    static func matchPendingEntryIndex(for segment: String, in cache: [PendingEntry]) -> Int? {
        let lower = segment.lowercased()
        var bestIndex: Int?
        var bestScore = 0

        for (index, entry) in cache.enumerated() {
            var score = 0
            let phrase = entry.sourcePhrase.lowercased()
            let hint = entry.labelHint.lowercased()

            if phrase.contains(lower) || lower.contains(phrase) {
                score += 12
            }
            if lower.contains(hint) || hint.contains(lower) {
                score += 10
            }

            for token in lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                let word = String(token)
                guard word.count > 2 else { continue }
                if phrase.contains(word) || hint.contains(word) {
                    score += 6
                }
            }

            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }

        return bestScore >= 6 ? bestIndex : nil
    }

    static func resolvePendingTransactionCache(
        _ text: String,
        cache: [PendingEntry],
        currencySymbol: String,
        expenseStreams: [ExpenseStream] = [],
        revenueStreams: [RevenueStream] = [],
        language: AssistantConversationLanguage = .english
    ) -> (result: AssistantBatchResult, remaining: [PendingEntry]) {
        var result = AssistantBatchResult()
        result.responseLanguage = language
        var workingCache = cache

        let responseSegments = splitBatchEntries(from: text)
        let segments = responseSegments.isEmpty ? [text] : responseSegments

        for segment in segments {
            if let matchIndex = matchPendingEntryIndex(for: segment, in: workingCache) {
                workingCache[matchIndex] = mergeResolutionText(segment, into: workingCache[matchIndex])
            } else if workingCache.count == 1 {
                workingCache[0] = mergeResolutionText(segment, into: workingCache[0])
            } else {
                for index in workingCache.indices {
                    workingCache[index] = mergeResolutionText(segment, into: workingCache[index])
                }
            }
        }

        var unresolved: [PendingEntry] = []

        for entry in workingCache {
            let evaluation = evaluatePendingEntry(
                entry,
                currencySymbol: currencySymbol,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams
            )
            if let action = evaluation.commit {
                result.commits.append(action)
                result.confirmations.append(confirmation(for: action, currencySymbol: currencySymbol, language: language))
            } else if let updated = evaluation.updated {
                unresolved.append(updated)
            }
        }

        return (result, unresolved)
    }

    static func resolveFollowUp(
        _ text: String,
        context: AIFollowUpContext,
        currencySymbol: String,
        language: AssistantConversationLanguage = .english
    ) -> AssistantBatchResult {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result = AssistantBatchResult()
        result.responseLanguage = language

        switch context {
        case .none:
            break

        case .awaitingCadence(let partial):
            let cadenceInfo = resolveCadenceForFollowUp(from: lower)

            switch partial {
            case .expense(let amount, let subcategory, let sourcePhrase):
                guard let subcategory else {
                    result.warnings.append("Entry still missing expense subcategory.")
                    return result
                }
                let action = finalizeExpenseCommitAction(
                    .expense(
                        amount: amount,
                        subcategory: subcategory,
                        cadence: cadenceInfo.cadence,
                        frequency: cadenceInfo.frequency,
                        startDate: resolveTransactionStartDate(from: sourcePhrase),
                        sourcePhrase: sourcePhrase
                    ),
                    originalPhrase: sourcePhrase
                )
                result.commits = [action]
                result.confirmations = [confirmation(for: action, currencySymbol: currencySymbol, language: language)]
                result.followUpContext = .none

            case .revenue(let amount, let source, let sourcePhrase):
                guard let source else {
                    result.followUpQuestion = revenueSourceClarificationMessage(
                        amount: amount,
                        currencySymbol: currencySymbol,
                        language: language
                    )
                    result.followUpContext = .awaitingRevenueSource(
                        amount: amount,
                        cadence: cadenceInfo.cadence,
                        frequency: cadenceInfo.frequency,
                        sourcePhrase: sourcePhrase
                    )
                    return result
                }
                let action = AssistantCommitAction.revenue(
                    amount: amount,
                    source: source,
                    cadence: cadenceInfo.cadence,
                    frequency: cadenceInfo.frequency,
                    startDate: resolveTransactionStartDate(from: sourcePhrase),
                    sourcePhrase: sourcePhrase
                )
                result.commits = [action]
                result.confirmations = [confirmation(for: action, currencySymbol: currencySymbol, language: language)]
                result.followUpContext = .none
            }

        case .awaitingRevenueSource(let amount, let cadence, let frequency, let sourcePhrase):
            guard let source = matchRevenueSource(in: lower) else {
                result.followUpQuestion = revenueSourceFollowUpMessage(language: language)
                result.followUpContext = context
                return result
            }
            let action = AssistantCommitAction.revenue(
                amount: amount,
                source: source,
                cadence: cadence,
                frequency: frequency,
                startDate: resolveTransactionStartDate(from: sourcePhrase),
                sourcePhrase: sourcePhrase
            )
            result.commits = [action]
            result.confirmations = [confirmation(for: action, currencySymbol: currencySymbol, language: language)]
            result.followUpContext = .none

        case .awaitingExpenseSubcategory(let category, let amount, let cadence, let frequency, let sourcePhrase):
            let subcategory = matchSubCategory(in: lower) ?? category.defaultSubCategory
            let action = finalizeExpenseCommitAction(
                .expense(
                    amount: amount,
                    subcategory: subcategory,
                    cadence: cadence,
                    frequency: frequency,
                    startDate: resolveTransactionStartDate(from: sourcePhrase),
                    sourcePhrase: sourcePhrase
                ),
                originalPhrase: sourcePhrase
            )
            result.commits = [action]
            result.confirmations = [confirmation(for: action, currencySymbol: currencySymbol, language: language)]
            result.followUpContext = .none
        }

        if !result.commits.isEmpty {
            result.followUpContext = .none
        }

        return result
    }

    // MARK: - Segment Parsing

    private enum SegmentParseResult {
        case commit(AssistantCommitAction)
        case needsCadence(partial: AssistantPartialEntry, label: String)
        case needsAmount
        case needsRevenueSource(
            amount: Double,
            cadence: CashCadence,
            frequency: RecurrenceFrequency,
            sourcePhrase: String
        )
        case needsExpenseSubcategory(
            category: ExpenseCategory,
            amount: Double,
            cadence: CashCadence,
            frequency: RecurrenceFrequency
        )
        case unrecognized
    }

    private static func parseTransactionSegment(
        _ segment: String,
        currencySymbol: String,
        messageTimeline: TimelineProjection? = nil,
        expenseStreams: [ExpenseStream] = [],
        revenueStreams: [RevenueStream] = []
    ) -> SegmentParseResult {
        let lower = normalizeSpokenQuery(segment)
        guard let amount = extractAmount(from: lower) else {
            return .needsAmount
        }

        let parsedCadence = parseCadence(from: lower)
        let isRevenue = isRevenueSegment(lower)
        let isUpdatePhrase = isModificationIntent(normalizeSpokenQuery(segment))
        let startDate = resolveTransactionStartDate(
            from: segment,
            messageTimeline: messageTimeline
        )

        if isRevenue {
            if let source = matchRevenueSource(in: lower) {
                let effectiveCadence = resolveTimelineAwareCadence(
                    subcategory: nil,
                    source: source,
                    parsed: parsedCadence,
                    lockedTimeline: messageTimeline,
                    isUpdatePhrase: isUpdatePhrase,
                    expenseStreams: expenseStreams,
                    revenueStreams: revenueStreams
                )
                if requiresRevenueCadencePrompt(
                    source: source,
                    text: lower,
                    cadenceInfo: effectiveCadence,
                    lockedTimeline: messageTimeline
                ) {
                    return .needsCadence(
                        partial: .revenue(amount: amount, source: source, sourcePhrase: segment),
                        label: source.localizedTitle
                    )
                }
                return .commit(.revenue(
                    amount: amount,
                    source: source,
                    cadence: effectiveCadence.cadence,
                    frequency: effectiveCadence.frequency,
                    startDate: startDate,
                    sourcePhrase: segment
                ))
            }

            if qualifiesForMasterIncomeFallback(lower) || matchesInflowVerbWithAmount(lower) {
                return .commit(.revenue(
                    amount: amount,
                    source: .misc,
                    cadence: .oneTime,
                    frequency: .monthly,
                    startDate: startDate,
                    sourcePhrase: segment
                ))
            }

            if requiresRevenueCadencePrompt(
                source: nil,
                text: lower,
                cadenceInfo: parsedCadence,
                lockedTimeline: messageTimeline
            ) {
                return .needsCadence(
                    partial: .revenue(amount: amount, source: nil, sourcePhrase: segment),
                    label: "income"
                )
            }

            return .needsRevenueSource(
                amount: amount,
                cadence: parsedCadence.cadence,
                frequency: parsedCadence.frequency,
                sourcePhrase: segment
            )
        }

        if let subcategory = matchSubCategory(in: lower) {
            let effectiveCadence = resolveTimelineAwareCadence(
                subcategory: subcategory,
                source: nil,
                parsed: parsedCadence,
                lockedTimeline: messageTimeline,
                isUpdatePhrase: isUpdatePhrase,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams
            )
            if requiresExpenseCadencePrompt(
                subcategory: subcategory,
                text: lower,
                cadenceInfo: effectiveCadence,
                lockedTimeline: messageTimeline,
                isUpdatePhrase: isUpdatePhrase
            ) {
                return .needsCadence(
                    partial: .expense(amount: amount, subcategory: subcategory, sourcePhrase: segment),
                    label: subcategory.localizedTitle
                )
            }
            return .commit(finalizeExpenseCommitAction(
                .expense(
                    amount: amount,
                    subcategory: subcategory,
                    cadence: effectiveCadence.cadence,
                    frequency: effectiveCadence.frequency,
                    startDate: startDate,
                    sourcePhrase: segment
                ),
                originalPhrase: segment
            ))
        }

        if let category = matchExpenseCategory(in: lower) {
            return .needsExpenseSubcategory(
                category: category,
                amount: amount,
                cadence: parsedCadence.cadence,
                frequency: parsedCadence.frequency
            )
        }

        return customMiscFallbackResult(
            amount: amount,
            segment: segment,
            parsedCadence: parsedCadence,
            messageTimeline: messageTimeline,
            isUpdatePhrase: isUpdatePhrase,
            expenseStreams: expenseStreams,
            revenueStreams: revenueStreams,
            startDate: startDate
        )
    }

    private static func customMiscFallbackResult(
        amount: Double,
        segment: String,
        parsedCadence: CadenceInfo,
        messageTimeline: TimelineProjection?,
        isUpdatePhrase: Bool,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        startDate: Date
    ) -> SegmentParseResult {
        let subcategory = ExpenseSubCategory.customMisc
        let effectiveCadence = resolveTimelineAwareCadence(
            subcategory: subcategory,
            source: nil,
            parsed: parsedCadence,
            lockedTimeline: messageTimeline,
            isUpdatePhrase: isUpdatePhrase,
            expenseStreams: expenseStreams,
            revenueStreams: revenueStreams
        )
        if requiresExpenseCadencePrompt(
            subcategory: subcategory,
            text: segment.lowercased(),
            cadenceInfo: effectiveCadence,
            lockedTimeline: messageTimeline,
            isUpdatePhrase: isUpdatePhrase
        ) {
            return .needsCadence(
                partial: .expense(amount: amount, subcategory: subcategory, sourcePhrase: segment),
                label: subcategory.localizedTitle
            )
        }
        return .commit(finalizeExpenseCommitAction(
            .expense(
                amount: amount,
                subcategory: subcategory,
                cadence: effectiveCadence.cadence,
                frequency: effectiveCadence.frequency,
                startDate: startDate,
                sourcePhrase: segment
            ),
            originalPhrase: segment
        ))
    }

    // MARK: - Enum Matching

    static func matchSubCategory(in text: String) -> ExpenseSubCategory? {
        let lower = normalizeSpokenQuery(text)
        var bestMatch: ExpenseSubCategory?
        var bestLength = 0

        for (subcategory, aliases) in subCategoryAliases {
            let candidates = [subcategory.rawValue.lowercased()] + aliases
            for alias in candidates where lower.contains(alias) && alias.count > bestLength {
                bestMatch = subcategory
                bestLength = alias.count
            }
        }
        return bestMatch
    }

    /// Preserves the user's full spoken phrase in `aiSourcePhrase` when logging Custom misc expenses.
    static func aiSourcePhrase(
        for subcategory: ExpenseSubCategory,
        segmentPhrase: String,
        originalPhrase: String? = nil
    ) -> String {
        let segment = segmentPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard subcategory == .customMisc else { return segment }

        let original = (originalPhrase ?? segment).trimmingCharacters(in: .whitespacesAndNewlines)
        return original.isEmpty ? segment : original
    }

    static func finalizeExpenseCommitAction(
        _ action: AssistantCommitAction,
        originalPhrase: String? = nil
    ) -> AssistantCommitAction {
        switch action {
        case .expense(let amount, let subcategory, let cadence, let frequency, let startDate, let sourcePhrase):
            return .expense(
                amount: amount,
                subcategory: subcategory,
                cadence: cadence,
                frequency: frequency,
                startDate: startDate,
                sourcePhrase: aiSourcePhrase(
                    for: subcategory,
                    segmentPhrase: sourcePhrase,
                    originalPhrase: originalPhrase
                )
            )
        case .revenue:
            return action
        }
    }

    static func matchRevenueSource(in text: String) -> RevenueSourceType? {
        let lower = normalizeSpokenQuery(text)
        var bestMatch: RevenueSourceType?
        var bestLength = 0

        for (source, aliases) in revenueSourceAliases {
            let candidates = [source.rawValue.lowercased()] + aliases
            for alias in candidates where lower.contains(alias) && alias.count > bestLength {
                bestMatch = source
                bestLength = alias.count
            }
        }

        if bestMatch == nil,
           lower.contains("received") || lower.contains("earned") || lower.contains("income") || lower.contains("payout")
            || lower.contains("recibi") || lower.contains("recibí") || lower.contains("recebi")
            || lower.contains("gané") || lower.contains("gane") || lower.contains("ganhei")
        {
            return nil
        }
        return bestMatch
    }

    private static func matchExpenseCategory(in text: String) -> ExpenseCategory? {
        var bestMatch: ExpenseCategory?
        var bestLength = 0

        for category in ExpenseCategory.allCases {
            let candidates = [
                category.localizedTitle.lowercased(),
                category.rawValue.lowercased(),
            ] + (expenseCategoryAliases[category] ?? [])

            for alias in candidates where text.contains(alias) && alias.count > bestLength {
                bestMatch = category
                bestLength = alias.count
            }
        }

        return bestMatch
    }

    // MARK: - Cadence

    private static func profileCadenceForExpenseSubcategory(
        _ subcategory: ExpenseSubCategory,
        in streams: [ExpenseStream]
    ) -> CadenceInfo {
        if let profile = streams.first(where: {
            ExpenseSubCategory.resolve(stored: $0.subCategory, in: $0.mainCategory) == subcategory
        }) {
            return CadenceInfo(
                cadence: profile.cadence,
                frequency: profile.frequency,
                isExplicit: true
            )
        }
        return CadenceInfo(cadence: .recurring, frequency: .monthly, isExplicit: true)
    }

    private static func profileCadenceForRevenueSource(
        _ source: RevenueSourceType,
        in streams: [RevenueStream]
    ) -> CadenceInfo {
        if let profile = streams.first(where: { $0.sourceType == source }) {
            return CadenceInfo(
                cadence: profile.cadence,
                frequency: profile.frequency,
                isExplicit: true
            )
        }
        return CadenceInfo(cadence: .recurring, frequency: .monthly, isExplicit: true)
    }

    private static func resolveTimelineAwareCadence(
        subcategory: ExpenseSubCategory?,
        source: RevenueSourceType?,
        parsed: CadenceInfo,
        lockedTimeline: TimelineProjection?,
        isUpdatePhrase: Bool,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream]
    ) -> CadenceInfo {
        if parsed.isExplicit { return parsed }

        let timelineLocked = lockedTimeline != nil

        if let subcategory, timelineLocked || isUpdatePhrase {
            if cadenceRequiredExpenseSubcategories.contains(subcategory) {
                return profileCadenceForExpenseSubcategory(subcategory, in: expenseStreams)
            }
        }

        if let source, timelineLocked || isUpdatePhrase {
            return profileCadenceForRevenueSource(source, in: revenueStreams)
        }

        return parsed
    }

    private struct CadenceInfo {
        let cadence: CashCadence
        let frequency: RecurrenceFrequency
        let isExplicit: Bool
    }

    private static func parseCadence(from text: String) -> CadenceInfo {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalized = lower.trimmingCharacters(in: .punctuationCharacters)

        let oneTimeMarkers = [
            "one time", "one-time", "onetime", "once", "isolated", "single",
            "non-recurring", "non recurring", "1 time",
            "only this time", "just once", "is not",
            "una vez", "solo una vez", "única vez", "unica vez",
            "uma vez", "somente uma vez", "unica vez",
        ]
        let isOneTimeWord = normalized == "no"
            || normalized == "one"
            || normalized == "none"
            || normalized == "1"
        let isOneTime = isOneTimeWord || oneTimeMarkers.contains { lower.contains($0) }

        let isRecurring = !isOneTime && hasRecurrenceTimeline(in: lower)

        let explicitCadence = isOneTime || isRecurring

        let cadence: CashCadence = isRecurring ? .recurring : .oneTime

        let frequency: RecurrenceFrequency
        if lower.contains("biweekly") || lower.contains("bi-weekly")
            || lower.contains("quincenal") || lower.contains("quinzenal")
        {
            frequency = .biWeekly
        } else if lower.contains("weekly") || lower.contains("every week") || lower.contains("semanal") {
            frequency = .weekly
        } else if lower.contains("yearly") || lower.contains("annual") || lower.contains("every year")
            || lower.contains("anual")
        {
            frequency = .yearly
        } else if lower.contains("mensual") || lower.contains("mensal") || lower.contains("monthly")
            || lower.contains("every month") || lower.contains("cada mes") || lower.contains("todo mes")
        {
            frequency = .monthly
        } else {
            frequency = .monthly
        }

        return CadenceInfo(cadence: cadence, frequency: frequency, isExplicit: explicitCadence)
    }

    private static func hasRecurrenceTimeline(in text: String) -> Bool {
        let lower = text.lowercased()
        let markers = [
            "monthly", "weekly", "biweekly", "bi-weekly", "yearly", "annual",
            "every month", "every week", "every year",
            "recurring", "recurrent",
            "mensual", "mensal", "quincenal", "quinzenal", "semanal", "anual",
            "cada mes", "todo mes",
        ]
        return markers.contains { lower.contains($0) }
    }

    private static func resolveCadenceForFollowUp(from text: String) -> CadenceInfo {
        if hasRecurrenceTimeline(in: text) {
            let parsed = parseCadence(from: text)
            return CadenceInfo(
                cadence: .recurring,
                frequency: parsed.frequency,
                isExplicit: true
            )
        }
        return CadenceInfo(cadence: .oneTime, frequency: .monthly, isExplicit: true)
    }

    static func cadenceClarificationMessage(
        amount: Double,
        currencySymbol: String,
        language: AssistantConversationLanguage = .english
    ) -> String {
        let formattedAmount = "\(currencySymbol)\(formatNumber(amount))"
        switch language {
        case .spanish:
            return "¡He anotado tu entrada de \(formattedAmount)! 📝 ¿Cuál es la cadencia de recurrencia para esta transacción?"
        case .portuguese:
            return "Anotei seu lançamento de \(formattedAmount)! 📝 Qual é a cadência de recorrência para esta transação?"
        case .english:
            return "I've noted your \(formattedAmount) entry! 📝 What is the recurrence cadence for this transaction?"
        }
    }

    static func categoryClarificationMessage(
        amount: Double,
        description: String,
        currencySymbol: String,
        language: AssistantConversationLanguage = .english
    ) -> String {
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayDescription: String
        switch language {
        case .spanish:
            displayDescription = trimmedDescription.isEmpty ? "esta entrada" : trimmedDescription
        case .portuguese:
            displayDescription = trimmedDescription.isEmpty ? "este lançamento" : trimmedDescription
        case .english:
            displayDescription = trimmedDescription.isEmpty ? "this entry" : trimmedDescription
        }
        let formattedAmount = "\(currencySymbol)\(formatNumber(amount))"
        switch language {
        case .spanish:
            return "¡He anotado tu entrada de \(formattedAmount)! 📝 No pude identificar la categoría de presupuesto específica para '\(displayDescription)'—¿podrías decirme bajo qué tipo de gasto o subcategoría te gustaría registrar esto?"
        case .portuguese:
            return "Anotei seu lançamento de \(formattedAmount)! 📝 Não consegui identificar a categoria de orçamento específica para '\(displayDescription)'—você poderia me dizer em qual tipo de despesa ou subcategoria gostaria de registrar isso?"
        case .english:
            return "I've noted your \(formattedAmount) entry! 📝 I couldn't quite identify the specific budget category for '\(displayDescription)'—could you please tell me which expense type or subcategory you'd like to log this under?"
        }
    }

    static func revenueSourceClarificationMessage(
        amount: Double,
        currencySymbol: String,
        language: AssistantConversationLanguage
    ) -> String {
        let formattedAmount = "\(currencySymbol)\(formatNumber(amount))"
        switch language {
        case .spanish:
            return "¿El ingreso de \(formattedAmount) es salario, freelance, renta inmobiliaria, dividendos o misceláneo?"
        case .portuguese:
            return "A entrada de \(formattedAmount) é salário, freelance, aluguel imobiliário, dividendos ou diversos?"
        case .english:
            return "Is the \(formattedAmount) inflow salary, freelance, real estate rent, dividends, or miscellaneous?"
        }
    }

    static func revenueSourceFollowUpMessage(language: AssistantConversationLanguage) -> String {
        switch language {
        case .spanish:
            return "Por favor especifica la fuente de ingreso: salario, freelance, renta inmobiliaria, dividendos o misceláneo."
        case .portuguese:
            return "Por favor, especifique a fonte de renda: salário, freelance, aluguel imobiliário, dividendos ou diversos."
        case .english:
            return "Please specify the income source: salary, freelance, real estate rent, dividends, or miscellaneous."
        }
    }

    static func expenseSubcategoryClarificationMessage(
        categoryTitle: String,
        options: String,
        language: AssistantConversationLanguage
    ) -> String {
        switch language {
        case .spanish:
            return "¿Qué subcategoría de \(categoryTitle) encaja mejor: \(options)?"
        case .portuguese:
            return "Qual subcategoria de \(categoryTitle) se encaixa melhor: \(options)?"
        case .english:
            return "Which \(categoryTitle) subcategory fits best: \(options)?"
        }
    }

    static func entryExpiredMessage(for language: AssistantConversationLanguage) -> String {
        switch language {
        case .spanish:
            return "Tu entrada pendiente expiró por inactividad. Puedes empezar de nuevo cuando quieras."
        case .portuguese:
            return "Seu lançamento pendente expirou por inatividade. Você pode recomeçar quando quiser."
        case .english:
            return String(localized: "assistant.entry_expired")
        }
    }

    static func emptyInputFallbackMessage(for language: AssistantConversationLanguage) -> String {
        switch language {
        case .spanish:
            return "Incluye un monto y una categoría para registrar una entrada, o pide un desglose de flujos, revisar la pista de liquidez o consultar el estado de una categoría."
        case .portuguese:
            return "Inclua um valor e uma categoria para registrar um lançamento, ou peça um detalhamento de fluxos, verificar a pista de liquidez ou revisar o status de uma categoria."
        case .english:
            return "Please include an amount and category to log an entry, or ask to break down streams, check runway health, or review a category budget status."
        }
    }

    static func isFreshTransactionInterruption(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard extractAmount(from: lower) != nil else { return false }
        if isCadenceResolutionReply(lower) { return false }
        return containsNewTransactionIntent(lower)
    }

    private static func isCadenceResolutionReply(_ lower: String) -> Bool {
        if hasRecurrenceTimeline(in: lower) { return true }

        let normalized = lower.trimmingCharacters(in: .punctuationCharacters)
        let cadenceOnlyReplies = ["no", "none", "one", "1", "once"]
        if cadenceOnlyReplies.contains(normalized) { return true }

        let oneTimeMarkers = [
            "one time", "one-time", "just once", "only this time", "is not", "none",
            "una vez", "solo una vez", "unica vez", "uma vez", "somente uma vez",
        ]
        return oneTimeMarkers.contains { lower.contains($0) }
    }

    private static func containsNewTransactionIntent(_ lower: String) -> Bool {
        let transactionMarkers = [
            "spent", "spend", "paid", "pay ", "cost", "bought", "purchase",
            "got ", "earned", "made ", "received", "income", "expense",
            "for rent", "on gas", "on coffee", "log ", "add ",
            "gaste", "pague", "compre", "gane", "recibi", "consegui",
            "gastei", "paguei", "comprei", "recebi", "ganhei", "faturei",
        ]
        if transactionMarkers.contains(where: { lower.contains($0) }) { return true }
        if isRevenueSegment(lower) { return true }
        if matchSubCategory(in: lower) != nil { return true }
        if matchExpenseCategory(in: lower) != nil { return true }
        return lower.split(whereSeparator: { $0.isWhitespace }).count >= 4
    }

    private static func requiresExpenseCadencePrompt(
        subcategory: ExpenseSubCategory,
        text: String,
        cadenceInfo: CadenceInfo,
        lockedTimeline: TimelineProjection? = nil,
        isUpdatePhrase: Bool = false
    ) -> Bool {
        if cadenceInfo.isExplicit { return false }
        if oneTimeDefaultSubcategories.contains(subcategory) { return false }
        if lockedTimeline != nil || isUpdatePhrase,
           cadenceRequiredExpenseSubcategories.contains(subcategory) {
            return false
        }
        if cadenceRequiredExpenseSubcategories.contains(subcategory) { return true }
        return false
    }

    private static func requiresRevenueCadencePrompt(
        source: RevenueSourceType?,
        text: String,
        cadenceInfo: CadenceInfo,
        lockedTimeline: TimelineProjection? = nil
    ) -> Bool {
        if cadenceInfo.isExplicit { return false }
        if lockedTimeline != nil, source != nil { return false }
        if source == nil { return true }
        return true
    }

    // MARK: - Status Queries

    static func isStatusQuery(_ lower: String) -> Bool {
        if isInquiryBreakdownIntent(lower) || isRunwayHealthIntent(lower) {
            return false
        }
        if isAggregateExpenseTotalQuery(lower) || isMacroRevenueOverviewQuery(lower) {
            return true
        }
        if isFinancialDashboardQuery(lower) { return true }
        let markers = [
            "how am i doing", "how are we doing", "how much have i spent", "how much did i spend",
            "budget status", "on target", "over budget", "under budget", "out of my target",
            "spending on", "spent on", "doing on", "what's my expense", "whats my expense"
        ]
        return markers.contains { lower.contains($0) }
    }

    private static func isAggregateExpenseTotalQuery(_ lower: String) -> Bool {
        lower.contains("expense total") || lower.contains("expense totals")
            || lower.contains("total expenses") || lower.contains("spending total")
            || lower.contains("whats my expense") || lower.contains("what's my expense")
    }

    private static func isAggregateIncomeTotalQuery(_ lower: String) -> Bool {
        isMacroRevenueOverviewQuery(lower)
    }

    private static func isMacroRevenueOverviewQuery(_ lower: String) -> Bool {
        let globalInflowHooks = [
            "revenue total", "total revenue", "revenue status",
            "income status", "income total", "income totals",
            "income position", "income positions", "total income",
            "my revenue", "my income", "overall revenue", "overall income"
        ]
        return globalInflowHooks.contains { lower.contains($0) }
    }

    private static func mentionsSpecificRevenueSource(_ lower: String) -> Bool {
        RevenueSourceType.allCases.contains { source in
            let title = source.localizedTitle.lowercased()
            let raw = source.rawValue.lowercased()
            let aliases = revenueSourceAliases[source, default: []]
            return lower.contains(title) || lower.contains(raw)
                || aliases.contains { lower.contains($0) }
        }
    }

    private static func combinedRevenueTarget(for userSettings: UserProfileSettings) -> Double {
        RevenueSourceType.allCases.reduce(0) { partial, source in
            partial + userSettings.revenueBudgetTarget(for: source)
        }
    }

    private static func totalEarnedRevenue(
        from revenueStreams: [RevenueStream],
        queryMonth: Date
    ) -> Double {
        RevenueBreakdownMathEngine.sourceTotals(
            revenues: revenueStreams,
            selectedMonth: queryMonth
        ).reduce(0) { $0 + $1.amount }
    }

    static func resolveQueryMonth(from lower: String, referenceDate: Date) -> Date {
        let calendar = Calendar.current
        let referenceMonthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: referenceDate)
        ) ?? referenceDate

        if lower.contains("last month") {
            return calendar.date(byAdding: .month, value: -1, to: referenceMonthStart) ?? referenceMonthStart
        }

        for (token, monthNumber) in monthNameTokens {
            guard containsMonthToken(token, in: lower) else { continue }

            var components = calendar.dateComponents([.year], from: referenceDate)
            components.month = monthNumber
            components.day = 1
            components.hour = 12

            guard var candidate = calendar.date(from: components) else { continue }

            if candidate > referenceDate {
                components.year = (components.year ?? calendar.component(.year, from: referenceDate)) - 1
                candidate = calendar.date(from: components) ?? candidate
            }
            return candidate
        }

        return referenceMonthStart
    }

    private static func containsMonthToken(_ token: String, in lower: String) -> Bool {
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: token) + #"\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return lower.contains(token)
        }
        let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
        return regex.firstMatch(in: lower, range: range) != nil
    }

    private static func monthLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    static func isFinancialDashboardQuery(_ lower: String) -> Bool {
        guard financialInquiryMarkers.contains(where: { lower.contains($0) }) else { return false }
        return mentionsMasterFinancialCategory(lower)
    }

    private static func mentionsMasterFinancialCategory(_ lower: String) -> Bool {
        if ExpenseCategory.allCases.contains(where: { category in
            let title = category.localizedTitle.lowercased()
            let raw = category.rawValue.lowercased()
            return lower.contains(title) || lower.contains(raw)
                || category.subCategories.contains { sub in
                    subCategoryAliases[sub, default: []].contains { lower.contains($0) }
                        || lower.contains(sub.rawValue.lowercased())
                }
        }) {
            return true
        }

        return RevenueSourceType.allCases.contains { source in
            let title = source.localizedTitle.lowercased()
            let raw = source.rawValue.lowercased()
            let aliases = revenueSourceAliases[source, default: []]
            return lower.contains(title) || lower.contains(raw)
                || aliases.contains { lower.contains($0) }
        }
    }

    static func buildStatusReport(
        from lower: String,
        currencySymbol: String,
        expenseStreams: [ExpenseStream],
        revenueStreams: [RevenueStream],
        userSettings: UserProfileSettings,
        selectedMonth: Date
    ) -> String? {
        let queryMonth = resolveQueryMonth(from: lower, referenceDate: selectedMonth)
        let periodLabel = monthLabel(for: queryMonth)

        if isAggregateExpenseTotalQuery(lower) {
            return buildAggregateExpenseTotalReport(
                currencySymbol: currencySymbol,
                expenseStreams: expenseStreams,
                queryMonth: queryMonth,
                periodLabel: periodLabel
            )
        }

        if isMacroRevenueOverviewQuery(lower), !mentionsSpecificRevenueSource(lower) {
            return buildMacroRevenueStatusReport(
                currencySymbol: currencySymbol,
                revenueStreams: revenueStreams,
                userSettings: userSettings,
                queryMonth: queryMonth,
                periodLabel: periodLabel
            )
        }

        if let expenseMatch = matchedExpenseStatusTarget(in: lower) {
            return buildExpenseStatusReport(
                match: expenseMatch,
                currencySymbol: currencySymbol,
                expenseStreams: expenseStreams,
                userSettings: userSettings,
                queryMonth: queryMonth,
                periodLabel: periodLabel
            )
        }

        if let source = matchedRevenueSource(in: lower) {
            return buildRevenueStatusReport(
                source: source,
                currencySymbol: currencySymbol,
                revenueStreams: revenueStreams,
                userSettings: userSettings,
                queryMonth: queryMonth,
                periodLabel: periodLabel
            )
        }

        return nil
    }

    private static func matchedExpenseStatusTarget(in lower: String) -> ExpenseStatusMatch? {
        if let subcategory = matchSubCategory(in: lower) {
            return ExpenseStatusMatch(category: subcategory.parentCategory, subcategory: subcategory)
        }

        if let category = matchedMasterExpenseCategory(in: lower) {
            return ExpenseStatusMatch(category: category, subcategory: nil)
        }

        return nil
    }

    private static func matchedMasterExpenseCategory(in lower: String) -> ExpenseCategory? {
        matchExpenseCategory(in: lower)
    }

    private static func buildAggregateExpenseTotalReport(
        currencySymbol: String,
        expenseStreams: [ExpenseStream],
        queryMonth: Date,
        periodLabel: String
    ) -> String {
        let totals = ExpenseBreakdownMathEngine.categoryTotals(
            expenses: expenseStreams,
            scope: .thisMonth,
            selectedMonth: queryMonth
        )
        let grandTotal = totals.reduce(0) { $0 + $1.amount }
        return "For \(periodLabel), your total expenses are \(currencySymbol)\(formatNumber(grandTotal))."
    }

    private static func buildMacroRevenueStatusReport(
        currencySymbol: String,
        revenueStreams: [RevenueStream],
        userSettings: UserProfileSettings,
        queryMonth: Date,
        periodLabel: String
    ) -> String {
        let earned = totalEarnedRevenue(from: revenueStreams, queryMonth: queryMonth)
        let expectedTarget = combinedRevenueTarget(for: userSettings)

        guard expectedTarget > 0 else {
            return "For \(periodLabel), you have earned \(currencySymbol)\(formatNumber(earned)) in total revenue. No combined income target is set."
        }

        let ratio = earned / expectedTarget
        if ratio >= 0.8 {
            return "Your total revenue is on track for \(periodLabel). You have earned \(currencySymbol)\(formatNumber(earned)) out of your \(currencySymbol)\(formatNumber(expectedTarget)) expected target! ↑"
        }

        return "Your total revenue is under-performing for \(periodLabel). You have earned \(currencySymbol)\(formatNumber(earned)) out of your \(currencySymbol)\(formatNumber(expectedTarget)) expected target. ↓"
    }

    private static func matchedRevenueSource(in lower: String) -> RevenueSourceType? {
        RevenueSourceType.allCases.first { source in
            let title = source.localizedTitle.lowercased()
            let raw = source.rawValue.lowercased()
            let aliases = revenueSourceAliases[source, default: []]
            return lower.contains(title) || lower.contains(raw)
                || aliases.contains { lower.contains($0) }
        }
    }

    private static func buildExpenseStatusReport(
        match: ExpenseStatusMatch,
        currencySymbol: String,
        expenseStreams: [ExpenseStream],
        userSettings: UserProfileSettings,
        queryMonth: Date,
        periodLabel: String
    ) -> String {
        let category = match.category
        let totals = ExpenseBreakdownMathEngine.categoryTotals(
            expenses: expenseStreams,
            scope: .thisMonth,
            selectedMonth: queryMonth
        )
        let spent = totals.first(where: { $0.category == category })?.amount ?? 0
        let target = userSettings.budgetTarget(for: category)
        let categoryName = category.localizedTitle

        let scopePrefix: String
        if let subcategory = match.subcategory {
            scopePrefix = "For \(subcategory.localizedTitle) (under \(categoryName))"
        } else {
            scopePrefix = "For \(categoryName)"
        }

        guard target > 0 else {
            return "\(scopePrefix) in \(periodLabel), you have spent \(currencySymbol)\(formatNumber(spent)). No monthly target is set."
        }

        let ratio = spent / target
        let status: String
        if ratio <= 0.8 {
            status = "under budget"
        } else if ratio <= 1.1 {
            status = "on target"
        } else {
            status = "over budget"
        }

        return "\(scopePrefix), you have spent \(currencySymbol)\(formatNumber(spent)) out of your \(currencySymbol)\(formatNumber(target)) target for \(periodLabel). You are currently \(status)."
    }

    private static func buildRevenueStatusReport(
        source: RevenueSourceType,
        currencySymbol: String,
        revenueStreams: [RevenueStream],
        userSettings: UserProfileSettings,
        queryMonth: Date,
        periodLabel: String
    ) -> String {
        let totals = RevenueBreakdownMathEngine.sourceTotals(
            revenues: revenueStreams,
            selectedMonth: queryMonth
        )
        let earned = totals.first(where: { $0.source == source })?.amount ?? 0
        let target = userSettings.revenueBudgetTarget(for: source)
        let categoryName = source.localizedTitle

        guard target > 0 else {
            return "For \(categoryName) in \(periodLabel), you have earned \(currencySymbol)\(formatNumber(earned)). No monthly target is set."
        }

        let ratio = earned / target
        let status: String
        if ratio < 0.8 {
            status = "under target"
        } else if ratio <= 1.1 {
            status = "on target"
        } else {
            status = "over target"
        }

        return "For \(categoryName) in \(periodLabel), you have earned \(currencySymbol)\(formatNumber(earned)) out of your \(currencySymbol)\(formatNumber(target)) target. You are currently \(status)."
    }

    // MARK: - Helpers

    private static func isBudgetRelated(_ lower: String) -> Bool {
        isInquiryBreakdownIntent(lower)
            || isRunwayHealthIntent(lower)
            || isStatusQuery(lower)
            || isFinancialDashboardQuery(lower)
            || isMacroRevenueOverviewQuery(lower)
            || budgetKeywords.contains { lower.contains($0) }
            || containsLoggerDigits(lower)
            || matchesInflowVerbWithAmount(lower)
    }

    private static func matchesInflowVerbWithAmount(_ lower: String) -> Bool {
        guard extractAmount(from: lower) != nil else { return false }
        return inflowVerbPatterns.contains { pattern in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
                return false
            }
            let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
            return regex.firstMatch(in: lower, range: range) != nil
        }
    }

    private static func qualifiesForMasterIncomeFallback(_ lower: String) -> Bool {
        guard matchRevenueSource(in: lower) == nil else { return false }
        if matchesInflowVerbWithAmount(lower) { return true }
        return masterIncomeFallbackKeywords.contains { lower.contains($0) }
    }

    private static func isRevenueSegment(_ lower: String) -> Bool {
        if outflowVerbKeywords.contains(where: { lower.contains($0) }) {
            let hasStrongInflow = matchesInflowVerbWithAmount(lower)
                || masterIncomeFallbackKeywords.contains { lower.contains($0) }
            if !hasStrongInflow { return false }
        }

        if matchSubCategory(in: lower) != nil,
           !lower.contains("income") && !lower.contains("earned") && !lower.contains("received")
           && !lower.contains("ingreso") && !lower.contains("renda")
           && !matchesInflowVerbWithAmount(lower)
        {
            return false
        }

        if matchesInflowVerbWithAmount(lower) { return true }

        let revenueMarkers = [
            "got paid", "earned", "received money", "was given", "was paid", "collected",
            "received", "income", "inflow", "salary", "paycheck", "payout",
            "freelance", "dividend", "rent income", "deposit", "that i was owed", "i was owed",
            "gané", "gane", "recibí", "recibi", "conseguí", "consegui", "me pagaron",
            "recebi", "ganhei", "faturei", "me pagaram", "ingreso", "renda",
        ]
        if revenueMarkers.contains(where: { lower.contains($0) }) { return true }
        if matchRevenueSource(in: lower) != nil { return true }
        return false
    }

    private static func extractAmount(from text: String) -> Double? {
        let pattern = #"(?<!\d)(?:\$|€|£|¥)?\s*(\d+(?:\.\d+)?)(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let amountRange = Range(match.range(at: 1), in: text)
        else { return nil }
        return Double(text[amountRange])
    }

    private static func formatNumber(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.2f", value)
    }

    private static func confirmation(
        for action: AssistantCommitAction,
        currencySymbol: String,
        language: AssistantConversationLanguage = .english
    ) -> String {
        switch action {
        case .expense(let amount, let subcategory, let cadence, _, let startDate, _):
            let category = subcategory.parentCategory
            let cadenceLabel = cadence.localizedTitle.lowercased()
            var message: String
            switch language {
            case .spanish:
                message = "Registré \(currencySymbol)\(formatNumber(amount)) en \(category.localizedTitle) · \(subcategory.localizedTitle) (\(cadenceLabel))."
            case .portuguese:
                message = "Registrei \(currencySymbol)\(formatNumber(amount)) em \(category.localizedTitle) · \(subcategory.localizedTitle) (\(cadenceLabel))."
            case .english:
                message = "Logged \(currencySymbol)\(formatNumber(amount)) to \(category.localizedTitle) · \(subcategory.localizedTitle) (\(cadenceLabel))."
            }
            if let monthLabel = futureMonthLabel(for: startDate) {
                switch language {
                case .spanish:
                    message += " 🔮 Proyectado para \(monthLabel)."
                case .portuguese:
                    message += " 🔮 Projetado para \(monthLabel)."
                case .english:
                    message += " 🔮 Projected for \(monthLabel)."
                }
            }
            return message

        case .revenue(let amount, let source, let cadence, _, let startDate, _):
            let cadenceLabel = cadence.localizedTitle.lowercased()
            var message: String
            switch language {
            case .spanish:
                message = "Registré \(currencySymbol)\(formatNumber(amount)) de \(source.localizedTitle) (\(cadenceLabel))."
            case .portuguese:
                message = "Registrei \(currencySymbol)\(formatNumber(amount)) de \(source.localizedTitle) (\(cadenceLabel))."
            case .english:
                message = "Logged \(currencySymbol)\(formatNumber(amount)) from \(source.localizedTitle) (\(cadenceLabel))."
            }
            if let monthLabel = futureMonthLabel(for: startDate) {
                switch language {
                case .spanish:
                    message += " 🔮 Proyectado para \(monthLabel)."
                case .portuguese:
                    message += " 🔮 Projetado para \(monthLabel)."
                case .english:
                    message += " 🔮 Projected for \(monthLabel)."
                }
            }
            return message
        }
    }

    static func softRedirectMessage(for language: AssistantConversationLanguage = .english) -> String {
        switch language {
        case .spanish:
            return "Puedo ayudarte a registrar entradas o revisar el gasto por categoría. ¿Qué te gustaría registrar o consultar?"
        case .portuguese:
            return "Posso ajudar a registrar lançamentos ou revisar gastos por categoria. O que você gostaria de registrar ou consultar?"
        case .english:
            return "I can help log entries or check category spending. What would you like to record or review?"
        }
    }

    static func guardrailMessageText(for language: AssistantConversationLanguage = .english) -> String {
        switch language {
        case .spanish:
            return "Estoy programado exclusivamente para ayudarte a administrar tu presupuesto. Avísame cuando tengas una entrada que registrar o un estado de presupuesto que revisar."
        case .portuguese:
            return "Estou programado exclusivamente para ajudar você a gerenciar seu orçamento. Avise quando tiver um lançamento para registrar ou um status de orçamento para consultar."
        case .english:
            return guardrailMessage
        }
    }
}

// MARK: - Audio Recorder Manager

// MARK: - Voice Capture Pre-Flight

enum VoiceCapturePreflight {
    enum Status {
        case ready
        case needsAuthorization
        case unavailable
    }

    static func status() -> Status {
        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        let micStatus = AVAudioSession.sharedInstance().recordPermission

        if speechStatus == .denied || speechStatus == .restricted {
            return .unavailable
        }

        if micStatus == .denied {
            return .unavailable
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale.current), recognizer.isAvailable else {
            return .unavailable
        }

        if speechStatus == .notDetermined || micStatus == .undetermined {
            return .needsAuthorization
        }

        return .ready
    }
}

@MainActor
final class AudioRecorderManager: ObservableObject {
    static let barCount = 24

    @Published private(set) var isRecording = false
    @Published private(set) var meterLevels: [Float] = Array(repeating: 0.08, count: barCount)

    private var recorder: AVAudioRecorder?
    private var meteringTimer: Timer?
    private var activeRecordingURL: URL?

    static func requestMicrophonePermission(completion: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { granted in
            DispatchQueue.main.async {
                completion(granted)
            }
        }
    }

    static func requestSpeechPermission(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                completion(status == .authorized)
            }
        }
    }

    func startRecording() throws {
        stopMeteringTimer()
        recorder?.stop()
        recorder = nil

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.defaultToSpeaker, .allowBluetooth]
        )
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("budgetkiller-voice-\(UUID().uuidString).m4a")
        activeRecordingURL = fileURL

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]

        let audioRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
        audioRecorder.isMeteringEnabled = true
        audioRecorder.prepareToRecord()

        guard audioRecorder.record() else {
            throw AudioRecorderError.failedToStart
        }

        recorder = audioRecorder
        isRecording = true
        resetMeterLevels()
        startMeteringTimer()
    }

    func stopRecording() -> URL? {
        stopMeteringTimer()
        recorder?.stop()
        recorder = nil
        isRecording = false
        resetMeterLevels()

        defer { activeRecordingURL = nil }

        guard let url = activeRecordingURL else { return nil }

        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // Non-fatal — file is still valid for transcription.
        }

        return url
    }

    func cancelRecording() {
        stopMeteringTimer()
        recorder?.stop()
        recorder = nil
        isRecording = false
        resetMeterLevels()

        if let url = activeRecordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        activeRecordingURL = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startMeteringTimer() {
        meteringTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollMeters()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        meteringTimer = timer
    }

    private func stopMeteringTimer() {
        meteringTimer?.invalidate()
        meteringTimer = nil
    }

    private func pollMeters() {
        guard let recorder, recorder.isRecording else { return }

        recorder.updateMeters()
        let channelPower = recorder.averagePower(forChannel: 0)
        let normalized = Self.normalizedDecibelLevel(channelPower)

        var levels = meterLevels
        if levels.count != Self.barCount {
            levels = Array(repeating: 0.08, count: Self.barCount)
        }

        levels.removeFirst()
        levels.append(normalized)

        // Spread the newest sample across neighboring bars for a richer wave silhouette.
        meterLevels = levels.enumerated().map { index, base in
            let neighborBias = Float(index) / Float(max(Self.barCount - 1, 1))
            let blended = (base * 0.72) + (normalized * 0.28 * (1 - abs(neighborBias - 0.5)))
            return min(max(blended, 0.06), 1.0)
        }
    }

    private func resetMeterLevels() {
        meterLevels = Array(repeating: 0.08, count: Self.barCount)
    }

    private static func normalizedDecibelLevel(_ decibels: Float) -> Float {
        // AVAudioRecorder power ranges ~ -160 (silence) to 0 (max).
        let clamped = min(max(decibels, -60), 0)
        return (clamped + 60) / 60
    }

    enum AudioRecorderError: Error {
        case failedToStart
    }
}

// MARK: - Speech File Transcription Bridge

@MainActor
enum SpeechFileTranscriptionBridge {
    static func transcribe(
        url: URL,
        locale: Locale = .current,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            completion(.failure(TranscriptionError.recognizerUnavailable))
            return
        }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        final class CompletionGate: @unchecked Sendable {
            var didComplete = false
        }
        let gate = CompletionGate()

        recognizer.recognitionTask(with: request) { result, error in
            if gate.didComplete { return }

            if let error {
                gate.didComplete = true
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
                return
            }

            guard let result, result.isFinal else { return }

            gate.didComplete = true
            DispatchQueue.main.async {
                completion(.success(result.bestTranscription.formattedString))
            }
        }
    }

    enum TranscriptionError: Error {
        case recognizerUnavailable
    }
}

// MARK: - Simulator Speech Fallback

private enum SimulatorVoiceMock {
    static let testingPhrase = "Spent 25 on gas"

    static var isActive: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    static func fallbackTranscript(for result: Result<String, Error>) -> String? {
        guard isActive else { return nil }

        switch result {
        case .success(let transcript):
            let clean = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? testingPhrase : clean
        case .failure:
            return testingPhrase
        }
    }
}

// MARK: - Assistant Chat View

struct AssistantChatView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var userSettings: UserProfileSettings
    let selectedMonthDate: Date

    @Query(sort: \ExpenseStream.startDate, order: .reverse) private var expenseStreams: [ExpenseStream]
    @Query(sort: \RevenueStream.startDate, order: .reverse) private var revenueStreams: [RevenueStream]
    @Query(sort: \AIVaultRecord.recordedAt, order: .reverse) private var vaultRecords: [AIVaultRecord]

    @State private var chatHistory: [ChatMessage] = []
    @State private var inputMessage: String = ""
    @FocusState private var isInputFieldFocused: Bool
    @State private var isWelcomeHiddenForSession = false
    @State private var isShowingWelcomeDismissDialog = false
    @State private var isFreeBetaBannerVisible = true
    @State private var isVoiceUnavailableBannerVisible = false
    @State private var voiceUnavailableBannerDismissWorkItem: DispatchWorkItem?

    @State private var pendingContext: AIFollowUpContext = .none
    @State private var pendingTransactionCache: [PendingEntry] = []
    @State private var pendingOriginPhrase: String?
    @State private var pendingTimeoutTask: Task<Void, Never>?
    @State private var pendingModificationRecord: PendingModificationRecord?
    @State private var targetNewAmount: Double = 0
    @State private var pendingModificationOriginPhrase: String = ""
    @State private var offTopicTurnCount: Int = 0
    @State private var activeConversationLanguage: AssistantConversationLanguage = .english
    @State private var panelMode: VaultPanelMode = .assistant
    @State private var expandedMonths: [String: Bool] = [:]
    @State private var isEvaluatingBiometrics: Bool = false
    @State private var lastAuthTime: Date?

    private static let biometricSessionDuration: TimeInterval = 300

    private static let vaultCoral = Color(red: 0.9, green: 0.35, blue: 0.3)
    private static let dashboardOrange = AppAssetPalette().inflowRecurrent
    private static let dashboardPurple = AppAssetPalette().outflowRecurrent
    private static let vaultDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    @State private var isRecordingVoice: Bool = false
    @State private var isShowingRecordingSheet: Bool = false
    @State private var isTranscribingVoice: Bool = false
    @StateObject private var audioRecorder = AudioRecorderManager()

    var body: some View {
        VStack(spacing: 0) {
            Picker("Vault Panel", selection: $panelMode) {
                ForEach(VaultPanelMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 4)
            .onChange(of: panelMode) { _, newMode in
                HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
                if newMode == .vaultRecords {
                    seedExpandedVaultMonthIfNeeded()
                }
            }

            if isFreeBetaBannerVisible {
                freeBetaVaultBanner
                    .padding(.horizontal)
                    .padding(.bottom, 6)
            }

            switch panelMode {
            case .assistant:
                assistantTimelineView
                bottomActionRowContainer
            case .vaultRecords:
                vaultRecordsLedgerView
            }
        }
        .overlay(alignment: .top) {
            if isVoiceUnavailableBannerVisible {
                voiceInputUnavailableBanner
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(2)
            }
        }
        .navigationTitle("assistant.title")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isShowingRecordingSheet, onDismiss: {
            if audioRecorder.isRecording {
                audioRecorder.cancelRecording()
            }
            isRecordingVoice = false
            isTranscribingVoice = false
        }) {
            VoiceRecordingSheet(
                recorder: audioRecorder,
                isTranscribing: isTranscribingVoice,
                onSubmit: { submitVoiceRecording() }
            )
            .presentationDetents([.height(220)])
            .presentationDragIndicator(.visible)
            .presentationBackground(.ultraThinMaterial)
        }
        .confirmationDialog(
            String(localized: "assistant.welcome_dismiss_title"),
            isPresented: $isShowingWelcomeDismissDialog,
            titleVisibility: .visible
        ) {
            Button(String(localized: "assistant.welcome_hide_for_now")) {
                hideWelcomeForCurrentSession()
            }
            Button(String(localized: "assistant.welcome_hide_permanently"), role: .destructive) {
                hideWelcomePermanently()
            }
            Button(String(localized: "alert.cancel"), role: .cancel) { }
        } message: {
            Text("assistant.welcome_dismiss_message")
        }
        .onAppear {
            seedExpandedVaultMonthIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if panelMode == .assistant {
                    isInputFieldFocused = true
                }
            }
        }
    }

    private var shouldShowWelcomeCard: Bool {
        userSettings.isWelcomeMessageVisible && !isWelcomeHiddenForSession
    }

    private func hideWelcomeForCurrentSession() {
        userSettings.welcomeMessageStatus = "visible"
        isWelcomeHiddenForSession = true
    }

    private func hideWelcomePermanently() {
        userSettings.welcomeMessageStatus = "hidden"
        isWelcomeHiddenForSession = true
        try? modelContext.save()
    }

    private static func vaultFutureProjection(for startDate: Date) -> (isFutureProjected: Bool, futureMonthLabel: String?) {
        if let monthLabel = AssistantNLPEngine.futureMonthLabel(for: startDate) {
            return (true, monthLabel)
        }
        return (false, nil)
    }

    private var vaultLedgerEntries: [VaultLedgerEntry] {
        var entries: [VaultLedgerEntry] = []
        let profileID = userSettings.id

        for record in vaultRecords where record.ownerProfile?.id == profileID || record.ownerProfile == nil {
            let projection = Self.vaultFutureProjection(for: record.recordedAt)
            entries.append(
                VaultLedgerEntry(
                    id: record.id,
                    kind: record.resolvedAction == .update ? .update : .insert,
                    amount: record.amount,
                    previousAmount: record.previousAmount > 0 ? record.previousAmount : nil,
                    isIncome: record.isIncome,
                    categoryName: record.categoryName,
                    timestamp: record.recordedAt,
                    sourcePhrase: record.aiSourcePhrase,
                    summaryLine: record.summaryLine.isEmpty ? nil : record.summaryLine,
                    isFutureProjected: projection.isFutureProjected,
                    futureMonthLabel: projection.futureMonthLabel
                )
            )
        }

        for stream in expenseStreams where stream.isAIGenerated {
            let projection = Self.vaultFutureProjection(for: stream.startDate)
            entries.append(
                VaultLedgerEntry(
                    id: "expense-\(stream.id)",
                    kind: .insert,
                    amount: stream.amount,
                    previousAmount: nil,
                    isIncome: false,
                    categoryName: stream.mainCategory.localizedTitle,
                    timestamp: stream.startDate,
                    sourcePhrase: stream.aiSourcePhrase,
                    summaryLine: nil,
                    isFutureProjected: projection.isFutureProjected,
                    futureMonthLabel: projection.futureMonthLabel
                )
            )
        }

        for stream in revenueStreams where stream.isAIGenerated {
            let projection = Self.vaultFutureProjection(for: stream.startDate)
            entries.append(
                VaultLedgerEntry(
                    id: "revenue-\(stream.id)",
                    kind: .insert,
                    amount: stream.grossAmount,
                    previousAmount: nil,
                    isIncome: true,
                    categoryName: stream.sourceType.localizedTitle,
                    timestamp: stream.startDate,
                    sourcePhrase: stream.aiSourcePhrase,
                    summaryLine: nil,
                    isFutureProjected: projection.isFutureProjected,
                    futureMonthLabel: projection.futureMonthLabel
                )
            )
        }

        return entries.sorted { $0.timestamp > $1.timestamp }
    }

    private var vaultLedgerMonthSections: [VaultLedgerMonthSection] {
        let calendar = Calendar.current
        var grouped: [Date: [VaultLedgerEntry]] = [:]

        for entry in vaultLedgerEntries {
            let monthStart = calendar.date(
                from: calendar.dateComponents([.year, .month], from: entry.timestamp)
            ) ?? entry.timestamp
            grouped[monthStart, default: []].append(entry)
        }

        return grouped.keys
            .sorted(by: >)
            .map { monthStart in
                VaultLedgerMonthSection(
                    id: monthStart,
                    monthIdentifier: Self.vaultMonthIdentifier(for: monthStart),
                    title: vaultMonthSectionTitle(for: monthStart),
                    entries: (grouped[monthStart] ?? []).sorted { $0.timestamp > $1.timestamp }
                )
            }
    }

    private static func vaultMonthIdentifier(for monthStart: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: monthStart).uppercased()
    }

    private func seedExpandedVaultMonthIfNeeded() {
        let activeMonthIdentifier = Self.vaultMonthIdentifier(for: selectedMonthDate)
        if expandedMonths[activeMonthIdentifier] != true {
            expandedMonths[activeMonthIdentifier] = true
        }
    }

    private func vaultMonthSectionTitle(for monthStart: Date) -> String {
        "🗓️ \(Self.vaultMonthIdentifier(for: monthStart))"
    }

    private func vaultMonthSectionBanner(title: String, monthIdentifier: String) -> some View {
        let isExpanded = expandedMonths[monthIdentifier] == true

        return Button {
            withAnimation(.spring()) {
                expandedMonths[monthIdentifier] = !isExpanded
            }
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(.primary)

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .animation(.spring(), value: isExpanded)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .liquidGlassCard()
        }
        .buttonStyle(.plain)
    }

    private var assistantTimelineView: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    if shouldShowWelcomeCard {
                        welcomeGuidanceCard
                            .padding(.bottom, 4)
                    }

                    ForEach(chatHistory) { message in
                        HStack(alignment: .bottom, spacing: 0) {
                            if message.isUser { Spacer(minLength: 48) }

                            chatBubble(for: message)

                            if !message.isUser { Spacer(minLength: 48) }
                        }
                        .id(message.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .contentShape(Rectangle())
            .background(Color(.systemGroupedBackground).opacity(0.35))
            .onReceive(Just(chatHistory.count)) { _ in
                if let lastMessage = chatHistory.last {
                    withAnimation {
                        proxy.scrollTo(lastMessage.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private var freeBetaVaultBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles")
                .font(.caption)
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.purple, Color(red: 0.95, green: 0.75, blue: 0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .padding(.top, 1)

            Text("assistant.free_beta_banner")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
                withAnimation(.easeOut(duration: 0.2)) {
                    isFreeBetaBannerVisible = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background {
                        Circle()
                            .fill(Color.white.opacity(0.35))
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "assistant.free_beta_dismiss"))
        }
        .padding(12)
        .liquidGlassCard()
    }

    private var voiceInputUnavailableBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "mic.slash.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(.top, 1)

            Text("assistant.voice_unavailable_banner")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .liquidGlassCard()
        .accessibilityLabel(String(localized: "assistant.voice_unavailable_banner"))
    }

    private var welcomeGuidanceCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button {
                    isShowingWelcomeDismissDialog = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background {
                            Circle()
                                .fill(Color.white.opacity(0.35))
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "assistant.welcome_dismiss_title"))
            }

            Text("assistant.welcome")
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .liquidGlassCard()
    }

    private func chatBubble(for message: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if message.tone == .futureProjection {
                Text("🔮 FUTURE PROJECTION")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(.purple)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.purple.opacity(0.15))
                    .clipShape(Capsule())
            }

            if let quotedReply = message.quotedReply, !quotedReply.isEmpty {
                pendingQuoteReplyCapsule(quotedReply)
            }

            chatBubbleDescriptionText(for: message)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 280, alignment: message.isUser ? .trailing : .leading)
        .background {
            bubbleGlassBackground(for: message)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(
                    bubbleBorderColor(for: message),
                    lineWidth: message.tone == .warning ? 1.5 : 1
                )
        }
        .shadow(color: bubbleShadowColor(for: message), radius: 10, x: 0, y: 5)
    }

    @ViewBuilder
    private func chatBubbleDescriptionText(for message: ChatMessage) -> some View {
        let description = Text(message.text)
            .font(.subheadline)
            .foregroundColor(.primary)
            .lineSpacing(4)
            .multilineTextAlignment(message.isUser ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)

        if message.tone == .warning, message.quotedReply != nil {
            description.fixedSize(horizontal: false, vertical: true)
        } else {
            description
        }
    }

    private func pendingQuoteReplyCapsule(_ phrase: String) -> some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(Color.red.opacity(0.35))
                .frame(width: 3)
                .padding(.vertical, 2)

            HStack(spacing: 5) {
                Text("↩️")
                    .font(.caption2)
                Text("\"\(phrase)\"")
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.black.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func bubbleGlassBackground(for message: ChatMessage) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        switch message.tone {
        case .user:
            shape
                .fill(Color.blue.opacity(0.12))
                .background {
                    shape.fill(.ultraThinMaterial)
                }
                .clipShape(shape)

        case .assistantStandard:
            shape
                .fill(Color.white.opacity(0.08))
                .background {
                    shape.fill(.ultraThinMaterial)
                }
                .clipShape(shape)

        case .incomeConfirmation:
            shape
                .fill(Self.dashboardOrange.opacity(0.18))
                .background {
                    shape.fill(.ultraThinMaterial)
                }
                .clipShape(shape)

        case .expenseConfirmation:
            shape
                .fill(Self.dashboardPurple.opacity(0.18))
                .background {
                    shape.fill(.ultraThinMaterial)
                }
                .clipShape(shape)

        case .futureProjection:
            shape
                .fill(Color.purple.opacity(0.16))
                .background {
                    shape.fill(.ultraThinMaterial)
                }
                .clipShape(shape)

        case .warning:
            shape
                .fill(Color.red.opacity(0.15))
                .background {
                    shape.fill(.ultraThinMaterial)
                }
                .clipShape(shape)
        }
    }

    private func bubbleBorderColor(for message: ChatMessage) -> Color {
        switch message.tone {
        case .user:
            return Color.blue.opacity(0.28)
        case .assistantStandard:
            return Color.white.opacity(0.62)
        case .incomeConfirmation:
            return Self.dashboardOrange.opacity(0.42)
        case .expenseConfirmation:
            return Self.dashboardPurple.opacity(0.42)
        case .futureProjection:
            return Color.purple.opacity(0.45)
        case .warning:
            return Color.red.opacity(0.45)
        }
    }

    private func bubbleShadowColor(for message: ChatMessage) -> Color {
        switch message.tone {
        case .user:
            return Color.blue.opacity(0.08)
        case .incomeConfirmation:
            return Self.dashboardOrange.opacity(0.10)
        case .expenseConfirmation:
            return Self.dashboardPurple.opacity(0.10)
        case .futureProjection:
            return Color.purple.opacity(0.12)
        case .warning:
            return Color.red.opacity(0.08)
        case .assistantStandard:
            return Color.black.opacity(0.05)
        }
    }

    private var vaultRecordsLedgerView: some View {
        ScrollView(.vertical, showsIndicators: true) {
            if vaultLedgerEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.title2)
                        .foregroundColor(.secondary)
                    Text("No AI vault records yet.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text("Logged assistant entries will appear here.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 280)
                .padding(.vertical, 48)
                .contentShape(Rectangle())
            } else {
                LazyVStack(spacing: 16, pinnedViews: [.sectionHeaders]) {
                    ForEach(vaultLedgerMonthSections) { section in
                        Section {
                            if expandedMonths[section.monthIdentifier] == true {
                                ForEach(section.entries) { entry in
                                    vaultRecordCard(entry)
                                }
                            }
                        } header: {
                            vaultMonthSectionBanner(
                                title: section.title,
                                monthIdentifier: section.monthIdentifier
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding()
                .contentShape(Rectangle())
            }
        }
        .contentShape(Rectangle())
    }

    private func vaultRecordCard(_ entry: VaultLedgerEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                vaultRecordStatusCapsule(for: entry)

                Spacer()

                Text(Self.vaultDateFormatter.string(from: entry.timestamp))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            if entry.kind == .update, let summaryLine = entry.summaryLine {
                Text(summaryLine)
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundColor(.primary)
            } else {
                Text(formattedVaultAmount(entry))
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundColor(entry.isIncome ? .green : Self.vaultCoral)
            }

            Text(entry.categoryName)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.primary)

            if !entry.sourcePhrase.isEmpty {
                Text("\"\(entry.sourcePhrase)\"")
                    .font(.caption)
                    .italic()
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .cornerRadius(10)
            }
        }
        .padding(14)
        .liquidGlassCard()
    }

    @ViewBuilder
    private func vaultRecordStatusCapsule(for entry: VaultLedgerEntry) -> some View {
        HStack(spacing: 6) {
            switch entry.kind {
            case .update:
                Text("🔄 UPDATE")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.15))
                    .clipShape(Capsule())

            case .insert:
                Text(entry.isIncome ? "↑ INCOME" : "↓ EXPENSE")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(entry.isIncome ? .green : Self.vaultCoral)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((entry.isIncome ? Color.green : Self.vaultCoral).opacity(0.15))
                    .clipShape(Capsule())
            }

            if entry.isFutureProjected, let monthLabel = entry.futureMonthLabel {
                Text("🔮 FUTURE: \(monthLabel)")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(.purple)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.purple.opacity(0.15))
                    .clipShape(Capsule())
            }
        }
    }

    private func formattedVaultAmount(_ entry: VaultLedgerEntry) -> String {
        let symbol = userSettings.selectedCurrencySymbol
        let value = entry.amount.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", entry.amount)
            : String(format: "%.2f", entry.amount)
        let arrow = entry.isIncome ? "↑" : "↓"
        return "\(symbol)\(value) \(arrow)"
    }

    private var bottomActionRowContainer: some View {
        HStack(spacing: 10) {
            Button(action: { startLiveVoiceAudioCapture() }) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.85))
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel(String(localized: "assistant.voice_input"))

            TextField("assistant.input_placeholder", text: $inputMessage)
                .font(.subheadline)
                .focused($isInputFieldFocused)
                .submitLabel(.send)
                .onSubmit { sendMessageEngine() }

            Button(action: { sendMessageEngine() }) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(
                        inputMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? Color.secondary
                            : Color.primary.opacity(0.85)
                    )
            }
            .disabled(inputMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
        }
        .overlay {
            Capsule(style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.55),
                            Color.white.opacity(0.18),
                            Color.white.opacity(0.4),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
        .shadow(color: Color.black.opacity(0.06), radius: 12, x: 0, y: 6)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemGroupedBackground).opacity(0.2))
    }

    // MARK: - Message Dispatch

    private func sendMessageEngine() {
        let cleanInput = inputMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanInput.isEmpty else { return }

        inputMessage = ""
        injectUserMessageAndEvaluate(cleanInput)
    }

    /// Single entry point for typed or voice text — always lands in chat history before NLP.
    private func injectUserMessageAndEvaluate(_ text: String) {
        let cleanInput = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanInput.isEmpty else { return }

        chatHistory.append(ChatMessage(isUser: true, text: cleanInput))

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            evaluateInputMessageContext(cleanInput)
        }
    }

    private func evaluateInputMessageContext(_ text: String) {
        activeConversationLanguage = AssistantConversationLanguage.detect(from: text)

        if pendingModificationRecord != nil {
            if AssistantNLPEngine.isModificationConfirmation(text) {
                applyPendingModification()
                return
            }
            if AssistantNLPEngine.isModificationRejection(text) {
                rejectPendingModification()
                return
            }
        }

        if pendingContext != .none || !pendingTransactionCache.isEmpty {
            if AssistantNLPEngine.isFreshTransactionInterruption(text) {
                appendPendingCancellationCard(quotedPhrase: resolvedPendingOriginPhrase())
                clearPendingTransactionState()
            }
        }

        let batchResult: AssistantBatchResult

        if !pendingTransactionCache.isEmpty {
            let resolution = AssistantNLPEngine.resolvePendingTransactionCache(
                text,
                cache: pendingTransactionCache,
                currencySymbol: userSettings.selectedCurrencySymbol,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams,
                language: activeConversationLanguage
            )
            pendingTransactionCache = resolution.remaining
            batchResult = resolution.result
            if !batchResult.commits.isEmpty {
                pendingContext = .none
                if batchResult.followUpQuestion == nil {
                    flushConversationStateAfterSuccessfulSave()
                }
            } else {
                pendingContext = batchResult.followUpContext
            }
            notePendingOrigin(from: text, batchResult: batchResult)
            applyBatchResult(batchResult, fromPendingCacheResolution: true)
            refreshPendingOriginPhraseIfIdle()
            syncPendingTimeoutSchedule()
            return
        }

        if pendingContext != .none {
            batchResult = AssistantNLPEngine.resolveFollowUp(
                text,
                context: pendingContext,
                currencySymbol: userSettings.selectedCurrencySymbol,
                language: activeConversationLanguage
            )
        } else {
            batchResult = AssistantNLPEngine.parseUserMessage(
                text,
                currencySymbol: userSettings.selectedCurrencySymbol,
                offTopicTurnCount: offTopicTurnCount,
                expenseStreams: expenseStreams,
                revenueStreams: revenueStreams,
                userSettings: userSettings,
                selectedMonth: selectedMonthDate,
                responseLanguage: activeConversationLanguage
            )
        }

        if batchResult.responseLanguage != .english {
            activeConversationLanguage = batchResult.responseLanguage
        }

        if !batchResult.pendingEntries.isEmpty {
            pendingTransactionCache.append(contentsOf: batchResult.pendingEntries)
        }

        if !batchResult.commits.isEmpty {
            pendingContext = .none
            if batchResult.followUpQuestion == nil {
                flushConversationStateAfterSuccessfulSave()
            }
        } else {
            pendingContext = batchResult.followUpContext
        }
        if batchResult.modificationProposal != nil {
            pendingModificationOriginPhrase = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        notePendingOrigin(from: text, batchResult: batchResult)
        applyBatchResult(batchResult)
        refreshPendingOriginPhraseIfIdle()
        syncPendingTimeoutSchedule()
    }

    private func notePendingOrigin(from userText: String, batchResult: AssistantBatchResult) {
        let isEstablishingPending = batchResult.followUpContext != .none
            || !batchResult.pendingEntries.isEmpty
            || batchResult.followUpQuestion != nil

        guard isEstablishingPending, pendingOriginPhrase == nil else { return }

        pendingOriginPhrase = userText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func refreshPendingOriginPhraseIfIdle() {
        if pendingContext == .none && pendingTransactionCache.isEmpty {
            pendingOriginPhrase = nil
        }
    }

    private func resolvedPendingOriginPhrase() -> String? {
        if let pendingOriginPhrase {
            let trimmed = pendingOriginPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }

        if let cachePhrase = pendingTransactionCache.first?.originalSourcePhrase {
            let trimmed = cachePhrase.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }

        return pendingContextSourcePhrase()
    }

    private func pendingContextSourcePhrase() -> String? {
        switch pendingContext {
        case .none:
            return nil
        case .awaitingCadence(let partial):
            switch partial {
            case .expense(_, _, let sourcePhrase), .revenue(_, _, let sourcePhrase):
                return sourcePhrase
            }
        case .awaitingRevenueSource(_, _, _, let sourcePhrase),
             .awaitingExpenseSubcategory(_, _, _, _, let sourcePhrase):
            return sourcePhrase
        }
    }

    private func clearPendingTransactionState() {
        pendingContext = .none
        pendingTransactionCache = []
        pendingOriginPhrase = nil
        cancelPendingTimeout()
    }

    private func flushConversationStateAfterSuccessfulSave() {
        clearPendingTransactionState()
        clearModificationState()
        inputMessage = ""
        isInputFieldFocused = false
    }

    private func syncPendingTimeoutSchedule() {
        if pendingContext != .none || !pendingTransactionCache.isEmpty {
            schedulePendingTimeout()
        } else {
            cancelPendingTimeout()
        }
    }

    private func schedulePendingTimeout() {
        pendingTimeoutTask?.cancel()
        pendingTimeoutTask = Task {
            try? await Task.sleep(nanoseconds: 180_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                expirePendingTransaction()
            }
        }
    }

    private func cancelPendingTimeout() {
        pendingTimeoutTask?.cancel()
        pendingTimeoutTask = nil
    }

    private func expirePendingTransaction() {
        guard pendingContext != .none || !pendingTransactionCache.isEmpty else { return }
        pendingContext = .none
        pendingTransactionCache = []
        cancelPendingTimeout()
        appendAssistantMessage(
            AssistantNLPEngine.entryExpiredMessage(for: activeConversationLanguage),
            tone: .warning
        )
    }

    private func applyBatchResult(_ result: AssistantBatchResult, fromPendingCacheResolution: Bool = false) {
        let language = result.responseLanguage == .english
            ? activeConversationLanguage
            : result.responseLanguage

        if let secureQuery = result.pendingSecureQuery {
            authenticateAndDeliverSecureQuery(secureQuery)
            return
        }

        switch result.offTopicKind {
        case .guardrail:
            offTopicTurnCount = 0
            appendAssistantMessage(AssistantNLPEngine.guardrailMessageText(for: language), tone: .warning)
            return
        case .softRedirect:
            offTopicTurnCount += 1
            appendAssistantMessage(AssistantNLPEngine.softRedirectMessage(for: language))
            return
        case .none:
            offTopicTurnCount = 0
        }

        for action in result.commits {
            commit(action)
        }

        if !result.commits.isEmpty {
            HapticFeedbackEngine.triggerSuccessDoublePulse(enabled: userSettings.isHapticFeedbackEnabled)
            if result.followUpQuestion == nil {
                flushConversationStateAfterSuccessfulSave()
            }
        }

        for confirmation in result.confirmations {
            appendAssistantMessage(confirmation, tone: ChatMessage.toneForConfirmation(confirmation))
        }

        for report in result.statusReports {
            appendAssistantMessage(report)
        }

        if let question = result.followUpQuestion {
            appendAssistantMessage(question, tone: .assistantStandard)
        }

        if let proposal = result.modificationProposal {
            pendingModificationRecord = PendingModificationRecord(
                kind: proposal.kind,
                streamID: proposal.streamID,
                isExpense: proposal.isExpense,
                itemName: proposal.itemName,
                oldAmount: proposal.oldAmount,
                originPhrase: pendingModificationOriginPhrase
            )
            targetNewAmount = proposal.newAmount
            clearPendingTransactionState()
        }

        if !result.warnings.isEmpty, pendingTransactionCache.isEmpty, result.followUpQuestion == nil {
            let warningBody = result.warnings.joined(separator: "\n")
            appendAssistantMessage("Pending entries:\n\(warningBody)", tone: .assistantStandard)
        } else if !pendingTransactionCache.isEmpty, result.followUpQuestion == nil {
            appendPendingBatchWarningCard()
        }

        if result.commits.isEmpty,
           result.confirmations.isEmpty,
           result.statusReports.isEmpty,
           result.pendingSecureQuery == nil,
           result.followUpQuestion == nil,
           result.warnings.isEmpty,
           result.offTopicKind == .none,
           pendingContext == .none,
           pendingTransactionCache.isEmpty,
           !fromPendingCacheResolution {
            appendAssistantMessage(
                AssistantNLPEngine.emptyInputFallbackMessage(for: language),
                tone: .assistantStandard
            )
        }

        syncPendingTimeoutSchedule()
    }

    private func appendPendingBatchWarningCard() {
        let pendingBody = pendingTransactionCache
            .map(\.warningLine)
            .joined(separator: "\n\n")
        appendAssistantMessage(pendingBody, tone: .assistantStandard)
    }

    private func authenticateAndDeliverSecureQuery(_ route: SecureQueryRoute) {
        guard !isEvaluatingBiometrics else { return }

        if isBiometricSessionValid {
            deliverSecureReport(for: route)
            return
        }

        let context = LAContext()
        var error: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            appendAssistantMessage(
                "🔒 Access Denied: Please authenticate via Face ID to view your secure budget status numbers.",
                tone: .warning
            )
            return
        }

        isEvaluatingBiometrics = true

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "Authenticate to view your secure budget status."
        ) { success, _ in
            DispatchQueue.main.async {
                self.isEvaluatingBiometrics = false

                if success {
                    HapticFeedbackEngine.triggerSuccessDoublePulse(enabled: userSettings.isHapticFeedbackEnabled)
                    self.lastAuthTime = Date()
                    self.deliverSecureReport(for: route)
                } else {
                    self.appendAssistantMessage(
                        "🔒 Access Denied: Please authenticate via Face ID to view your secure budget status numbers.",
                        tone: .warning
                    )
                }
            }
        }
    }

    private func deliverSecureReport(for route: SecureQueryRoute) {
        if let report = AssistantNLPEngine.deliverSecureReport(
            for: route,
            currencySymbol: userSettings.selectedCurrencySymbol,
            expenseStreams: expenseStreams,
            revenueStreams: revenueStreams,
            userSettings: userSettings,
            selectedMonth: selectedMonthDate
        ) {
            appendAssistantMessage(report)
        } else {
            appendAssistantMessage(
                "I couldn't match that question to a category or time period. Try asking to break down your income streams, check runway health, or ask about a specific category."
            )
        }
    }

    private var isBiometricSessionValid: Bool {
        guard let lastAuthTime else { return false }
        return Date().timeIntervalSince(lastAuthTime) < Self.biometricSessionDuration
    }

    private func appendAssistantMessage(_ text: String, tone: ChatBubbleTone? = nil, isWarning: Bool = false) {
        let resolvedTone: ChatBubbleTone
        if let tone {
            resolvedTone = tone
        } else if isWarning || ChatMessage.isConversationExpirationMessage(text) {
            resolvedTone = .warning
        } else {
            resolvedTone = .assistantStandard
        }
        chatHistory.append(ChatMessage(isUser: false, text: text, tone: resolvedTone))
    }

    private func appendPendingCancellationCard(quotedPhrase: String?) {
        let trimmedQuote = quotedPhrase?.trimmingCharacters(in: .whitespacesAndNewlines)
        chatHistory.append(
            ChatMessage(
                isUser: false,
                text: String(localized: "assistant.entry_interrupted"),
                tone: .warning,
                quotedReply: trimmedQuote.flatMap { $0.isEmpty ? nil : $0 }
            )
        )
    }

    private func clearModificationState() {
        pendingModificationRecord = nil
        targetNewAmount = 0
        pendingModificationOriginPhrase = ""
    }

    private func formatVaultAuditAmount(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.2f", value)
    }

    private func applyPendingModification() {
        guard let pending = pendingModificationRecord else { return }

        let symbol = userSettings.selectedCurrencySymbol
        let oldAmount = pending.oldAmount
        let newAmount = targetNewAmount

        switch pending.kind {
        case .inPlaceUpdate:
            applyInPlaceModification(pending: pending, oldAmount: oldAmount, newAmount: newAmount, symbol: symbol)

        case .historicalProjection(let projectedStartDate, let targetMonthLabel):
            applyHistoricalProjectionModification(
                pending: pending,
                projectedStartDate: projectedStartDate,
                targetMonthLabel: targetMonthLabel,
                oldAmount: oldAmount,
                newAmount: newAmount,
                symbol: symbol
            )
        }
    }

    private func applyInPlaceModification(
        pending: PendingModificationRecord,
        oldAmount: Double,
        newAmount: Double,
        symbol: String
    ) {
        let categoryName: String

        if pending.isExpense {
            guard let stream = expenseStreams.first(where: { $0.id == pending.streamID }) else {
                appendAssistantMessage(String(localized: "assistant.modification_missing"), tone: .warning)
                clearModificationState()
                return
            }
            categoryName = stream.mainCategory.localizedTitle
            stream.amount = newAmount
        } else {
            guard let stream = revenueStreams.first(where: { $0.id == pending.streamID }) else {
                appendAssistantMessage(String(localized: "assistant.modification_missing"), tone: .warning)
                clearModificationState()
                return
            }
            categoryName = stream.sourceType.localizedTitle
            stream.grossAmount = newAmount
        }

        let summaryLine = AssistantNLPEngine.vaultUpdateSummaryLine(
            itemName: pending.itemName,
            oldAmount: oldAmount,
            newAmount: newAmount,
            currencySymbol: symbol
        )
        let auditRecord = AIVaultRecord(
            actionKind: .update,
            itemName: pending.itemName,
            categoryName: categoryName,
            isIncome: !pending.isExpense,
            amount: newAmount,
            previousAmount: oldAmount,
            summaryLine: summaryLine,
            aiSourcePhrase: pending.originPhrase,
            linkedStreamID: pending.streamID,
            recordedAt: Date(),
            ownerProfile: userSettings
        )
        userSettings.attachVaultRecord(auditRecord)
        modelContext.insert(auditRecord)

        try? modelContext.save()
        HapticFeedbackEngine.triggerSuccessDoublePulse(enabled: userSettings.isHapticFeedbackEnabled)

        let successText = AssistantNLPEngine.modificationSuccessMessage(
            itemName: pending.itemName,
            oldAmount: oldAmount,
            newAmount: newAmount,
            currencySymbol: symbol
        )
        appendAssistantMessage(
            successText,
            tone: pending.isExpense ? .expenseConfirmation : .incomeConfirmation
        )
        flushConversationStateAfterSuccessfulSave()
    }

    private func monthStart(for date: Date) -> Date {
        Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: date)) ?? date
    }

    private func expenseSubcategory(for stream: ExpenseStream) -> ExpenseSubCategory {
        ExpenseSubCategory.resolve(stored: stream.subCategory, in: stream.mainCategory)
    }

    private func truncateExpenseBaselineBefore(_ template: ExpenseStream, projectedStartDate: Date) {
        guard monthStart(for: template.startDate) < monthStart(for: projectedStartDate) else { return }
        guard let priorEnd = FinancialTimelineHelper.getPriorMonthEnd(for: projectedStartDate) else { return }

        if let endDate = template.endDate {
            template.endDate = min(endDate, priorEnd)
        } else {
            template.endDate = priorEnd
        }
    }

    private func truncateRevenueBaselineBefore(_ template: RevenueStream, projectedStartDate: Date) {
        guard monthStart(for: template.startDate) < monthStart(for: projectedStartDate) else { return }
        guard let priorEnd = FinancialTimelineHelper.getPriorMonthEnd(for: projectedStartDate) else { return }

        if let endDate = template.endDate {
            template.endDate = min(endDate, priorEnd)
        } else {
            template.endDate = priorEnd
        }
    }

    private func purgeOverlappingExpenseProjections(
        in targetMonthStart: Date,
        subcategory: ExpenseSubCategory,
        keepingStreamID: String
    ) {
        for stream in expenseStreams where stream.id != keepingStreamID {
            guard monthStart(for: stream.startDate) == targetMonthStart else { continue }
            guard expenseSubcategory(for: stream) == subcategory else { continue }
            modelContext.delete(stream)
        }
    }

    private func purgeOverlappingRevenueProjections(
        in targetMonthStart: Date,
        sourceType: RevenueSourceType,
        keepingStreamID: String
    ) {
        for stream in revenueStreams where stream.id != keepingStreamID {
            guard monthStart(for: stream.startDate) == targetMonthStart else { continue }
            guard stream.sourceType == sourceType else { continue }
            modelContext.delete(stream)
        }
    }

    private func applyHistoricalProjectionModification(
        pending: PendingModificationRecord,
        projectedStartDate: Date,
        targetMonthLabel: String,
        oldAmount: Double,
        newAmount: Double,
        symbol: String
    ) {
        let targetMonthStart = monthStart(for: projectedStartDate)
        let resolvedStreamID: String
        let categoryName: String
        let isIncome: Bool

        if pending.isExpense {
            guard let template = expenseStreams.first(where: { $0.id == pending.streamID }) else {
                appendAssistantMessage(String(localized: "assistant.modification_missing"), tone: .warning)
                clearModificationState()
                return
            }

            let subcategory = expenseSubcategory(for: template)
            categoryName = template.mainCategory.localizedTitle
            isIncome = false

            if monthStart(for: template.startDate) == targetMonthStart {
                template.amount = newAmount
                template.aiSourcePhrase = pending.originPhrase
                template.isAIGenerated = true
                purgeOverlappingExpenseProjections(
                    in: targetMonthStart,
                    subcategory: subcategory,
                    keepingStreamID: template.id
                )
                resolvedStreamID = template.id
            } else {
                truncateExpenseBaselineBefore(template, projectedStartDate: projectedStartDate)

                if let existingForward = expenseStreams.first(where: { stream in
                    stream.id != template.id
                        && monthStart(for: stream.startDate) == targetMonthStart
                        && expenseSubcategory(for: stream) == subcategory
                }) {
                    existingForward.amount = newAmount
                    existingForward.cadence = template.cadence
                    existingForward.frequency = template.frequency
                    existingForward.aiSourcePhrase = pending.originPhrase
                    existingForward.isAIGenerated = true
                    resolvedStreamID = existingForward.id
                } else {
                    let projected = ExpenseStream(
                        mainCategory: template.mainCategory,
                        subCategory: template.subCategory,
                        amount: newAmount,
                        cadence: template.cadence,
                        frequency: template.frequency,
                        startDate: projectedStartDate,
                        endDate: nil,
                        isAIGenerated: true,
                        aiSourcePhrase: pending.originPhrase
                    )
                    userSettings.attachExpenseStream(projected)
                    modelContext.insert(projected)
                    resolvedStreamID = projected.id
                }

                purgeOverlappingExpenseProjections(
                    in: targetMonthStart,
                    subcategory: subcategory,
                    keepingStreamID: resolvedStreamID
                )
            }
        } else {
            guard let template = revenueStreams.first(where: { $0.id == pending.streamID }) else {
                appendAssistantMessage(String(localized: "assistant.modification_missing"), tone: .warning)
                clearModificationState()
                return
            }

            categoryName = template.sourceType.localizedTitle
            isIncome = true

            if monthStart(for: template.startDate) == targetMonthStart {
                template.grossAmount = newAmount
                template.aiSourcePhrase = pending.originPhrase
                template.isAIGenerated = true
                purgeOverlappingRevenueProjections(
                    in: targetMonthStart,
                    sourceType: template.sourceType,
                    keepingStreamID: template.id
                )
                resolvedStreamID = template.id
            } else {
                truncateRevenueBaselineBefore(template, projectedStartDate: projectedStartDate)

                if let existingForward = revenueStreams.first(where: { stream in
                    stream.id != template.id
                        && monthStart(for: stream.startDate) == targetMonthStart
                        && stream.sourceType == template.sourceType
                }) {
                    existingForward.grossAmount = newAmount
                    existingForward.cadence = template.cadence
                    existingForward.frequency = template.frequency
                    existingForward.isTaxed = template.isTaxed
                    existingForward.taxPercentage = template.taxPercentage
                    existingForward.aiSourcePhrase = pending.originPhrase
                    existingForward.isAIGenerated = true
                    resolvedStreamID = existingForward.id
                } else {
                    let projected = RevenueStream(
                        name: template.name,
                        sourceType: template.sourceType,
                        grossAmount: newAmount,
                        isTaxed: template.isTaxed,
                        taxPercentage: template.taxPercentage,
                        cadence: template.cadence,
                        frequency: template.frequency,
                        startDate: projectedStartDate,
                        endDate: nil,
                        isAIGenerated: true,
                        aiSourcePhrase: pending.originPhrase
                    )
                    userSettings.attachRevenueStream(projected)
                    modelContext.insert(projected)
                    resolvedStreamID = projected.id
                }

                purgeOverlappingRevenueProjections(
                    in: targetMonthStart,
                    sourceType: template.sourceType,
                    keepingStreamID: resolvedStreamID
                )
            }
        }

        let summaryLine = AssistantNLPEngine.vaultUpdateSummaryLine(
            itemName: pending.itemName,
            oldAmount: oldAmount,
            newAmount: newAmount,
            currencySymbol: symbol
        )
        let auditRecord = AIVaultRecord(
            actionKind: .update,
            itemName: pending.itemName,
            categoryName: categoryName,
            isIncome: isIncome,
            amount: newAmount,
            previousAmount: oldAmount,
            summaryLine: summaryLine,
            aiSourcePhrase: pending.originPhrase,
            linkedStreamID: resolvedStreamID,
            recordedAt: projectedStartDate,
            ownerProfile: userSettings
        )
        userSettings.attachVaultRecord(auditRecord)
        modelContext.insert(auditRecord)

        try? modelContext.save()
        HapticFeedbackEngine.triggerSuccessDoublePulse(enabled: userSettings.isHapticFeedbackEnabled)

        let successText = AssistantNLPEngine.historicalProjectionSuccessMessage(
            itemName: pending.itemName,
            newAmount: newAmount,
            currencySymbol: symbol,
            targetMonthLabel: targetMonthLabel
        )
        appendAssistantMessage(successText, tone: .futureProjection)
        flushConversationStateAfterSuccessfulSave()
    }

    private func rejectPendingModification() {
        guard let pending = pendingModificationRecord else { return }

        let rejectionText = AssistantNLPEngine.modificationRejectionMessage(
            itemName: pending.itemName,
            oldAmount: pending.oldAmount,
            currencySymbol: userSettings.selectedCurrencySymbol
        )
        appendAssistantMessage(rejectionText, tone: .assistantStandard)
        clearModificationState()
    }

    // MARK: - SwiftData Commits

    private func commit(_ action: AssistantCommitAction) {
        switch action {
        case .expense(let amount, let subcategory, let cadence, let frequency, let startDate, let sourcePhrase):
            let notePhrase = AssistantNLPEngine.aiSourcePhrase(
                for: subcategory,
                segmentPhrase: sourcePhrase,
                originalPhrase: pendingOriginPhrase ?? sourcePhrase
            )
            let expense = ExpenseStream(
                mainCategory: subcategory.parentCategory,
                subCategory: subcategory.rawValue,
                amount: amount,
                cadence: cadence,
                frequency: frequency,
                startDate: startDate,
                endDate: nil,
                isAIGenerated: true,
                aiSourcePhrase: notePhrase
            )
            userSettings.attachExpenseStream(expense)
            modelContext.insert(expense)

        case .revenue(let amount, let source, let cadence, let frequency, let startDate, let sourcePhrase):
            let revenue = RevenueStream(
                name: String(localized: "assistant.ai_entry_prefix \(source.localizedTitle)"),
                sourceType: source,
                grossAmount: amount,
                isTaxed: false,
                taxPercentage: 0.0,
                cadence: cadence,
                frequency: frequency,
                startDate: startDate,
                endDate: nil,
                isAIGenerated: true,
                aiSourcePhrase: sourcePhrase
            )
            userSettings.attachRevenueStream(revenue)
            modelContext.insert(revenue)
        }

        try? modelContext.save()
    }

    // MARK: - Voice Capture

    private func startLiveVoiceAudioCapture() {
        HapticFeedbackEngine.triggerImpact(.light, enabled: userSettings.isHapticFeedbackEnabled)
        isInputFieldFocused = false

        switch VoiceCapturePreflight.status() {
        case .unavailable:
            presentVoiceInputUnavailableBanner()
        case .needsAuthorization:
            requestVoiceCaptureAuthorizationAndStart()
        case .ready:
            presentVoiceRecordingSheet()
        }
    }

    private func requestVoiceCaptureAuthorizationAndStart() {
        AudioRecorderManager.requestSpeechPermission { speechGranted in
            guard speechGranted else {
                presentVoiceInputUnavailableBanner()
                return
            }

            AudioRecorderManager.requestMicrophonePermission { microphoneGranted in
                guard microphoneGranted else {
                    presentVoiceInputUnavailableBanner()
                    return
                }

                switch VoiceCapturePreflight.status() {
                case .ready:
                    presentVoiceRecordingSheet()
                case .unavailable, .needsAuthorization:
                    presentVoiceInputUnavailableBanner()
                }
            }
        }
    }

    private func presentVoiceRecordingSheet() {
        isShowingRecordingSheet = true

        do {
            try audioRecorder.startRecording()
            isRecordingVoice = true
        } catch {
            isShowingRecordingSheet = false
            isRecordingVoice = false
            presentVoiceInputUnavailableBanner()
        }
    }

    private func presentVoiceInputUnavailableBanner() {
        voiceUnavailableBannerDismissWorkItem?.cancel()

        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
            isVoiceUnavailableBannerVisible = true
        }

        let dismissWorkItem = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.25)) {
                isVoiceUnavailableBannerVisible = false
            }
        }
        voiceUnavailableBannerDismissWorkItem = dismissWorkItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: dismissWorkItem)
    }

    private func submitVoiceRecording() {
        guard !isTranscribingVoice else { return }

        guard let recordingURL = audioRecorder.stopRecording() else {
            isShowingRecordingSheet = false
            isRecordingVoice = false
            return
        }

        isRecordingVoice = false
        isTranscribingVoice = true

        SpeechFileTranscriptionBridge.transcribe(url: recordingURL) { result in
            defer {
                try? FileManager.default.removeItem(at: recordingURL)
            }

            processVoiceTranscriptionResult(result)
        }
    }

    private func processVoiceTranscriptionResult(_ result: Result<String, Error>) {
        isTranscribingVoice = false
        isShowingRecordingSheet = false

        let resolvedTranscript: String? = {
            if let simulatorTranscript = SimulatorVoiceMock.fallbackTranscript(for: result) {
                return simulatorTranscript
            }

            switch result {
            case .success(let transcript):
                let clean = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                return clean.isEmpty ? nil : clean
            case .failure:
                return nil
            }
        }()

        guard let resolvedTranscript, !resolvedTranscript.isEmpty else {
            switch result {
            case .success:
                appendAssistantMessage(String(localized: "assistant.voice_empty"), tone: .warning)
            case .failure:
                appendAssistantMessage(String(localized: "assistant.voice_transcription_failed"), tone: .warning)
            }
            return
        }

        injectUserMessageAndEvaluate(resolvedTranscript)
    }
}

// MARK: - Voice Recording Sheet

private struct VoiceRecordingSheet: View {
    @ObservedObject var recorder: AudioRecorderManager
    let isTranscribing: Bool
    let onSubmit: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Capsule()
                .fill(Color.secondary.opacity(0.35))
                .frame(width: 36, height: 5)
                .padding(.top, 10)

            if isTranscribing {
                ProgressView("assistant.voice_transcribing")
                    .font(.caption)
            } else {
                Text(recorder.isRecording
                    ? String(localized: "assistant.listening")
                    : String(localized: "assistant.voice_ready"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LiveAudioWaveformView(levels: recorder.meterLevels, isActive: recorder.isRecording && !isTranscribing)
                .padding(.horizontal, 24)

            Button(action: onSubmit) {
                Text("assistant.voice_done")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(Color.purple)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .disabled(isTranscribing)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - App Intents System Action Bridge

enum ABKIIntentBridge {
    @MainActor
    static func processSystemPhrase(_ phrase: String) throws -> Bool {
        let trimmedPhrase = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPhrase.isEmpty else { return false }

        let container = try ABKISystemModelAccess.makeSharedContainer()
        let context = container.mainContext

        guard let settings = try ABKISystemModelAccess.fetchUserSettings(from: context) else {
            return false
        }

        let expenseStreams = try context.fetch(FetchDescriptor<ExpenseStream>())
        let revenueStreams = try context.fetch(FetchDescriptor<RevenueStream>())

        let batchResult = AssistantNLPEngine.parseUserMessage(
            trimmedPhrase,
            currencySymbol: settings.selectedCurrencySymbol,
            offTopicTurnCount: 0,
            expenseStreams: expenseStreams,
            revenueStreams: revenueStreams,
            userSettings: settings,
            selectedMonth: ABKISystemModelAccess.currentMonthAnchor()
        )

        guard !batchResult.commits.isEmpty else { return false }

        for action in batchResult.commits {
            applySystemActionCommit(action, settings: settings, context: context)
        }

        return true
    }

    @MainActor
    private static func applySystemActionCommit(
        _ action: AssistantCommitAction,
        settings: UserProfileSettings,
        context: ModelContext
    ) {
        switch action {
        case .expense(let amount, let subcategory, let cadence, let frequency, let startDate, let sourcePhrase):
            let notePhrase = AssistantNLPEngine.aiSourcePhrase(
                for: subcategory,
                segmentPhrase: sourcePhrase,
                originalPhrase: sourcePhrase
            )
            let expense = ExpenseStream(
                mainCategory: subcategory.parentCategory,
                subCategory: subcategory.rawValue,
                amount: amount,
                cadence: cadence,
                frequency: frequency,
                startDate: startDate,
                endDate: nil,
                isAIGenerated: true,
                aiSourcePhrase: notePhrase
            )
            settings.attachExpenseStream(expense)
            context.insert(expense)

        case .revenue(let amount, let source, let cadence, let frequency, let startDate, let sourcePhrase):
            let revenue = RevenueStream(
                name: String(localized: "assistant.ai_entry_prefix \(source.localizedTitle)"),
                sourceType: source,
                grossAmount: amount,
                isTaxed: false,
                taxPercentage: 0.0,
                cadence: cadence,
                frequency: frequency,
                startDate: startDate,
                endDate: nil,
                isAIGenerated: true,
                aiSourcePhrase: sourcePhrase
            )
            settings.attachRevenueStream(revenue)
            context.insert(revenue)
        }

        try? context.save()
    }
}

// MARK: - Live Audio Waveform Visualizer

private struct LiveAudioWaveformView: View {
    let levels: [Float]
    let isActive: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 5) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.orange.opacity(isActive ? 0.85 : 0.45),
                                Color.pink.opacity(isActive ? 0.55 : 0.30),
                            ],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(width: 4, height: barHeight(for: level))
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
        .frame(height: 72)
    }

    private func barHeight(for level: Float) -> CGFloat {
        let clamped = CGFloat(min(max(level, 0.06), 1.0))
        return 10 + clamped * 54
    }
}

#Preview {
    @MainActor in
    AssistantChatView(
        userSettings: PreviewModelContainer.defaultSettings,
        selectedMonthDate: Date()
    )
    .modelContainer(PreviewModelContainer.shared)
}

import Foundation
import SwiftData

@Model
final class Vehicle {
    var uuid: UUID = UUID()
    var name: String = ""
    var brand: String = ""
    var modelName: String = ""
    /// Versão / motorização (ex.: 2.0 16v Flex Automático).
    var version: String = ""
    var year: Int = 0
    var plate: String = ""
    var initialOdometer: Int = 0
    var odometer: Int = 0
    var odometerUpdatedAt: Date = Date()
    var batteryChangedAt: Date?
    var fipeValue: Double = 0
    /// Alíquota do IPVA em % (varia por estado).
    var ipvaRate: Double = 4.0
    /// Limite de gastos por mês (0 = sem orçamento).
    var monthlyBudget: Double = 0
    /// Foto do carro (opcional), escolhida pela pessoa.
    @Attribute(.externalStorage) var photoData: Data?
    /// Capacidade do tanque em litros (0 = não informada).
    var tankCapacity: Double = 0
    /// Vencimentos do ano (para lembrar antes de vencer).
    var ipvaDueDate: Date?
    var licensingDueDate: Date?
    // Tabela FIPE automática (códigos da API pública)
    var fipeBrandCode: String = ""
    var fipeModelCode: String = ""
    var fipeYearCode: String = ""
    var fipeModelName: String = ""
    var fipeCode: String = ""
    var fipeReference: String = ""
    var fipeUpdatedAt: Date?
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \Expense.vehicle)
    var expenses: [Expense] = []

    @Relationship(deleteRule: .cascade, inverse: \FipeEntry.vehicle)
    var fipeHistory: [FipeEntry] = []

    init(name: String) {
        self.uuid = UUID()
        self.name = name
        self.createdAt = .now
        self.odometerUpdatedAt = .now
    }
}

// MARK: - Estatísticas

extension Vehicle {
    static var currentYear: Int { Calendar.current.component(.year, from: .now) }

    var subtitle: String {
        var parts: [String] = []
        let brandModel = [brand, modelName].filter { !$0.isEmpty }.joined(separator: " ")
        if !brandModel.isEmpty { parts.append(brandModel) }
        if year > 0 { parts.append(String(year)) }
        return parts.joined(separator: " · ")
    }

    var eyebrow: String {
        [brand.uppercased(), year > 0 ? String(year) : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var currentOdometer: Int {
        max(odometer, initialOdometer, expenses.compactMap(\.odometer).max() ?? 0)
    }

    var lastOdometerDate: Date {
        let expenseDates = expenses.filter { $0.odometer != nil }.map(\.date)
        return ([odometerUpdatedAt] + expenseDates).max() ?? odometerUpdatedAt
    }

    var distanceDriven: Int { max(0, currentOdometer - initialOdometer) }

    var totalSpent: Double { expenses.reduce(0) { $0 + $1.amount } }

    var costPerKm: Double? {
        guard distanceDriven > 0 else { return nil }
        return totalSpent / Double(distanceDriven)
    }

    var sortedExpenses: [Expense] { expenses.sorted { $0.date > $1.date } }

    var lastFuel: Expense? {
        expenses.filter { $0.category == .fuel }.max { $0.date < $1.date }
    }

    var monthTotal: Double {
        expenses
            .filter { Calendar.current.isDate($0.date, equalTo: .now, toGranularity: .month) }
            .reduce(0) { $0 + $1.amount }
    }

    /// Último preço por litro pago para um tipo de combustível (ex.: "Etanol").
    func lastFuelPrice(containing keyword: String) -> Double? {
        expenses
            .filter { $0.category == .fuel && $0.fuelType.localizedCaseInsensitiveContains(keyword) && $0.pricePerLiter != nil }
            .max { $0.date < $1.date }?
            .pricePerLiter
    }

    var lastService: Expense? {
        expenses.filter { $0.category == .maintenance }.max { $0.date < $1.date }
    }

    /// Consumo médio (km/l) pelo método tanque cheio → tanque cheio.
    var fuelEfficiency: Double? {
        let fills = expenses
            .filter { $0.category == .fuel && $0.odometer != nil && ($0.liters ?? 0) > 0 }
            .sorted { ($0.odometer ?? 0) < ($1.odometer ?? 0) }

        var totalKm = 0.0
        var totalLiters = 0.0
        var lastFullOdometer: Int?
        var litersSinceLastFull = 0.0

        for fill in fills {
            guard let km = fill.odometer, let liters = fill.liters else { continue }
            if let last = lastFullOdometer {
                // ignora registros sem avanço de km (km repetido ou digitado errado)
                guard km > last else { continue }
                litersSinceLastFull += liters
                if fill.isFullTank {
                    totalKm += Double(km - last)
                    totalLiters += litersSinceLastFull
                    lastFullOdometer = km
                    litersSinceLastFull = 0
                }
            } else if fill.isFullTank {
                lastFullOdometer = km
            }
        }
        guard totalLiters > 0, totalKm > 0 else { return nil }
        return totalKm / totalLiters
    }

    var monthlyAverage: Double {
        guard let first = expenses.map(\.date).min() else { return 0 }
        let months = (Calendar.current.dateComponents([.month], from: first.startOfMonth, to: Date().startOfMonth).month ?? 0) + 1
        return totalSpent / Double(max(months, 1))
    }

    // MARK: FIPE

    var isFipeLinked: Bool { !fipeYearCode.isEmpty }

    var sortedFipeHistory: [FipeEntry] { fipeHistory.sorted { $0.date < $1.date } }

    // MARK: Documentação

    var ipvaEstimate: Double? {
        guard fipeValue > 0, ipvaRate > 0 else { return nil }
        return fipeValue * ipvaRate / 100
    }

    func payment(_ category: ExpenseCategory, year: Int) -> Expense? {
        expenses
            .filter { $0.category == category && $0.effectiveYear == year }
            .max { $0.date < $1.date }
    }

    func paidObligations(year: Int) -> Int {
        [ExpenseCategory.ipva, .licensing].filter { payment($0, year: year) != nil }.count
    }

    func documentExpenses(year: Int) -> [Expense] {
        expenses.filter { $0.category.isDocument && $0.effectiveYear == year }
    }

    var fines: [Expense] {
        expenses.filter { $0.category == .fine }.sorted { $0.date > $1.date }
    }

    var unpaidFines: [Expense] { fines.filter { $0.fineStatus != .paid } }

    /// Pontos na CNH nos últimos 12 meses (multas com gravidade informada, exceto em recurso).
    var finePoints12Months: Int {
        let limit = Calendar.current.date(byAdding: .month, value: -12, to: .now) ?? .distantPast
        return fines
            .filter { $0.date >= limit && $0.fineStatus != .appeal }
            .compactMap { $0.fineSeverity?.points }
            .reduce(0, +)
    }

    /// Limite de pontos para suspensão: 40 sem gravíssima, 30 com uma, 20 com duas ou mais (12 meses).
    var finePointsLimit: Int {
        let limit = Calendar.current.date(byAdding: .month, value: -12, to: .now) ?? .distantPast
        let verySerious = fines.filter { $0.date >= limit && $0.fineSeverity == .verySerious && $0.fineStatus != .appeal }.count
        switch verySerious {
        case 0: return 40
        case 1: return 30
        default: return 20
        }
    }

    func dueDate(for category: ExpenseCategory) -> Date? {
        switch category {
        case .ipva: ipvaDueDate
        case .licensing: licensingDueDate
        default: nil
        }
    }

    var docsUpToDate: Bool { paidObligations(year: Vehicle.currentYear) == 2 }

    // MARK: Serviços

    var serviceReminders: [ServiceReminder] {
        let current = currentOdometer
        let withInterval = expenses.filter {
            $0.category == .maintenance && (($0.intervalKm ?? 0) > 0 || ($0.intervalMonths ?? 0) > 0)
        }
        let latest = Dictionary(grouping: withInterval) {
            $0.title.lowercased().trimmingCharacters(in: .whitespaces)
        }
        .compactMap { $0.value.max { $0.date < $1.date } }

        return latest
            .map { ServiceReminder(expense: $0, currentOdometer: current) }
            .sorted { lhs, rhs in
                if lhs.status != rhs.status { return lhs.status > rhs.status }
                return lhs.urgencyScore < rhs.urgencyScore
            }
    }

    var overallStatus: DueStatus {
        let worstService = serviceReminders.map(\.status).max() ?? .ok
        return max(worstService, docsUpToDate ? .ok : .soon)
    }

    // MARK: Bateria

    var batteryAgeMonths: Int? {
        guard let batteryChangedAt else { return nil }
        return Calendar.current.dateComponents([.month], from: batteryChangedAt, to: .now).month
    }

    /// Vida útil restante estimada (bateria dura ~36 meses).
    var batteryRemaining: Double? {
        guard let months = batteryAgeMonths else { return nil }
        return min(1, max(0, 1 - Double(months) / 36))
    }

    // MARK: Exportação

    var csv: String {
        var lines = ["Data;Categoria;Descrição;Local;Valor;Hodômetro (km);Litros;Observações"]
        for e in expenses.sorted(by: { $0.date < $1.date }) {
            let columns = [
                e.date.formatted(date: .numeric, time: .omitted),
                e.category.displayName,
                e.displayTitle,
                e.place,
                e.amount.decimalInput,
                e.odometer.map(String.init) ?? "",
                e.liters?.decimalInput ?? "",
                e.notes
            ].map { $0.replacingOccurrences(of: ";", with: ",").replacingOccurrences(of: "\n", with: " ") }
            lines.append(columns.joined(separator: ";"))
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Lembrete de serviço

struct ServiceReminder: Identifiable {
    let expense: Expense
    let dueKm: Int?
    let dueDate: Date?
    let kmRemaining: Int?
    let daysRemaining: Int?
    let status: DueStatus
    /// Quanto do intervalo já foi usado (0 = acabou de fazer, 1 = venceu).
    let progress: Double

    var id: PersistentIdentifier { expense.persistentModelID }

    init(expense: Expense, currentOdometer: Int) {
        self.expense = expense
        let calendar = Calendar.current

        var dueKm: Int?
        var kmRemaining: Int?
        if let interval = expense.intervalKm, interval > 0, let km = expense.odometer {
            dueKm = km + interval
            kmRemaining = km + interval - currentOdometer
        }

        var dueDate: Date?
        var daysRemaining: Int?
        if let months = expense.intervalMonths, months > 0,
           let date = calendar.date(byAdding: .month, value: months, to: expense.date) {
            dueDate = date
            daysRemaining = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: .now),
                to: calendar.startOfDay(for: date)
            ).day
        }

        var fractions: [Double] = []
        if let interval = expense.intervalKm, interval > 0, let km = expense.odometer {
            fractions.append(Double(currentOdometer - km) / Double(interval))
        }
        if let dueDate {
            let total = dueDate.timeIntervalSince(expense.date)
            if total > 0 { fractions.append(Date().timeIntervalSince(expense.date) / total) }
        }
        self.progress = max(0, fractions.max() ?? 0)

        let overdue = (kmRemaining.map { $0 <= 0 } ?? false) || (daysRemaining.map { $0 <= 0 } ?? false)
        let soon = (kmRemaining.map { $0 <= 1000 } ?? false) || (daysRemaining.map { $0 <= 30 } ?? false)

        self.dueKm = dueKm
        self.kmRemaining = kmRemaining
        self.dueDate = dueDate
        self.daysRemaining = daysRemaining
        self.status = overdue ? .overdue : (soon ? .soon : .ok)
    }

    /// Quanto menor, mais urgente (usado para ordenar).
    var urgencyScore: Double {
        let kmScore = kmRemaining.map { Double($0) / 1000 } ?? .infinity
        let dayScore = daysRemaining.map { Double($0) / 30 } ?? .infinity
        return min(kmScore, dayScore)
    }

    var title: String {
        expense.title.isEmpty ? "Serviço" : expense.title
    }

    var summary: String {
        var parts: [String] = []
        if let kmRemaining, let dueKm {
            parts.append(kmRemaining > 0 ? "em \(dueKm.km) (faltam \(kmRemaining.km))" : "passou \((-kmRemaining).km)")
        }
        if let daysRemaining, let dueDate {
            if daysRemaining > 0 {
                parts.append("até \(dueDate.formatted(date: .numeric, time: .omitted))")
            } else {
                parts.append(daysRemaining == 0 ? "vence hoje" : "venceu há \(-daysRemaining) dias")
            }
        }
        return parts.joined(separator: " · ")
    }
}

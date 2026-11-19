import Foundation
import SwiftData

@Model
final class Expense {
    var categoryRaw: String = ExpenseCategory.fuel.rawValue
    /// Nome do serviço, descrição da multa/seguro ou forma de pagamento do documento.
    var title: String = ""
    /// Posto, oficina ou local.
    var place: String = ""
    var amount: Double = 0
    var date: Date = Date()
    var odometer: Int?
    var liters: Double?
    var fuelType: String = ""
    var isFullTank: Bool = true
    /// Intervalo para o próximo serviço (manutenção).
    var intervalKm: Int?
    var intervalMonths: Int?
    /// Ano de referência para IPVA, licenciamento e demais documentos.
    var referenceYear: Int?
    var notes: String = ""
    @Attribute(.externalStorage) var receiptData: Data?
    /// Marca se há comprovante, sem precisar carregar a foto (listas mais leves).
    var hasReceiptStored: Bool = false
    // Multas
    var fineSeverityRaw: String = ""
    var fineStatusRaw: String = ""
    /// Número do auto de infração (opcional).
    var fineNumber: String = ""
    /// Vencimento (multa a pagar).
    var dueDate: Date?
    var vehicle: Vehicle?

    init(category: ExpenseCategory = .other, amount: Double = 0, date: Date = .now) {
        self.categoryRaw = category.rawValue
        self.amount = amount
        self.date = date
    }

    var category: ExpenseCategory {
        get { ExpenseCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var hasReceipt: Bool { hasReceiptStored }

    var fineSeverity: FineSeverity? {
        get { FineSeverity(rawValue: fineSeverityRaw) }
        set { fineSeverityRaw = newValue?.rawValue ?? "" }
    }

    /// Multas antigas (sem situação) contam como pagas.
    var fineStatus: FineStatus {
        get { FineStatus(rawValue: fineStatusRaw) ?? .paid }
        set { fineStatusRaw = newValue.rawValue }
    }

    func setReceipt(_ data: Data?) {
        receiptData = data
        hasReceiptStored = data != nil
    }

    var effectiveYear: Int {
        referenceYear ?? Calendar.current.component(.year, from: date)
    }

    var pricePerLiter: Double? {
        guard let liters, liters > 0 else { return nil }
        return amount / liters
    }

    var displayTitle: String {
        switch category {
        case .fuel:
            return fuelType.isEmpty ? "Abastecimento" : fuelType
        case .ipva, .licensing:
            return "\(category.displayName) \(effectiveYear)"
        default:
            return title.isEmpty ? category.displayName : title
        }
    }

    /// Título curto usado no diário de bordo.
    var logTitle: String {
        category == .fuel ? "Abastecimento" : displayTitle
    }

    var detailLine: String {
        var parts: [String] = []
        switch category {
        case .fuel:
            if let liters, liters > 0 {
                parts.append("\(liters.formatted(.number.precision(.fractionLength(1)))) L")
            }
            if !place.isEmpty { parts.append(place) }
        case .ipva, .licensing:
            parts.append(title.isEmpty ? "Pago em \(date.dayMonth)" : title)
        default:
            if !place.isEmpty { parts.append(place) }
        }
        if let odometer { parts.append(odometer.km) }
        if parts.isEmpty { parts.append(date.formatted(date: .abbreviated, time: .omitted)) }
        return parts.joined(separator: " · ")
    }
}

/// Gravidade da multa e os pontos na CNH (Código de Trânsito Brasileiro).
enum FineSeverity: String, CaseIterable, Identifiable {
    case light, medium, serious, verySerious
    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Leve"
        case .medium: "Média"
        case .serious: "Grave"
        case .verySerious: "Gravíssima"
        }
    }

    var points: Int {
        switch self {
        case .light: 3
        case .medium: 4
        case .serious: 5
        case .verySerious: 7
        }
    }
}

enum FineStatus: String, CaseIterable, Identifiable {
    case toPay, appeal, paid
    var id: String { rawValue }

    var title: String {
        switch self {
        case .toPay: "A pagar"
        case .appeal: "Em recurso"
        case .paid: "Paga"
        }
    }
}

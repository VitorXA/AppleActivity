import Foundation

enum CatalogCategory: String, CaseIterable, Identifiable, Hashable, Codable {
    case sweets = "Doces"
    case savory = "Salgados"
    case jewelry = "Bijuteria"
    case electronics = "Eletrônicos"
    case geek = "Cultura Geek"
    case other = "Outros"

    var id: Self { self }

    init(notionName: String?) {
        self = Self.allCases.first { category in
            guard let notionName else { return false }
            return category.rawValue.compare(
                notionName.trimmingCharacters(in: .whitespacesAndNewlines),
                options: [.caseInsensitive, .diacriticInsensitive]
            ) == .orderedSame
        } ?? .other
    }

    var image: String {
        switch self {
        case .sweets: "catalog-cookie"
        case .savory: "catalog-salgados"
        case .jewelry: "catalog-bijuteria"
        case .electronics: "catalog-eletronicos"
        case .geek: "catalog-geek"
        case .other: "catalog-brownie"
        }
    }
}

struct CatalogSeller: Hashable, Codable {
    let id: String?
    let name: String
    let course: String?
    let whatsapp: String?
    let instagram: String?
    let imageURL: URL?

    var imageAssetName: String? {
        id.map { "seller-\(CatalogProduct.normalizedID($0))" }
    }
}

struct CatalogProduct: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let category: CatalogCategory
    let launchedAt: Date
    let description: String?
    let price: Decimal?
    let seller: CatalogSeller?
    let imageURL: URL?

    var imageAssetName: String { "product-\(Self.normalizedID(id))" }

    static func normalizedID(_ id: String) -> String {
        id.replacingOccurrences(of: "-", with: "").lowercased()
    }

    func matches(_ search: String) -> Bool {
        [name, category.rawValue, description ?? ""].contains { $0.localizedStandardContains(search) }
    }
}

struct CatalogLaunches {
    // O dia comercial é o mesmo para todas as pessoas que consultam o catálogo.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Fortaleza") ?? .current
        return calendar
    }

    let products: [CatalogProduct]
    let isToday: Bool

    init(catalog: [CatalogProduct], now: Date, calendar: Calendar = Self.calendar) {
        let launched = catalog.filter { $0.launchedAt <= now }.sorted { $0.launchedAt > $1.launchedAt }
        guard let latest = launched.first else {
            products = []
            isToday = false
            return
        }
        products = launched.filter { calendar.isDate($0.launchedAt, inSameDayAs: latest.launchedAt) }
        isToday = calendar.isDate(latest.launchedAt, inSameDayAs: now)
    }

    static func parseDate(_ value: String, calendar: Calendar = Self.calendar) -> Date? {
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) {
            return date
        }
        if let date = try? Date.ISO8601FormatStyle().parse(value) {
            return date
        }
        guard value.count == 10 else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }
}

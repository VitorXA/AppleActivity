import Foundation

struct NotionService {
    enum NotionError: LocalizedError {
        case invalidID
        case badStatus(Int)
        case invalidPagination

        var errorDescription: String? {
            switch self {
            case .invalidID: "Verifique o identificador da fonte de dados ou da base no Notion."
            case .badStatus(401), .badStatus(403), .badStatus(404):
                "Verifique o acesso da integração à base do Notion."
            case .badStatus, .invalidPagination:
                "Não foi possível atualizar o catálogo. Tente novamente."
            }
        }
    }

    let token: String
    let dataSourceID: String
    let databaseID: String
    let session: URLSession

    init(
        token: String = NotionConfig.token,
        dataSourceID: String = NotionConfig.dataSourceID,
        databaseID: String = NotionConfig.databaseID,
        session: URLSession = .shared
    ) {
        self.token = token
        self.dataSourceID = dataSourceID
        self.databaseID = databaseID
        self.session = session
    }

    func fetchCatalog() async throws -> [CatalogProduct] {
        if token.isEmpty {
            return try CatalogSnapshot.load()
        }

        let useDataSources = !dataSourceID.isEmpty || databaseID.isEmpty
        let collectionID = useDataSources
            ? (dataSourceID.isEmpty ? NotionConfig.appleActivityProducts : dataSourceID)
            : databaseID
        let entries = try await query(collectionID, useDataSources: useDataSources)

        let sellerIDs = Set(entries.flatMap { $0.properties?["seller_id"]?.relation?.map(\.id) ?? [] })
        var sellerProfiles: [String: CatalogSeller] = [:]
        if !sellerIDs.isEmpty {
            sellerProfiles = try await fetchSellers(for: sellerIDs, useDataSources: useDataSources)
        }

        return entries.compactMap { $0.product(sellers: sellerProfiles) }
            .sorted { $0.launchedAt > $1.launchedAt }
    }

    private func fetchSellers(for ids: Set<String>, useDataSources: Bool) async throws -> [String: CatalogSeller] {
        // Falhas de acesso às bases relacionais não impedem a consulta dos produtos.
        let sellerRows = try? await queryDatabase(NotionConfig.appleActivitySellers, useDataSources: useDataSources)
        let contactRows = sellerRows == nil ? nil
            : try? await queryDatabase(NotionConfig.appleActivityContacts, useDataSources: useDataSources)
        try Task.checkCancellation()

        var contacts: [String: [String: String]] = [:]
        for row in contactRows ?? [] {
            guard let properties = row.properties,
                  let sellerID = properties["seller_id"]?.relation?.first?.id, ids.contains(sellerID),
                  let kind = properties["type"]?.text?.lowercased(),
                  let value = properties["contact"]?.text else { continue }
            contacts[sellerID, default: [:]][kind] = value
        }

        var sellers: [String: CatalogSeller] = [:]
        for row in sellerRows ?? [] where ids.contains(row.id) {
            guard let properties = row.properties, let name = properties["Nome"]?.text else { continue }
            let sellerContacts = contacts[row.id, default: [:]]
            sellers[row.id] = CatalogSeller(
                name: name,
                course: properties["course"]?.text,
                whatsapp: sellerContacts["whatsapp"],
                instagram: sellerContacts["instagram"]
            )
        }
        return sellers
    }

    private func queryDatabase(_ id: String, useDataSources: Bool) async throws -> [NotionEntry] {
        guard useDataSources else { return try await query(id, useDataSources: false) }
        let request = try makeRequest(resource: "databases", id: id, useDataSources: true)
        let database = try await send(request, decoding: NotionDatabase.self)
        guard let source = database.dataSources.first else { return [] }
        return try await query(source.id, useDataSources: true)
    }

    private func query(_ id: String, useDataSources: Bool) async throws -> [NotionEntry] {
        let resource = useDataSources ? "data_sources" : "databases"
        var request = try makeRequest(resource: resource, id: id, useDataSources: useDataSources, query: true)
        var body: [String: Any] = [
            "page_size": 100,
            "sorts": [["timestamp": "created_time", "direction": "descending"]]
        ]
        var rows: [NotionEntry] = []
        var ids: Set<String> = []
        var cursors: Set<String> = []
        while true {
            try Task.checkCancellation()
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let page = try await send(request, decoding: NotionResponse.self)
            for entry in page.results where ids.insert(entry.id).inserted {
                rows.append(entry)
            }
            guard page.hasMore else { return rows }
            guard let cursor = page.nextCursor, !cursor.isEmpty, cursors.insert(cursor).inserted else {
                throw NotionError.invalidPagination
            }
            body["start_cursor"] = cursor
        }
    }

    private func makeRequest(resource: String, id: String, useDataSources: Bool, query: Bool = false) throws -> URLRequest {
        let compactID = id.replacingOccurrences(of: "-", with: "")
        guard compactID.count == 32, compactID.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { throw NotionError.invalidID }

        let endpoint = ["v1", resource, compactID] + (query ? ["query"] : [])
        let url = endpoint.reduce(URL(string: "https://api.notion.com")!) { $0.appending(path: $1) }
        var request = URLRequest(url: url)
        request.httpMethod = query ? "POST" : "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(useDataSources ? "2025-09-03" : "2022-06-28", forHTTPHeaderField: "Notion-Version")
        if query { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return request
    }

    private func send<T: Decodable>(_ request: URLRequest, decoding _: T.Type) async throws -> T {
        for attempt in 0...2 {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if status == 200 { return try JSONDecoder().decode(T.self, from: data) }
            guard status == 429, attempt < 2 else { throw NotionError.badStatus(status) }
            let retry = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init) ?? 1
            try await Task.sleep(for: .seconds(max(1, min(retry, 15))))
        }
        throw NotionError.badStatus(429)
    }
}

private struct CatalogSnapshot {
    static func load() throws -> [CatalogProduct] {
        guard let url = Bundle.main.url(forResource: "CatalogSnapshot", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([CatalogProduct].self, from: Data(contentsOf: url))
    }
}

private struct NotionDatabase: Decodable {
    let dataSources: [Reference]
    enum CodingKeys: String, CodingKey { case dataSources = "data_sources" }
}

private struct NotionResponse: Decodable {
    let results: [NotionEntry]
    let hasMore: Bool
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case results
        case hasMore = "has_more"
        case nextCursor = "next_cursor"
    }
}

private struct Reference: Decodable { let id: String }

private struct NotionEntry: Decodable {
    let id: String
    let createdTime: String?
    let properties: [String: NotionProperty]?

    enum CodingKeys: String, CodingKey {
        case id, properties
        case createdTime = "created_time"
    }

    func product(sellers: [String: CatalogSeller]) -> CatalogProduct? {
        guard let properties,
              let name = (properties["product"] ?? properties["Nome"])?.text,
              let start = (properties["Data"] ?? properties["launch_date"])?.date?.start ?? createdTime,
              let launchedAt = CatalogLaunches.parseDate(start) else { return nil }

        let linkedSeller = (properties["seller_id"]?.relation?.first?.id).flatMap { sellers[$0] }
        let inlineSeller = properties["Vendedor"]?.text.map {
            CatalogSeller(
                name: $0,
                course: properties["Curso"]?.text,
                whatsapp: properties["WhatsApp"]?.text,
                instagram: properties["Instagram"]?.text
            )
        }
        return CatalogProduct(
            id: id,
            name: name,
            category: CatalogCategory(notionName: (properties["category"] ?? properties["Categoria"])?.text),
            launchedAt: launchedAt,
            description: (properties["description"] ?? properties["Descrição"])?.text,
            price: (properties["price"] ?? properties["Valor"])?.number,
            seller: linkedSeller ?? inlineSeller
        )
    }
}

private struct NotionProperty: Decodable {
    let title: [RichText]?
    let richText: [RichText]?
    let select: Choice?
    let status: Choice?
    let date: DateValue?
    let number: Decimal?
    let phoneNumber: String?
    let url: String?
    let relation: [Reference]?

    enum CodingKeys: String, CodingKey {
        case title, select, status, date, number, url, relation
        case richText = "rich_text"
        case phoneNumber = "phone_number"
    }

    struct RichText: Decodable {
        let plainText: String
        enum CodingKeys: String, CodingKey { case plainText = "plain_text" }
    }

    struct Choice: Decodable { let name: String }
    struct DateValue: Decodable { let start: String }

    var text: String? {
        let value = (title ?? richText)?.map(\.plainText).joined()
            ?? select?.name ?? status?.name ?? phoneNumber ?? url
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}

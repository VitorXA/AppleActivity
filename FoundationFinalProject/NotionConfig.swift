import Foundation

enum NotionConfig {
    // Defina o token no ambiente do esquema local do Xcode.
    static let token = environment("BEARER_TOKEN")
    static let databaseID = environment("NOTION_DATABASE_ID")
    static let dataSourceID = environment("NOTION_DATA_SOURCE_ID")
    static let appleActivityProducts = "497acf78-8e58-835c-8835-07130871a5c9"
    static let appleActivitySellers = "414acf78-8e58-80d4-8455-ee7b12bd98d4"
    static let appleActivityContacts = "414acf78-8e58-807b-9b3c-dfe0f9f3f0fd"

    private static func environment(_ key: String) -> String {
        ProcessInfo.processInfo.environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

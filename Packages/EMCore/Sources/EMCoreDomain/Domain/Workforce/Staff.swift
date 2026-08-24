public import Foundation

/// A staff member and their operational permissions.
public struct Staff: Codable, Sendable, Identifiable, Hashable {
    public let id: UUID
    public let name: String
    public let permissions: [String]
    public let active: Bool
}

#if DEBUG
public extension Staff {
    static let previewMario = Staff(
        id: UUID(), name: "Mario", permissions: ["cassa"], active: true
    )
    static let previewList = [
        previewMario,
        Staff(id: UUID(), name: "Giulia", permissions: ["sala"], active: true),
        Staff(id: UUID(), name: "Ahmed", permissions: ["cucina"], active: true),
    ]
}
#endif

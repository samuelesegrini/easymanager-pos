import EMLoyalty
import Foundation

/// La scheda di un cliente mentre la si scrive.
struct ProfileDraft: Equatable {
    var note = ""
    /// Le etichette come si digitano: separate da virgola.
    var tagText = ""
    var allergies = ""
    /// Il cliente ha detto adesso che le sue allergie si possono segnare.
    var consent = false
    private(set) var saved: CustomerProfile?

    init(_ profile: CustomerProfile? = nil) {
        saved = profile
        note = profile?.note ?? ""
        tagText = profile?.tags.joined(separator: ", ") ?? ""
        allergies = profile?.allergies ?? ""
    }

    var tags: [String] {
        var seen = Set<String>()
        return tagText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Un testo nuovo sulle allergie vuole un consenso nuovo: quello di prima
    /// valeva per quello che c'era scritto.
    var needsConsent: Bool {
        let text = allergies.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && text != saved?.allergies
    }

    var hasChanges: Bool {
        let before = ProfileDraft(saved)
        return note != before.note || tagText != before.tagText || allergies != before.allergies
    }

    var canSave: Bool { hasChanges && (!needsConsent || consent) }
}

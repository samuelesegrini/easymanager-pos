import Testing
import SwiftUI
@testable import EMDesignSystem

struct StatusTests {
    /// Il colore non è mai l'unico canale: chi non lo distingue legge la forma.
    /// Perché funzioni, forme uguali non devono capitare a ruoli diversi.
    @Test func everyRoleHasItsOwnShape() {
        let forme = EMStatusRole.allCases.map(EMPalette.forma)
        #expect(Set(forme.map(\.rawValue)).count == EMStatusRole.allCases.count)
    }

    @Test func theHighestPriorityStatusWins() {
        let occupato = EMStatus(role: .corso, symbol: "person.2.fill",
                                label: "Occupato", priority: 2)
        let alPasse = EMStatus(role: .richiamo, symbol: "bell.badge.fill",
                               label: "Da servire", priority: 3)
        let prenotato = EMStatus(role: .programmato, symbol: "calendar",
                                 label: "Prenotato", priority: 1)
        #expect(EMStatus.piuUrgente([occupato, alPasse, prenotato]) == alPasse)
        #expect(EMStatus.piuUrgente([occupato, prenotato]) == occupato)
        #expect(EMStatus.piuUrgente([]) == nil)
    }

    // A parita' di priorita' l'esito deve essere lo stesso a ogni chiamata:
    // un badge che cambia a ogni ridisegno e' peggio di uno sbagliato.
    @Test func tiesResolveTheSameWayEveryTime() {
        let a = EMStatus(role: .corso, symbol: "a", label: "A", priority: 1)
        let b = EMStatus(role: .attesa, symbol: "b", label: "B", priority: 1)
        #expect(EMStatus.piuUrgente([a, b]) == EMStatus.piuUrgente([a, b]))
        #expect(EMStatus.piuUrgente([a, b]) == a)
    }
}

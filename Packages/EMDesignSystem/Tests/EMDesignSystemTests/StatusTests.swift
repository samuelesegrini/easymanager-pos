import Testing
import SwiftUI
@testable import EMDesignSystem

struct StatusTests {
    /// Il colore non è mai l'unico canale: chi non lo distingue legge la forma.
    /// Perché funzioni, forme uguali non devono capitare a ruoli diversi.
    @Test func everyRoleHasItsOwnShape() {
        let forme = EMStatusRole.allCases.map(EMPalette.forma)
        #expect(Set(forme).count == EMStatusRole.allCases.count)
    }

    /// Casi dell'enum distinti non bastano: due casi diversi possono **disegnare
    /// la stessa cosa**, e allora il secondo canale non esiste.
    ///
    /// È già successo due volte scrivendo questo piano: `Capsule()` dentro il
    /// frame quadrato del badge è un cerchio esatto (sovrapposizione 1.000), e
    /// un ottagono regolare sta a 0.902 dal cerchio. Nessun test sui casi
    /// dell'enum poteva accorgersene. Qui si confrontano le **aree**: si
    /// campiona una griglia, si guarda quali punti cadono dentro ciascuna forma,
    /// e si misura l'intersezione sull'unione.
    @Test func noTwoShapesDrawTheSameThing() {
        let lato = 100
        let rect = CGRect(x: 0, y: 0, width: Double(lato), height: Double(lato))

        func areaCampionata(_ forma: EMStatusShape) -> Set<Int> {
            let path = forma.shape(cornerRadius: rect.width * 0.22).path(in: rect)
            var dentro: Set<Int> = []
            for i in 0..<lato {
                for j in 0..<lato {
                    let p = CGPoint(x: Double(i) + 0.5, y: Double(j) + 0.5)
                    if path.contains(p) { dentro.insert(i * lato + j) }
                }
            }
            return dentro
        }

        let aree = Dictionary(uniqueKeysWithValues:
            EMStatusShape.allCases.map { ($0, areaCampionata($0)) })

        // Nessuna forma può essere vuota: un path che non contiene niente
        // passerebbe ogni confronto di sovrapposizione senza disegnare nulla.
        for forma in EMStatusShape.allCases {
            #expect(aree[forma]!.count > lato * lato / 10, "\(forma) è quasi vuota")
        }

        let tutte = EMStatusShape.allCases
        for a in 0..<tutte.count {
            for b in (a + 1)..<tutte.count {
                let x = aree[tutte[a]]!, y = aree[tutte[b]]!
                let iou = Double(x.intersection(y).count) / Double(x.union(y).count)
                // 0.85 e non 0.88: un ettagono regolare sta a 0.869 dal cerchio,
                // cioè quasi quanto l'ottagono che questo test è nato per
                // bocciare. Con la soglia più alta, «un lato in più» avrebbe
                // rimesso dentro un cerchio travestito senza che niente
                // protestasse. La coppia peggiore fra le sette forme è 0.823.
                #expect(iou < 0.85, "\(tutte[a])/\(tutte[b]) si sovrappongono per \(iou)")
            }
        }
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

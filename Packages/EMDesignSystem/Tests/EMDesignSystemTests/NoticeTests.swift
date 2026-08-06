import Testing
@testable import EMDesignSystem

/// Le due regole di ``EMNotice`` che si provano senza costruire una view: quali
/// avvisi sparissero da soli, e come si confrontano due stati.
///
/// Il resto del componente — contrasto, layout, animazione — non ha un test
/// sensato qui: il contrasto è già provato da `PaletteTests` sui token che
/// `EMNotice` usa, e il resto è visivo, quindi le preview sono il controllo.
struct NoticeTests {
    /// Solo la conferma sparisce da sola: un errore lasciato sparire mentre si
    /// guarda altrove è un avviso perso, non uno letto.
    @Test func onlyConfirmationDismissesItself() {
        for kind in EMNoticeKind.allCases {
            #expect(kind.sparisceDaSolo == (kind == .conferma),
                    "\(kind) non doveva sparire da solo")
        }
    }

    /// `EMNoticeState.==` ignora `id` di proposito: due notice con lo stesso
    /// contenuto devono confrontare uguali, o l'overlay ritriggera
    /// l'animazione ogni volta che lo stato viene semplicemente ricreato con lo
    /// stesso contenuto. Se qualcuno la sostituisse con l'uguaglianza
    /// sintetizzata, `id` tornerebbe a contare e questo test lo direbbe.
    @Test func equalityIgnoresIdButNotContent() {
        let a = EMNoticeState(.errore, "Stampa fallita")
        let b = EMNoticeState(.errore, "Stampa fallita")
        #expect(a.id != b.id)
        #expect(a == b)

        #expect(a != EMNoticeState(.avviso, "Stampa fallita"))
        #expect(a != EMNoticeState(.errore, "Altro testo"))

        let conAzione = EMNoticeState(.errore, "Stampa fallita",
                                      azione: EMNoticeAction(title: "Ristampa"))
        #expect(a != conAzione)

        let stessaAzione = EMNoticeState(.errore, "Stampa fallita",
                                         azione: EMNoticeAction(title: "Ristampa"))
        #expect(conAzione == stessaAzione)

        let azioneDisabilitata = EMNoticeState(.errore, "Stampa fallita",
                                               azione: EMNoticeAction(title: "Ristampa", disabled: true))
        #expect(conAzione != azioneDisabilitata)
    }
}

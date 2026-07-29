import Foundation
import Testing
import EMCore
@testable import EMKitchenDisplay

/// Il passe non deve mai fallire in silenzio (spec §10).
///
/// Regressione della review trasversale: `advance` usava `try?` e la board non
/// aveva un canale d'errore, quindi il cuoco toccava «pronta», la scrittura
/// falliva e la riga tornava com'era senza dire niente.
///
/// Non serve un database: basta un client puntato su una porta dove non risponde
/// nessuno — è esattamente lo scenario "rete giù durante il servizio".
@MainActor
struct KitchenErrorChannelTests {
    // ponytail: la suite costa ~11s perché supabase-swift ritenta prima di
    // arrendersi, e il timeout non è configurabile dall'esterno senza reggere una
    // sessione custom. Si paga: è il prezzo per provare davvero il percorso d'errore.
    private func unreachableBoard() -> KitchenBoard {
        let client = SupabaseClient(supabaseURL: URL(string: "http://127.0.0.1:1")!,
                                    supabaseKey: "chiave-finta")
        return KitchenBoard(client: client, department: "cucina")
    }

    @Test func aFailedRefreshSaysSoInsteadOfPretendingTheBoardIsEmpty() async {
        let board = unreachableBoard()
        await board.load()
        #expect(board.lastError != nil)
        #expect(board.lines.isEmpty)          // non inventa righe
    }

    @Test func aTapThatDidNotWorkNamesTheDishThatDidNotMove() async {
        let board = unreachableBoard()
        let line = KitchenLine.preview("Frittura", status: .inviata)
        await board.advance(line)
        let error = try? #require(board.lastError)
        // Il messaggio dice QUALE piatto non è stato aggiornato: al passe ci sono
        // dieci righe, "errore" e basta non aiuterebbe.
        #expect(error?.contains("Frittura") == true)
    }

    @Test func dismissingClearsTheMessage() async {
        let board = unreachableBoard()
        await board.load()
        #expect(board.lastError != nil)
        board.dismissError()
        #expect(board.lastError == nil)
    }
}

import EMDesignSystem
import EMOrderTaking

// I fallimenti dei pacchetti headless non sanno dirsi: dalla 0.1 non dipendono
// piu' dal design system. Le parole le mette l'app, che e' il compositore, come
// fa per gli stati in StatusMapping.

extension OrderTakingDataFailure: @retroactive FallimentoLeggibile {
    public var esito: EsitoDiPersistenza {
        switch self {
        case .unavailable: .serverNonRaggiungibile
        case .mutationMayHaveCommitted: .esitoIncerto
        case .unauthorized: .sessioneScaduta
        case .invalidResponse: .rispostaNonValida
        case .rejected(let code): .rifiutata(code)
        }
    }

    public var displayMessage: String { esito.displayMessage }
}

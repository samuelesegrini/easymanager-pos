internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

/// Ripartisce uno sconto di conto fra più basi imponibili, in proporzione al peso
/// di ciascuna, restituendo quote intere che sommano **esattamente** allo sconto.
///
/// Serve perché uno sconto su tutto il conto non è uno sconto su un'aliquota: se
/// un conto ha 30,00 € di cucina al 10% e 10,00 € di bibite al 22%, uno sconto di
/// 4,00 € abbatte 3,00 € di base al 10% e 1,00 € di base al 22%. Metterlo tutto su
/// un reparto solo dichiarerebbe l'IVA sbagliata su entrambe le aliquote.
///
/// L'esattezza della somma non è un vezzo: il documento passa da
/// ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``,
/// che rifiuta di battere uno scontrino in cui i pagamenti non pareggiano il
/// totale. Un centesimo perso nell'arrotondamento è un'emissione che fallisce a
/// conto già incassato.
///
/// Il resto si assegna col metodo del **resto più alto**: si dà a ciascuno la sua
/// parte intera, poi i centesimi avanzati vanno a chi ha la frazione maggiore. A
/// parità di frazione vince l'indice più basso, così il risultato è deterministico
/// e i test non dipendono dall'ordine di iterazione di un dizionario.
///
/// - Parameters:
///   - discount: Lo sconto da ripartire. Se supera il totale dei pesi viene
///     limitato a quello: non si sconta più di quanto si vende.
///   - weights: Le basi su cui ripartire, nell'ordine in cui vanno restituite.
/// - Returns: Una quota per peso, nello stesso ordine, di somma pari allo sconto
///   applicato. Nessuna quota supera mai il proprio peso.
func distributeDiscount(_ discount: Money, over weights: [Money]) -> [Money] {
    guard !weights.isEmpty else { return [] }

    let totale = weights.reduce(Money.zero, addMoney)
    guard totale > .zero, discount > .zero else {
        return Array(repeating: .zero, count: weights.count)
    }
    // Non si sconta più di quanto si vende: oltre il totale, lo sconto è il totale.
    let daRipartire = min(discount, totale)

    // Parte intera di ciascuna quota, e frazione avanzata, senza mai costruire il
    // prodotto in un `Int`: `sconto * peso` sfonda i 64 bit molto prima di quanto
    // sembri, e qui i fattori arrivano entrambi dal conto.
    var quote: [Money] = []
    var frazioni: [(indice: Int, resto: Int)] = []
    var assegnato = 0
    quote.reserveCapacity(weights.count)
    frazioni.reserveCapacity(weights.count)

    for (indice, peso) in weights.enumerated() {
        guard peso > .zero else {
            quote.append(.zero)
            continue
        }
        let prodotto = daRipartire.cents.multipliedFullWidth(by: peso.cents)
        // Il quoziente sta sempre in un `Int`: vale al più `peso`, perché
        // `daRipartire <= totale`. La divisione a doppia larghezza non trappola.
        let (intera, resto) = totale.cents.dividingFullWidth(prodotto)
        quote.append(Money(cents: intera))
        frazioni.append((indice, resto))
        assegnato += intera
    }

    // I centesimi avanzati vanno a chi ha il resto più grande; a parità, a chi
    // viene prima. Sono al più `weights.count - 1`, quindi il ciclo è corto.
    var avanzo = daRipartire.cents - assegnato
    for (indice, _) in frazioni.sorted(by: { ($0.resto, -$0.indice) > ($1.resto, -$1.indice) }) {
        guard avanzo > 0 else { break }
        // Una quota non può superare la propria base: sconterebbe più di quanto
        // quella riga vale, e la base imponibile andrebbe negativa.
        guard quote[indice] < weights[indice] else { continue }
        quote[indice] = addMoney(quote[indice], Money(cents: 1))
        avanzo -= 1
    }

    return quote
}

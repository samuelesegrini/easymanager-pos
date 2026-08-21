/// I parametri di una RPC, con i nomi derivati dagli identificatori.
///
/// Scrivere il dizionario a mano permette un errore che né il compilatore né
/// PostgREST prendono: la chiave giusta accanto al valore sbagliato.
///
/// ```swift
/// RPCParams(["p_order_id": staffId])   // compila, gira, sbaglia ordine
/// ```
///
/// In `record_payment` quello significa registrare un incasso sul conto di
/// qualcun altro. Qui la chiave **viene dall'identificatore**, quindi non può
/// più divergere dal valore, e un refuso nel nome Swift è un errore di
/// compilazione invece che un incasso perso.
///
/// ```swift
/// #rpcParams(orderId, amountCents, staffId)
/// // -> RPCParams(["p_order_id": orderId, "p_amount_cents": amountCents,
/// //               "p_staff_id": staffId])
/// ```
///
/// Un argomento che non è un identificatore semplice — una conversione di
/// data, una chiamata — **deve** portare l'etichetta, che diventa il nome del
/// parametro. È l'unico modo onesto: da un'espressione qualsiasi non si può
/// dedurre come il database chiama quella cosa.
///
/// ```swift
/// #rpcParams(id, startsAt: Self.iso.format(inizio), tz: fuso)
/// // -> RPCParams(["p_id": id, "p_starts_at": Self.iso.format(inizio),
/// //               "p_tz": fuso])
/// ```
///
/// - Returns: Un ``RPCParams`` pronto per `client.rpc(_:params:)`.
///
/// - Note: ``RPCParams`` vive in questo pacchetto e non in EMCore per una
///   ragione tecnica, non estetica: una macro deve **dichiarare** il tipo che
///   produce, e non può nominare un tipo del pacchetto che la importa senza
///   creare un ciclo. Il tipo e la macro che lo costruisce stanno insieme.
@freestanding(expression)
public macro rpcParams(_ argomenti: Any?...) -> RPCParams =
    #externalMacro(module: "EMMacrosPlugin", type: "RPCParamsMacro")

/// Numero di quote per uno split alla romana.
///
/// Accetta solo interi letterali positivi, così valori impossibili come `0` o
/// `-1` diventano errori di compilazione quando sono scritti nel codice.
@freestanding(expression)
public macro splitWays(_ ways: Int) -> Int =
    #externalMacro(module: "EMMacrosPlugin", type: "SplitWaysMacro")

/// Aliquota IVA percentuale.
///
/// Le aliquote italiane comuni per ristorazione (`4`, `10`, `22`) passano senza
/// rumore; valori diversi compilano con un warning perché possono essere corretti
/// solo se il profilo fiscale della sede li prevede.
@freestanding(expression)
public macro vatRate(_ rate: Double) -> Double =
    #externalMacro(module: "EMMacrosPlugin", type: "VatRateMacro")

/// Tariffa di coperto in centesimi.
///
/// Accetta solo interi letterali non negativi.
@freestanding(expression)
public macro coverCharge(cents: Int) -> Int =
    #externalMacro(module: "EMMacrosPlugin", type: "CoverChargeMacro")

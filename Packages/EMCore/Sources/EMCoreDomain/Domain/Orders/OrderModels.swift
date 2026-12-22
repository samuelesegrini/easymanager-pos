public import Foundation

/// Il canale attraverso cui arriva un ordine.
public enum OrderChannel: String, Codable, Sendable, CaseIterable {
    /// Consumo al tavolo.
    case sala
    /// Asporto.
    case asporto
    /// Consegna a domicilio.
    case delivery
}

/// Lo stato del ciclo di vita di un ordine.
public enum OrderStatus: String, Codable, Sendable, CaseIterable {
    /// Conto in corso.
    case aperto
    /// Conto chiuso e incassato.
    case chiuso
    /// Ordine annullato.
    case annullato
}

/// Un ordine (il conto di un tavolo o di un asporto), con le sue righe in ``OrderLine``.
public struct Order: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il tavolo servito, per gli ordini in ``OrderChannel/sala``; `nil` per asporto e delivery.
    public let tableId: UUID?
    /// Il canale dell'ordine.
    public let channel: OrderChannel
    /// Il numero di coperti.
    public let covers: Int
    /// La tariffa di coperto, in centesimi, **congelata all'apertura** dalla sala
    /// del tavolo: ritoccare il coperto della sala a servizio iniziato non
    /// riscrive i conti già aperti. `0` per asporto, delivery e sale senza
    /// coperto. Il dovuto è ``covers`` × questo valore.
    ///
    /// Arrivata con la migrazione `00014`: assente significa zero.
    public private(set) var coverChargeCents: Int
    /// Il membro del personale che ha aperto l'ordine.
    public let waiterId: UUID?
    /// Il ``PriceList`` con cui l'ordine è nato, **congelato all'apertura**:
    /// cambiare listino a metà servizio non riprezza le righe già inviate.
    /// `nil` per gli ordini nati prima dei listini e per chi vende ai prezzi
    /// di menù.
    public let priceListId: UUID?
    /// Lo stato corrente dell'ordine.
    public let status: OrderStatus
    /// Il cliente a cui il conto è intestato quando è stato lasciato in
    /// sospeso; `nil` per tutti gli altri.
    ///
    /// Un ordine ``OrderStatus/chiuso`` con questo campo valorizzato e i
    /// pagamenti sotto il totale **è** un sospeso: non c'è uno stato apposta,
    /// è la combinazione che lo definisce.
    public let settledCustomerId: UUID?
    /// L'istante di apertura.
    public let openedAt: Date
    /// L'istante di chiusura, quando l'ordine è chiuso.
    public let closedAt: Date?
    /// Lo sconto manuale applicato all'intero conto, in centesimi. Mai negativo.
    ///
    /// Abbatte il dovuto: `record_payment` lo sottrae prima di decidere se il
    /// conto è coperto. Vive sull'ordine e non sulla riga perché è uno sconto di
    /// conto — sul documento commerciale si ripartisce fra i reparti IVA in
    /// proporzione a quanto ciascuno pesa, altrimenti l'IVA dichiarata su un
    /// conto ad aliquote miste sarebbe sbagliata.
    ///
    /// Arrivata con la migrazione `00033`: assente significa zero.
    public private(set) var discountCents: Int
    /// La mancia incassata sul conto, in centesimi. Mai negativa.
    ///
    /// **Non è un corrispettivo**: non compare sul documento commerciale, non
    /// genera IVA e non entra fra i pagamenti dell'ordine — quelli devono
    /// pareggiare il totale fiscale, e una mancia lì dentro farebbe rifiutare
    /// l'emissione. Viaggia accanto al conto, non dentro.
    ///
    /// Arrivata con la migrazione `00033`: assente significa zero.
    public private(set) var tipCents: Int

    private enum CodingKeys: String, CodingKey {
        case id, tableId, channel, covers, coverChargeCents, waiterId, priceListId
        case status, settledCustomerId, openedAt, closedAt, discountCents, tipCents
    }

    /// Costruisce un ordine da valori espliciti.
    ///
    /// Esiste perché un consumatore che vuole provare la propria cassa non
    /// debba scrivere a mano il JSON che il database produrrebbe: un valore di
    /// dominio si costruisce, non si decodifica.
    public init(
        id: UUID,
        tableId: UUID?,
        channel: OrderChannel,
        covers: Int,
        coverChargeCents: Int = 0,
        waiterId: UUID? = nil,
        priceListId: UUID? = nil,
        status: OrderStatus,
        settledCustomerId: UUID? = nil,
        openedAt: Date,
        closedAt: Date? = nil,
        discountCents: Int = 0,
        tipCents: Int = 0
    ) {
        self.id = id
        self.tableId = tableId
        self.channel = channel
        self.covers = covers
        self.coverChargeCents = coverChargeCents
        self.waiterId = waiterId
        self.priceListId = priceListId
        self.status = status
        self.settledCustomerId = settledCustomerId
        self.openedAt = openedAt
        self.closedAt = closedAt
        self.discountCents = discountCents
        self.tipCents = tipCents
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        tableId = try container.decodeIfPresent(UUID.self, forKey: .tableId)
        channel = try container.decode(OrderChannel.self, forKey: .channel)
        covers = try container.decode(Int.self, forKey: .covers)
        coverChargeCents = try container.decodeIfPresent(Int.self, forKey: .coverChargeCents) ?? 0
        waiterId = try container.decodeIfPresent(UUID.self, forKey: .waiterId)
        priceListId = try container.decodeIfPresent(UUID.self, forKey: .priceListId)
        status = try container.decode(OrderStatus.self, forKey: .status)
        settledCustomerId = try container.decodeIfPresent(UUID.self, forKey: .settledCustomerId)
        openedAt = try container.decode(Date.self, forKey: .openedAt)
        closedAt = try container.decodeIfPresent(Date.self, forKey: .closedAt)
        discountCents = try container.decodeIfPresent(Int.self, forKey: .discountCents) ?? 0
        tipCents = try container.decodeIfPresent(Int.self, forKey: .tipCents) ?? 0
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(tableId, forKey: .tableId)
        try container.encode(channel, forKey: .channel)
        try container.encode(covers, forKey: .covers)
        try container.encode(coverChargeCents, forKey: .coverChargeCents)
        try container.encodeIfPresent(waiterId, forKey: .waiterId)
        try container.encodeIfPresent(priceListId, forKey: .priceListId)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(settledCustomerId, forKey: .settledCustomerId)
        try container.encode(openedAt, forKey: .openedAt)
        try container.encodeIfPresent(closedAt, forKey: .closedAt)
        try container.encode(discountCents, forKey: .discountCents)
        try container.encode(tipCents, forKey: .tipCents)
    }

}

/// Una variante scelta su una riga d'ordine, con il suo scarto di prezzo.
///
/// La controparte «congelata» di ``MenuItem/Variant``: copia nome e scarto al
/// momento dell'ordine, così un ritocco successivo al listino non cambia i conti
/// già battuti.
public struct OrderVariant: Codable, Sendable, Equatable, Hashable {
    /// L'etichetta della variante.
    public let name: String
    /// Lo scarto di prezzo in centesimi applicato alla riga.
    public let priceDeltaCents: Int

    /// Crea una variante d'ordine.
    public init(name: String, priceDeltaCents: Int) {
        self.name = name
        self.priceDeltaCents = priceDeltaCents
    }

}

/// L'avanzamento di una riga d'ordine dalla presa al servizio.
public enum OrderLineStatus: String, Codable, Sendable, CaseIterable {
    /// Inviata alla cucina o al bar.
    case inviata
    /// Presa in carico e in preparazione.
    case inPreparazione = "in_preparazione"
    /// Pronta al passe.
    case pronta
    /// Servita al tavolo.
    case servita
}

/// Una riga di un ordine già salvato a database: un piatto con quantità, varianti e stato.
///
/// È la versione autorevole restituita dal server dopo l'invio; la controparte
/// «in bozza», ancora modificabile in sala, è `EMOrderTaking.OrderDraft.DraftLine`.
public struct OrderLine: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// L'``Order`` a cui la riga appartiene.
    public let orderId: UUID
    /// Il ``MenuItem`` ordinato.
    public let menuItemId: UUID
    /// Il nome del piatto, copiato al momento dell'ordine.
    public let itemName: String
    /// Il prezzo unitario in centesimi, varianti incluse, copiato al momento dell'ordine.
    public let unitPriceCents: Int
    /// Il reparto di produzione, che indirizza la comanda alla stampante.
    public let department: String
    /// L'aliquota IVA in **percentuale** (`10.0` per il 10%), congelata sulla
    /// riga al momento dell'invio. Mai come frazione: vedi ``AliquotaIVA``.
    @AliquotaIVA public private(set) var vatRate: Double
    /// Il numero di unità ordinate.
    public let quantity: Int
    /// Le varianti scelte per questa riga.
    public let variants: [OrderVariant]
    /// Una nota libera per la cucina, se presente.
    public let note: String?
    /// La portata (1ª, 2ª, dessert…), per raggruppare la comanda.
    public let course: Int
    /// Lo stato di avanzamento della riga.
    public let status: OrderLineStatus
    /// L'istante in cui la riga è stata creata.
    public let createdAt: Date
    /// La riga contenitore, se questa è una scelta dentro un menù composto.
    /// `nil` per una riga normale. Una figlia vale `0`: il prezzo sta tutto sul
    /// contenitore.
    public let parentLineId: UUID?
    /// `true` finché la sala non chiama la portata di questa riga (`00046`);
    /// `nil` da un database che non conosce ancora le portate.
    public let held: Bool?

    public init(
        id: UUID,
        orderId: UUID,
        menuItemId: UUID,
        itemName: String,
        unitPriceCents: Int,
        department: String,
        vatRate: Double = 0,
        quantity: Int,
        variants: [OrderVariant],
        note: String?,
        course: Int,
        status: OrderLineStatus,
        createdAt: Date,
        parentLineId: UUID? = nil,
        held: Bool? = nil
    ) {
        self.id = id
        self.orderId = orderId
        self.menuItemId = menuItemId
        self.itemName = itemName
        self.unitPriceCents = unitPriceCents
        self.department = department
        self.vatRate = vatRate
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.course = course
        self.status = status
        self.createdAt = createdAt
        self.parentLineId = parentLineId
        self.held = held
    }

}

/// Una riga viva vista dal Kitchen Display: la riga d'ordine più il contesto che
/// serve al passe (tavolo, canale, apertura). Sola lettura dalla vista
/// `kitchen_lines`, che esclude già le righe servite e gli ordini chiusi.
public struct KitchenLine: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// L'``Order`` a cui la riga appartiene: è anche la chiave del "ticket".
    public let orderId: UUID
    /// Il nome del piatto, congelato al momento dell'ordine.
    public let itemName: String
    /// Il numero di unità.
    public let quantity: Int
    /// Le varianti scelte per la riga.
    public let variants: [OrderVariant]
    /// La nota libera per la cucina, se presente.
    public let note: String?
    /// Il reparto di produzione: è il filtro della board.
    public let department: String
    /// La portata (1ª, 2ª, dessert…).
    public let course: Int
    /// Lo stato di avanzamento.
    public let status: OrderLineStatus
    /// L'istante in cui la riga è stata inviata: la base dell'età/escalation.
    public let createdAt: Date
    /// Il canale dell'ordine (sala/asporto/delivery).
    public let channel: OrderChannel
    /// L'apertura dell'ordine, per l'età del ticket.
    public let orderOpenedAt: Date
    /// Il nome del tavolo, se l'ordine è al tavolo; `nil` per asporto/delivery.
    public let tableName: String?
    /// La riga contenitore, se questa è una scelta dentro un menù composto: la
    /// board la mostra rientrata sotto il suo menù.
    public let parentLineId: UUID?
    /// L'istante in cui la portata è partita per la cucina: da qui si conta
    /// l'attesa. `nil` finché la sala non la chiama.
    public let firedAt: Date?
    /// `true` finché la sala non chiama la portata; `nil` da un database che non
    /// conosce ancora le portate.
    public let held: Bool?

    public init(id: UUID, orderId: UUID, itemName: String, quantity: Int,
                variants: [OrderVariant], note: String?, department: String,
                course: Int, status: OrderLineStatus, createdAt: Date,
                channel: OrderChannel, orderOpenedAt: Date, tableName: String?,
                parentLineId: UUID? = nil, firedAt: Date? = nil, held: Bool? = nil) {
        self.id = id
        self.orderId = orderId
        self.itemName = itemName
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.department = department
        self.course = course
        self.status = status
        self.createdAt = createdAt
        self.channel = channel
        self.orderOpenedAt = orderOpenedAt
        self.tableName = tableName
        self.parentLineId = parentLineId
        self.firedAt = firedAt
        self.held = held
    }

}

/// Una riga d'ordine da inviare al server: il minimo indispensabile per crearla.
///
/// A differenza di ``OrderLine`` non porta id, prezzo o stato — quelli li assegna
/// il database — ma solo cosa ha scelto il cliente. È il payload di
/// ``Orders/submitOrder(submissionId:tableId:covers:waiterId:lines:)``.
public struct NewOrderLine: Codable, Sendable, Equatable {
    /// Il ``MenuItem`` ordinato.
    public let menuItemId: UUID
    /// Il numero di unità.
    public let quantity: Int
    /// Le varianti scelte.
    public let variants: [OrderVariant]
    /// Una nota libera per la cucina, se presente.
    public let note: String?
    /// La portata di appartenenza.
    public let course: Int
    /// Il nome concordato per questa riga soltanto; `nil` se vale il listino.
    public let nameOverride: String?
    /// Il prezzo concordato per questa riga soltanto, in centesimi; `nil` se
    /// vale il listino.
    ///
    /// Il server accetta questo campo solo da chi ha il permesso `prezzo_libero`
    /// e risponde `42501` a chi non ce l'ha: la decisione non è del client.
    public let priceOverrideCents: Int?
    /// Le scelte fatte su un menù composto; vuoto per un piatto normale.
    ///
    /// Il server le rivalida e ricalcola il supplemento da sé (`combo_delta`):
    /// quello che parte da qui è *cosa* è stato scelto, non quanto costa.
    public let choices: [ComboChoice]

    /// Crea una riga d'ordine da inviare.
    /// - Parameters:
    ///   - menuItemId: Il piatto ordinato.
    ///   - quantity: Il numero di unità.
    ///   - variants: Le varianti scelte; vuoto di default.
    ///   - note: Una nota per la cucina; `nil` di default.
    ///   - course: La portata; `1` di default.
    ///   - nameOverride: Il nome concordato; `nil` di default.
    ///   - priceOverrideCents: Il prezzo concordato in centesimi; `nil` di default.
    ///   - choices: Le scelte di un menù composto; vuoto di default.
    public init(menuItemId: UUID, quantity: Int,
                variants: [OrderVariant] = [], note: String? = nil,
                course: Int = 1, nameOverride: String? = nil,
                priceOverrideCents: Int? = nil,
                choices: [ComboChoice] = []) {
        self.menuItemId = menuItemId
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.course = course
        self.nameOverride = nameOverride
        self.priceOverrideCents = priceOverrideCents
        self.choices = choices
    }

    // Gli opzionali nil restano FUORI dal JSON (`encodeIfPresent` sintetizzato),
    // ed è quel che serve: `submit_order` attiva il controllo del permesso solo
    // se `price_override_cents` arriva come numero. Mandare `null` esplicito
    // non cambierebbe l'esito ma allargherebbe il payload di ogni riga.
}

#if DEBUG
public extension Room {
    static let previewSala = Room(id: UUID(), name: "Sala", sort: 0)
    static let previewDehors = Room(id: UUID(), name: "Dehors", sort: 1)
}

public extension TableStatus {
    /// Tavolo finto: `occupied` decide da solo coperti e apertura, così una
    /// preview non può descrivere un tavolo libero ma con 4 coperti a bordo.
    static func preview(_ name: String, seats: Int, occupied: Bool,
                        covers: Int? = nil, room: UUID = Room.previewSala.id,
                        isCounter: Bool = false) -> TableStatus {
        TableStatus(
            tableId: UUID(), roomId: room, name: name, seats: seats,
            posX: 0, posY: 0, shape: "square",
            orderId: occupied ? UUID() : nil,
            covers: occupied ? (covers ?? seats) : nil,
            openedAt: occupied ? Date() : nil, occupied: occupied,
            isCounter: isCounter)
    }

    static let previewMix: [TableStatus] = [
        .preview("1", seats: 2, occupied: false),
        .preview("2", seats: 4, occupied: true, covers: 3),
        .preview("3", seats: 4, occupied: false),
        .preview("4", seats: 6, occupied: true, covers: 6),
        .preview("5", seats: 2, occupied: false),
    ]
}

public extension KitchenLine {
    /// Una riga finta per le preview della board. `ageSeconds` sposta la creazione
    /// indietro nel tempo così l'escalation cromatica si vede senza aspettare.
    static func preview(_ item: String, qty: Int = 1,
                        status: OrderLineStatus = .inviata, course: Int = 1,
                        ageSeconds: TimeInterval = 0, table: String? = "12",
                        note: String? = nil, department: String = "cucina",
                        order: UUID = UUID(), parent: UUID? = nil) -> KitchenLine {
        KitchenLine(id: UUID(), orderId: order, itemName: item, quantity: qty,
                    variants: [], note: note, department: department, course: course,
                    status: status, createdAt: Date(timeIntervalSinceNow: -ageSeconds),
                    channel: .sala, orderOpenedAt: Date(timeIntervalSinceNow: -ageSeconds),
                    tableName: table, parentLineId: parent)
    }

    /// Un mix pensato per le preview: due tavoli, stati e attese diverse.
    static let previewList: [KitchenLine] = {
        let t12 = UUID(), t7 = UUID()
        return [
            .preview("Margherita", qty: 2, status: .inviata, ageSeconds: 30, table: "12", order: t12),
            .preview("Diavola", status: .inPreparazione, ageSeconds: 520, table: "12",
                     note: "poco piccante", order: t12),
            .preview("Frittura", qty: 3, status: .inviata, course: 1, ageSeconds: 950, table: "7", order: t7),
            .preview("Tiramisù", status: .pronta, course: 2, ageSeconds: 60, table: "7", order: t7),
        ]
    }()
}
#endif

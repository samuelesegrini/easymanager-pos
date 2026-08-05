import Foundation

/// Una sala del locale (interno, dehors…), che raggruppa i tavoli sulla mappa.
public struct Room: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    /// Il nome della sala.
    public let name: String
    /// L'ordine di visualizzazione tra le sale.
    public let sort: Int
    /// Il coperto della sala, in centesimi. `open_order` lo congela
    /// sull'ordine all'apertura: cambiarlo qui non tocca i conti già aperti.
    public let coverChargeCents: Int
    /// `true` per la sala che è il banco: i suoi tavoli sono gli slot dei conti
    /// parcheggiati, la mappa di sala non la disegna e la cassa mostra solo quelli.
    public let isCounter: Bool

    /// Crea una sala.
    public init(id: UUID, name: String, sort: Int, coverChargeCents: Int = 0,
                isCounter: Bool = false) {
        self.id = id
        self.name = name
        self.sort = sort
        self.coverChargeCents = coverChargeCents
        self.isCounter = isCounter
    }

    enum CodingKeys: String, CodingKey {
        case id, name, sort
        case coverChargeCents = "cover_charge_cents"
        case isCounter = "is_counter"
    }

    /// `is_counter` è arrivato con la migrazione `00019` e non è opzionale:
    /// contro un database non ancora migrato il decoder sintetizzato farebbe
    /// fallire il caricamento dell'intera mappa invece di mostrarla senza banco.
    /// Qui manca = falso, come il default della colonna.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        sort = try c.decode(Int.self, forKey: .sort)
        coverChargeCents = try c.decodeIfPresent(Int.self, forKey: .coverChargeCents) ?? 0
        isCounter = try c.decodeIfPresent(Bool.self, forKey: .isCounter) ?? false
    }
}

/// Lo stato di un tavolo sulla mappa della sala: posizione, capienza e occupazione.
///
/// È una vista di sola lettura (la tabella `table_status`) che fonde l'anagrafica
/// del tavolo con l'eventuale ordine aperto. La usa il pacchetto `FloorPlanManager`
/// per disegnare la sala; ``occupied`` distingue un tavolo libero da uno con un
/// conto in corso.
public struct TableStatus: Codable, Sendable, Identifiable, Equatable, Hashable {
    /// L'identificativo del tavolo. Vale anche come ``id`` (`Identifiable`).
    public let tableId: UUID
    /// La ``Room`` a cui il tavolo appartiene.
    public let roomId: UUID
    /// Il nome del tavolo (per esempio `"12"` o `"Bancone"`).
    public let name: String
    /// Il numero di posti nominali.
    public let seats: Int
    /// La posizione X sulla mappa della sala.
    public let posX: Double
    /// La posizione Y sulla mappa della sala.
    public let posY: Double
    /// La forma del tavolo da disegnare (per esempio `"square"`, `"round"`).
    public let shape: String
    /// L'ordine aperto sul tavolo, se occupato; `nil` se libero.
    public let orderId: UUID?
    /// I coperti effettivi, quando il tavolo è occupato.
    public let covers: Int?
    /// L'istante di apertura del conto, quando il tavolo è occupato.
    public let openedAt: Date?
    /// `true` se il tavolo ha un conto aperto.
    public let occupied: Bool
    /// L'orario della prossima prenotazione vicina, se il tavolo ne ha una.
    /// `nil` quando non c'è nulla in arrivo nelle prossime ore.
    public let reservedAt: Date?
    /// Il nome su cui è la prenotazione, per il badge in mappa.
    public let reservedName: String?
    /// Quanti piatti di questo tavolo sono pronti al passe e aspettano di essere
    /// ritirati. È il ritorno della cucina verso la sala (spec §5 flusso 2).
    public let readyCount: Int
    /// `true` se questo "tavolo" è uno slot di banco: non compare sulla mappa di
    /// sala, e in cassa è un conto parcheggiato. Viene dalla ``Room``.
    public let isCounter: Bool

    public var id: UUID { tableId }

    /// Crea lo stato di un tavolo.
    ///
    /// I due parametri di prenotazione sono in coda e opzionali: chi costruisce un
    /// `TableStatus` senza pensare all'agenda (preview, widget) resta valido.
    public init(tableId: UUID, roomId: UUID, name: String, seats: Int,
                posX: Double, posY: Double, shape: String, orderId: UUID?,
                covers: Int?, openedAt: Date?, occupied: Bool,
                reservedAt: Date? = nil, reservedName: String? = nil,
                readyCount: Int = 0, isCounter: Bool = false) {
        self.tableId = tableId
        self.roomId = roomId
        self.name = name
        self.seats = seats
        self.posX = posX
        self.posY = posY
        self.shape = shape
        self.orderId = orderId
        self.covers = covers
        self.openedAt = openedAt
        self.occupied = occupied
        self.reservedAt = reservedAt
        self.reservedName = reservedName
        self.readyCount = readyCount
        self.isCounter = isCounter
    }

    enum CodingKeys: String, CodingKey {
        case name, seats, shape, covers, occupied
        case isCounter = "is_counter"
        case tableId = "table_id"
        case roomId = "room_id"
        case posX = "pos_x"
        case posY = "pos_y"
        case orderId = "order_id"
        case openedAt = "opened_at"
        case reservedAt = "reserved_at"
        case reservedName = "reserved_name"
        case readyCount = "ready_count"
    }

    /// `ready_count` è arrivato dopo (migrazione `00013`) e non è opzionale: contro
    /// un database non ancora migrato il decoder sintetizzato farebbe fallire tutta
    /// la mappa di sala invece di mostrarla senza badge. Qui manca = zero.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tableId = try c.decode(UUID.self, forKey: .tableId)
        roomId = try c.decode(UUID.self, forKey: .roomId)
        name = try c.decode(String.self, forKey: .name)
        seats = try c.decode(Int.self, forKey: .seats)
        posX = try c.decode(Double.self, forKey: .posX)
        posY = try c.decode(Double.self, forKey: .posY)
        shape = try c.decode(String.self, forKey: .shape)
        orderId = try c.decodeIfPresent(UUID.self, forKey: .orderId)
        covers = try c.decodeIfPresent(Int.self, forKey: .covers)
        openedAt = try c.decodeIfPresent(Date.self, forKey: .openedAt)
        occupied = try c.decode(Bool.self, forKey: .occupied)
        reservedAt = try c.decodeIfPresent(Date.self, forKey: .reservedAt)
        reservedName = try c.decodeIfPresent(String.self, forKey: .reservedName)
        readyCount = try c.decodeIfPresent(Int.self, forKey: .readyCount) ?? 0
        // Come `ready_count`: arrivata dopo (`00019`), e mancante vuol dire
        // «non è un banco», che è il caso di ogni sala esistente.
        isCounter = try c.decodeIfPresent(Bool.self, forKey: .isCounter) ?? false
    }
}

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
    public let coverChargeCents: Int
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

    enum CodingKeys: String, CodingKey {
        case id, channel, covers, status
        case tableId = "table_id"
        case coverChargeCents = "cover_charge_cents"
        case waiterId = "waiter_id"
        case priceListId = "price_list_id"
        case settledCustomerId = "settled_customer_id"
        case openedAt = "opened_at"
        case closedAt = "closed_at"
    }

    /// `cover_charge_cents` è arrivato dopo (migrazione `00014`): contro un
    /// database non ancora migrato il decoder sintetizzato farebbe fallire il
    /// caricamento del conto invece di mostrarlo senza coperto. Qui manca = zero,
    /// come il default della colonna.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        tableId = try c.decodeIfPresent(UUID.self, forKey: .tableId)
        channel = try c.decode(OrderChannel.self, forKey: .channel)
        covers = try c.decode(Int.self, forKey: .covers)
        coverChargeCents = try c.decodeIfPresent(Int.self, forKey: .coverChargeCents) ?? 0
        waiterId = try c.decodeIfPresent(UUID.self, forKey: .waiterId)
        // `price_list_id` è arrivato con la 00018: è nullable, e contro un
        // database non ancora migrato manca del tutto. In entrambi i casi
        // significa «prezzi di menù», che è la stessa cosa.
        priceListId = try c.decodeIfPresent(UUID.self, forKey: .priceListId)
        settledCustomerId = try c.decodeIfPresent(UUID.self, forKey: .settledCustomerId)
        status = try c.decode(OrderStatus.self, forKey: .status)
        openedAt = try c.decode(Date.self, forKey: .openedAt)
        closedAt = try c.decodeIfPresent(Date.self, forKey: .closedAt)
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

    enum CodingKeys: String, CodingKey {
        case name
        case priceDeltaCents = "price_delta_cents"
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
    /// L'aliquota IVA (es. `0.10`), congelata al momento dell'ordine per lo scontrino.
    /// L'aliquota IVA in **percentuale** (`10.0` per il 10%), congelata sulla
    /// riga al momento dell'invio. Mai come frazione: vedi ``MenuItem/vatRate``.
    public let vatRate: Double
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
        parentLineId: UUID? = nil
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
    }

    enum CodingKeys: String, CodingKey {
        case id, department, quantity, variants, note, course, status
        case parentLineId = "parent_line_id"
        case orderId = "order_id"
        case menuItemId = "menu_item_id"
        case itemName = "item_name"
        case unitPriceCents = "unit_price_cents"
        case vatRate = "vat_rate"
        case createdAt = "created_at"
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

    public init(id: UUID, orderId: UUID, itemName: String, quantity: Int,
                variants: [OrderVariant], note: String?, department: String,
                course: Int, status: OrderLineStatus, createdAt: Date,
                channel: OrderChannel, orderOpenedAt: Date, tableName: String?,
                parentLineId: UUID? = nil) {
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
    }

    enum CodingKeys: String, CodingKey {
        case id, quantity, variants, note, department, course, status, channel
        case parentLineId = "parent_line_id"
        case orderId = "order_id"
        case itemName = "item_name"
        case createdAt = "created_at"
        case orderOpenedAt = "order_opened_at"
        case tableName = "table_name"
    }
}

/// Una riga d'ordine da inviare al server: il minimo indispensabile per crearla.
///
/// A differenza di ``OrderLine`` non porta id, prezzo o stato — quelli li assegna
/// il database — ma solo cosa ha scelto il cliente. È il payload di
/// ``OrderRepository/submitOrder(submissionId:tableId:covers:waiterId:lines:)``.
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
    enum CodingKeys: String, CodingKey {
        case quantity, variants, note, course, choices
        case menuItemId = "menu_item_id"
        case nameOverride = "name_override"
        case priceOverrideCents = "price_override_cents"
    }
}

/// Il metodo di un ``Payment`` come persistito (schema §5). Distinto dal
/// `PaymentMethod` fiscale di EMHardwareKit: qui è il dato, là è come lo batte la RT.
public enum PaymentMethodDB: String, Codable, Sendable, CaseIterable {
    case contanti, pos, altro
    /// Buono pasto (ticket restaurant). Non è contante — non dà resto — e non è
    /// elettronico: si incassa dall'emittente, e per farlo bisogna saper dire
    /// quanti se ne sono presi.
    case buonoPasto = "buono_pasto"
}

/// Un pagamento registrato su un ordine: metodo, importo, e i riferimenti che
/// rendono l'incasso tracciabile (transazione POS, numero documento fiscale).
public struct Payment: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// L'``Order`` incassato.
    public let orderId: UUID
    /// Come è stato pagato.
    public let method: PaymentMethodDB
    /// La quota saldata con questo pagamento, in centesimi.
    public let amountCents: Int
    /// Il riferimento della transazione POS, se elettronico.
    public let posReference: String?
    /// Il numero del documento fiscale, quando battuto.
    public let fiscalDocument: String?
    /// Il cliente loyalty, se associato (Piano 7).
    public let customerId: UUID?
    /// Chi ha incassato.
    public let staffId: UUID?
    public let createdAt: Date

    public init(id: UUID, orderId: UUID, method: PaymentMethodDB, amountCents: Int,
                posReference: String?, fiscalDocument: String?, customerId: UUID?,
                staffId: UUID?, createdAt: Date) {
        self.id = id
        self.orderId = orderId
        self.method = method
        self.amountCents = amountCents
        self.posReference = posReference
        self.fiscalDocument = fiscalDocument
        self.customerId = customerId
        self.staffId = staffId
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, method
        case orderId = "order_id"
        case amountCents = "amount_cents"
        case posReference = "pos_reference"
        case fiscalDocument = "fiscal_document"
        case customerId = "customer_id"
        case staffId = "staff_id"
        case createdAt = "created_at"
    }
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

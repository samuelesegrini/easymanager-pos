// Packages/EMDesignSystem/Sources/EMDesignSystem/EMNotice.swift
public import SwiftUI

/// Che tipo di avviso è.
public enum EMNoticeKind: Sendable, CaseIterable {
    case errore, avviso, conferma, informazione

    /// Il ruolo da cui prende colore e forma.
    public var role: EMStatusRole {
        switch self {
        case .errore: .urgenza
        case .avviso: .attesa
        case .conferma: .quiete
        case .informazione: .corso
        }
    }

    public var symbol: String {
        switch self {
        case .errore: "exclamationmark.triangle.fill"
        case .avviso: "exclamationmark.circle.fill"
        case .conferma: "checkmark.circle.fill"
        case .informazione: "info.circle.fill"
        }
    }

    /// Se sparisce da solo. Una conferma sì; un errore no, o lo si perde mentre
    /// si guarda altrove.
    public var sparisceDaSolo: Bool { self == .conferma }
}

/// L'azione di riparo che un avviso può portare con sé — la «Ristampa» di sala
/// è esattamente questa cosa.
public struct EMNoticeAction: Sendable, Equatable {
    public let title: String
    public let disabled: Bool

    public init(title: String, disabled: Bool = false) {
        self.title = title
        self.disabled = disabled
    }
}

/// Un avviso da mostrare.
public struct EMNoticeState: Sendable, Equatable, Identifiable {
    public let id = UUID()
    public var kind: EMNoticeKind
    public var text: String
    public var azione: EMNoticeAction?

    public init(_ kind: EMNoticeKind, _ text: String, azione: EMNoticeAction? = nil) {
        self.kind = kind
        self.text = text
        self.azione = azione
    }

    public static func == (a: EMNoticeState, b: EMNoticeState) -> Bool {
        a.kind == b.kind && a.text == b.text && a.azione == b.azione
    }
}

/// L'avviso, disegnato. Da usare inline — dentro una `Form`, sotto un campo —
/// oppure lasciato comporre a ``SwiftUI/View/emNotice(_:azione:)``.
///
/// Il contrasto qui è garantito perché **entrambe** le coppie che questo
/// componente disegna hanno un test dietro: il testo sopra il riempimento
/// (`textStaysReadableInsideEveryTintedFill`) e l'icona col bordo sopra lo
/// stesso riempimento (`everyAccentReadsAgainstItsTintedFillToo`). La seconda
/// è arrivata dopo: per un po' questo commento prometteva una garanzia che
/// copriva solo metà di ciò che c'è a schermo, e tre ruoli su sette stavano
/// sotto il pavimento in tema chiaro.
///
/// È anche la ragione per cui questo componente non usa il Liquid Glass, che
/// prende il colore di ciò che ha sotto e quindi non può promettere nulla.
public struct EMNotice: View {
    private let state: EMNoticeState
    private let azione: (() -> Void)?

    public init(_ state: EMNoticeState, azione: (() -> Void)? = nil) {
        self.state = state
        self.azione = azione
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: state.kind.symbol)
                .foregroundStyle(EMPalette.accento(state.kind.role))
            Text(state.text)
                .foregroundStyle(EMPalette.suFondo)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let azioneState = state.azione, let azione {
                Button(azioneState.title, action: azione)
                    .buttonStyle(.bordered)
                    .disabled(azioneState.disabled)
                    .emTapTarget(.compatto)
            }
        }
        .padding(12)
        .background(EMPalette.fondo(state.kind.role),
                    in: RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                .stroke(EMPalette.accento(state.kind.role), lineWidth: 1.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(state.kind == .errore ? .isStaticText : [])
    }
}

private struct EMNoticeOverlay: ViewModifier {
    @Binding var state: EMNoticeState?
    let azione: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let corrente = state {
                    EMNotice(corrente, azione: azione)
                        .padding()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .task(id: corrente.id) {
                            guard corrente.kind.sparisceDaSolo else { return }
                            do {
                                try await Task.sleep(for: .seconds(3))
                                withAnimation { state = nil }
                            } catch {
                                // La cancellazione è cooperativa: senza questo catch,
                                // dopo `try?` l'esecuzione proseguirebbe comunque fino
                                // a `state = nil`. A cancellare è sempre un avviso
                                // nuovo che ha già preso il posto di questo in
                                // `state` — azzerarlo qui cancellerebbe quello nuovo,
                                // non questo: un errore arrivato subito dopo una
                                // conferma sparirebbe da solo, esattamente ciò che
                                // `sparisceDaSolo` esiste per impedire.
                            }
                        }
                }
            }
            .animation(.snappy, value: state)
            // Un avviso che compare mentre si guarda altrove va detto, non solo
            // disegnato: e' la meta' che oggi manca in tutte e sei le varianti.
            //
            // Si osserva `state?.id`, non `state`: la `==` di `EMNoticeState` ignora
            // `id` di proposito, per non far ripartire l'animazione qui sopra quando
            // lo stato viene ricreato con lo stesso contenuto (vedi
            // `equalityIgnoresIdButNotContent`). Per l'annuncio vale l'opposto — un
            // errore non sparisce mai da solo, quindi un identico che ricompare
            // mentre il precedente è ancora a schermo è comune, non raro, ed è
            // comunque un evento nuovo da dire. Osservando `state` invece dell'id
            // quella ricomparsa risulterebbe "uguale" alla precedente e l'annuncio
            // non partirebbe mai — la stessa perdita del difetto corretto sopra,
            // spostata dal testo a schermo al testo detto a voce. Effetto collaterale
            // accettato: due conferme di fila con lo stesso testo vengono annunciate
            // due volte, ridondante ma innocuo; un errore perso non lo è.
            .onChange(of: state?.id) { _, _ in
                guard let nuovo = state else { return }
                AccessibilityNotification.Announcement(nuovo.text).post()
            }
    }
}

public extension View {
    /// Mostra un avviso in fondo alla schermata, se ce n'è uno.
    func emNotice(_ state: Binding<EMNoticeState?>,
                  azione: (() -> Void)? = nil) -> some View {
        modifier(EMNoticeOverlay(state: state, azione: azione))
    }
}

#if DEBUG
// @MainActor per la stessa ragione di EMStatusBadge: una proprietà globale è
// nonisolated e costruire view da lì fa warning sotto Swift 6.
@MainActor private var tutti: some View {
    VStack(spacing: 12) {
        EMNotice(EMNoticeState(.errore, "Stampa fallita sulla stampante di cucina",
                               azione: EMNoticeAction(title: "Ristampa"))) {}
        EMNotice(EMNoticeState(.avviso, "Tre piatti sono esauriti"))
        EMNotice(EMNoticeState(.conferma, "Comanda inviata"))
        EMNotice(EMNoticeState(.informazione, "Listino serale attivo dalle 19:00"))
    }.padding()
}

#Preview("Chiaro") { tutti }
#Preview("Scuro") { tutti.preferredColorScheme(.dark) }
#Preview("Dynamic Type massimo") {
    tutti.environment(\.dynamicTypeSize, .accessibility5)
}
#endif

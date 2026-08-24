/// Come si comporta la cassa di questo locale.
///
/// Era un'enumerazione a tre casi — ristorante, banco veloce, negozio — e per
/// aggiungerne un quarto bisognava ricompilare il pacchetto. Ma «l'applicativo
/// non è per un locale solo» è un principio sui **dati**, non sui rami: un
/// gastronomo che tiene i sospesi e non il coperto non era nessuno dei tre, e
/// non lo sarebbe diventato aggiungendo un caso.
///
/// Adesso lo scenario è quello che è sempre stato: due booleani e un nome. I tre
/// scenari storici restano come preset, perché sono comodi e coprono la maggior
/// parte dei locali — ma sono *valori*, non l'universo delle possibilità.
///
/// ```swift
/// // Uno dei preset...
/// CheckoutConfiguration(scenario: .restaurant)
/// // ...o il locale che non è nessuno dei tre.
/// CheckoutConfiguration(scenario: CheckoutScenario(
///     id: "gastronomia",
///     supportsSuspendedBills: true,
///     supportsCoverCharge: false
/// ))
/// ```
public struct CheckoutScenario: Sendable, Equatable {
    /// Identificatore stabile dello scenario. La UI decide come localizzarlo.
    public let id: String

    /// Indica se il locale può parcheggiare un conto non pagato per un saldo futuro.
    public let supportsSuspendedBills: Bool

    /// Indica se il locale applica il coperto.
    public let supportsCoverCharge: Bool

    public init(
        id: String,
        supportsSuspendedBills: Bool,
        supportsCoverCharge: Bool
    ) {
        self.id = id
        self.supportsSuspendedBills = supportsSuspendedBills
        self.supportsCoverCharge = supportsCoverCharge
    }

    /// Ristorante: conto al tavolo, coperto, sospesi e saldo successivo.
    public static let restaurant = CheckoutScenario(
        id: "restaurant",
        supportsSuspendedBills: true,
        supportsCoverCharge: true
    )

    /// Banco veloce: pagamento immediato, niente coperto, niente sospesi.
    public static let quickService = CheckoutScenario(
        id: "quick-service",
        supportsSuspendedBills: false,
        supportsCoverCharge: false
    )

    /// Negozio: ogni vendita si chiude subito.
    public static let retail = CheckoutScenario(
        id: "retail",
        supportsSuspendedBills: false,
        supportsCoverCharge: false
    )
}

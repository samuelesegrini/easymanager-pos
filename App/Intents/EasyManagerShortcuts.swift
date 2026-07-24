import AppIntents

/// Le scorciatoie che l'app offre a Siri e all'app Scorciatoie senza configurazione.
///
/// Il sistema le scopre da solo all'installazione: niente da registrare altrove.
/// Ogni frase deve contenere `\(.applicationName)` così Siri sa a quale app rivolgersi.
struct EasyManagerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TableAvailabilityIntent(),
            phrases: [
                "Tavoli liberi in \(.applicationName)",
                "Quanti tavoli liberi in \(.applicationName)",
            ],
            shortTitle: "Tavoli liberi",
            systemImageName: "tablecells"
        )
    }
}

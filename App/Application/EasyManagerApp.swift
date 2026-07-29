import SwiftUI

/// Il punto d'ingresso dell'app: monta la scena principale su `RootView`.
///
/// Il target applicazione è pura composizione — nessuna logica di dominio, che
/// vive nei pacchetti (`EMCore`, `OrderTaking`, `FloorPlanManager`…). `RootView`
/// sceglie cosa mostrare in base alla fase di ``AppModel``.
@main
struct EasyManagerApp: App {
    /// Registra l'osservabilità MetricKit prima di montare la scena.
    init() { Metrics.start() }

    var body: some Scene {
        WindowGroup { RootView() }
    }
}

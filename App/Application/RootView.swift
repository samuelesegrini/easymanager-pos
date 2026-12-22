import SwiftUI
import EMCore
import EMCoreDomain

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: AppModel

    init(model: AppModel = .live()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView()
            case .needsSetup:
                StationSetupView(model: model, cambiaAmbiente: cambia)
            case .locked(let station):
                UnlockView(model: model, station: station, cambiaAmbiente: cambia)
            case .ready(let station, let staff):
                RoleShellView(model: model, station: station, staff: staff)
            }
        }
        // Riparte se cambia l'ambiente: il modello nuovo ha una sua sessione da
        // ripristinare.
        .task(id: ObjectIdentifier(model)) {
            await Metrics.trackLaunch(id: "restore-session") { await model.start() }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                await model.reconnect()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.repairOrderDelivery() }
        }
    }

    /// Passa all'altro progetto con un modello nuovo: client, coda e copia
    /// offline di prima restano dove sono, e si ritrovano tornando.
    private func cambia(_ ambiente: Ambiente) {
        ambiente.ricorda()
        model = .live(ambiente: ambiente)
    }
}

// I dati di prova delle anteprime esistono solo in Debug.
#if DEBUG
#Preview("Da configurare") {
    RootView(model: .preview(.needsSetup))
}

#Preview("Postazione bloccata") {
    RootView(model: .preview(.locked(.previewCassa)))
}

// Ruolo sala: la roleHome mostra il link "Apri sala".
#Preview("Pronta — sala") {
    RootView(model: .preview(.ready(.previewSala, .previewMario)))
}

// Ruolo admin: stessa schermata ma col link "Hardware".
#Preview("Pronta — admin") {
    RootView(model: .preview(.ready(.previewAdmin, .previewMario)))
}
#endif

import SwiftUI
import EMCore

struct RootView: View {
    @State private var model: AppModel

    init(model: AppModel = AppModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView()
            case .needsSetup:
                StationSetupView(model: model)
            case .locked(let station):
                UnlockView(model: model, station: station)
            case .ready(let station, let staff):
                roleHome(station: station, staff: staff)
            }
        }
        .task { await Metrics.trackLaunch(id: "restore-session") { await model.start() } }
    }

    /// Placeholder per ruolo: i piani 2-8 li sostituiscono coi moduli veri.
    @ViewBuilder
    private func roleHome(station: Station, staff: Staff) -> some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("Postazione \(station.role.rawValue.capitalized)")
                    .font(.largeTitle.bold())
                Text("Operatore: \(staff.name)")

                if station.role == .sala {
                    NavigationLink("Apri sala") {
                        SalaHomeView(client: model.client, staff: staff)
                    }
                }

                if station.role == .admin {
                    NavigationLink("Hardware") {
                        HardwareAdminView(client: model.client)
                    }
                }
            }
            .toolbar {
                Button("Blocca") { model.lock() }
            }
        }
    }
}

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

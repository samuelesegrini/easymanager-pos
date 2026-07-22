import SwiftUI
import EMCore

struct RootView: View {
    @State private var model = AppModel()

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
        .task { await model.start() }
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

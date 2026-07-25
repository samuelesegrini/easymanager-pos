import SwiftUI
import EMCore

/// Il personale attivo, con i permessi. Sola lettura: qui si vede chi è in forza,
/// non si modifica (quello è amministrazione più avanti).
struct PersonaleView: View {
    let client: SupabaseClient
    @State private var staff: [Staff] = []
    @State private var loading = false

    init(client: SupabaseClient, staff: [Staff] = []) {
        self.client = client
        _staff = State(initialValue: staff)
    }

    var body: some View {
        List(staff) { person in
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name).font(.headline)
                if !person.permissions.isEmpty {
                    Text(person.permissions.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if staff.isEmpty {
                ContentUnavailableView("Nessuna persona", systemImage: "person.2")
            }
        }
        .navigationTitle("Personale")
        .toolbar {
            RefreshButton(isLoading: loading) { Task { await load() } }
            // Conteggio a colpo d'occhio, come i coperti in Comande.
            ToolbarItem(placement: .bottomBar) {
                Text("\(staff.count) persone")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        if let active = try? await StaffRepository(client: client).activeStaff() {
            staff = active
        }
    }
}

#if DEBUG
#Preview("Personale") {
    NavigationStack {
        PersonaleView(client: AppModel.preview(.needsSetup).client, staff: Staff.previewList)
    }
}
#endif

import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem

/// Chi è in forza, e chi non lo è più.
///
/// Fino al Piano 14 questa schermata era in sola lettura e lo diceva nel proprio
/// doc comment. Il risultato è che assumere un cameriere richiedeva una query
/// SQL — e licenziarlo, cioè togliergli il PIN con cui entra in cassa, pure.
struct PersonaleView: View {
    let workforce: any WorkforceAdminData
    @State private var staff: [Staff] = []
    @State private var caricamento = false
    @State private var nuova = false

    init(workforce: any WorkforceAdminData, staff: [Staff] = []) {
        self.workforce = workforce
        _staff = State(initialValue: staff)
    }

    private var inForza: [Staff] { staff.filter(\.active) }
    private var usciti: [Staff] { staff.filter { !$0.active } }

    var body: some View {
        List {
            Section("In forza") {
                ForEach(inForza) { riga($0) }
            }
            // Chi non è più in forza resta visibile, in fondo: serve a
            // riattivare qualcuno che rientra, e a capire perché il suo nome
            // compare ancora sulle comande vecchie.
            if !usciti.isEmpty {
                Section("Non più in forza") {
                    ForEach(usciti) { riga($0) }
                }
            }
        }
        .overlay {
            if staff.isEmpty && !caricamento {
                ContentUnavailableView("Nessuna persona", systemImage: "person.2",
                                       description: Text("Aggiungi chi lavora qui: senza, nessuno può entrare in turno."))
            }
        }
        .navigationTitle("Personale")
        .toolbar {
            RefreshButton(isLoading: caricamento) { Task { await carica() } }
            ToolbarItem(placement: .primaryAction) {
                Button("Assumi", systemImage: "person.badge.plus") { nuova = true }
            }
            ToolbarItem(placement: .bottomBar) {
                Text("\(inForza.count) in forza")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationDestination(for: Staff.self) { persona in
            PersonaleEditorView(workforce: workforce, persona: persona)
        }
        .sheet(isPresented: $nuova) {
            NavigationStack { PersonaleEditorView(workforce: workforce, persona: nil) }
        }
        .task { await carica() }
        // Al rientro dalla scheda o dal foglio l'elenco si rilegge: senza,
        // un'assunzione appena fatta non comparirebbe finché non si tocca
        // «Aggiorna».
        .onChange(of: nuova) { _, aperto in
            if !aperto { Task { await carica() } }
        }
    }

    @ViewBuilder
    private func riga(_ persona: Staff) -> some View {
        NavigationLink(value: persona) {
            VStack(alignment: .leading, spacing: 2) {
                Text(persona.name).font(.headline)
                if !persona.permissions.isEmpty {
                    Text(persona.permissions.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .emTapTarget(.riga, allargaInLarghezza: true)
    }

    private func carica() async {
        caricamento = true; defer { caricamento = false }
        if let tutti = try? await workforce.all() {
            staff = tutti
        }
    }
}

#if DEBUG
#Preview("Personale") {
    NavigationStack {
        PersonaleView(workforce: AppData.preview.staff, staff: Staff.previewList)
    }
}
#endif

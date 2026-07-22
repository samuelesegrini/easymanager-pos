import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit

struct HardwareAdminView: View {
    let client: SupabaseClient

    @State private var rows: [DeviceRow] = []
    @State private var health: [String: DeviceHealth] = [:]
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        List {
            Section("Dispositivi") {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.name).font(.headline)
                        Text("\(row.driver) · \(row.host)" + (row.department.map { " · \($0)" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                        if let department = row.department, let state = health[department] {
                            switch state {
                            case .ok:
                                Label("Raggiungibile", systemImage: "checkmark.circle")
                                    .font(.caption).foregroundStyle(.green)
                            case .failing(let why):
                                Label(why, systemImage: "exclamationmark.triangle")
                                    .font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
            Section {
                EMButton(busy ? "Attendere…" : "Verifica stato") {
                    Task { await refreshHealth() }
                }.disabled(busy)

                ForEach(rows.filter { $0.kind == "receipt_printer" }) { row in
                    if let department = row.department {
                        EMButton("Stampa di prova — \(row.name)") {
                            Task { await testPrint(department: department, name: row.name) }
                        }.disabled(busy)
                    }
                }
            }
            if let message {
                Section { Text(message) }
            }
        }
        .navigationTitle("Hardware")
        .task { rows = (try? await DeviceRepository(client: client).devices()) ?? [] }
    }

    private func refreshHealth() async {
        busy = true; defer { busy = false }
        health = await HardwareComposer.buildRegistry(from: rows).allHealth()
    }

    private func testPrint(department: String, name: String) async {
        busy = true; defer { busy = false }
        do {
            let registry = await HardwareComposer.buildRegistry(from: rows)
            let printer = try await registry.receiptPrinter(department: department)
            try await printer.print(PrintJob(
                title: "PROVA DI STAMPA",
                subtitle: name,
                lines: [.init(text: "Se leggi questo, la stampante e' collegata.")]))
            message = "Stampa inviata a \(name)."
        } catch let error as HardwareError {
            message = error.displayMessage
        } catch {
            message = error.localizedDescription
        }
    }
}

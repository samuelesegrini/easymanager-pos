import CoreTransferable
import EMDesignSystem
import EMLoyalty
import EMMoney
#if DEBUG
internal import EMLoyaltyTesting
#endif
import SwiftUI
import UniformTypeIdentifiers

/// La scheda di un cliente: abitudini, nota, allergie. Per il titolare anche il
/// file da consegnargli se lo chiede, e la cancellazione.
struct SchedaClienteSheet: View {
    let model: LoyaltyModel
    let customer: CustomerPoints
    var managesPersonalData = true
    var showsProfile = false

    @Environment(\.dismiss) private var dismiss
    @State private var export: CustomerDataFile?
    @State private var isWorking = false
    @State private var confirmsErasure = false
    @State private var profile: CustomerProfile?
    @State private var draft = ProfileDraft()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent {
                        Text(customer.contact ?? "—")
                    } label: {
                        Text("Contatto", bundle: .module)
                    }
                    LabeledContent {
                        Text(customer.cardCode ?? "—").monospaced()
                    } label: {
                        Text("Tessera", bundle: .module)
                    }
                    LabeledContent {
                        Text(customer.punti, format: .number).monospacedDigit()
                    } label: {
                        Text("Punti", bundle: .module)
                    }
                }

                if showsProfile, let profile {
                    habits(profile)
                    card
                }

                if managesPersonalData { Section {
                    // Due passi: il file si chiede al server, e solo quando c'è
                    // si può condividere. La richiesta resta nel registro.
                    if let export {
                        ShareLink(item: export, preview: SharePreview(export.name)) {
                            Label { Text("Condividi il file", bundle: .module) }
                                icon: { Image(systemName: "square.and.arrow.up") }
                        }
                    } else {
                        Button { Task { await prepareExport() } } label: {
                            Label { Text("Prepara i suoi dati", bundle: .module) }
                                icon: { Image(systemName: "doc.text") }
                        }
                    }
                    Button(role: .destructive) { confirmsErasure = true } label: {
                        Label { Text("Cancella i suoi dati", bundle: .module) }
                            icon: { Image(systemName: "person.crop.circle.badge.xmark") }
                            .foregroundStyle(EMPalette.accento(.urgenza))
                    }
                } header: {
                    Text("Dati personali", bundle: .module)
                } footer: {
                    Text("Il file contiene scheda, punti, pagamenti e prenotazioni. Cancellando spariscono nome, contatto, tessera e punti; i conti già chiusi restano, senza dire di chi erano.", bundle: .module)
                }
                .disabled(isWorking) }

                if let error = model.lastError {
                    Section { EMNotice(EMNoticeState(.errore, error)) }
                }
            }
            .navigationTitle(customer.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Chiudi", bundle: .module) }
                }
            }
            .confirmationDialog(
                Text("Cancellare i dati di \(customer.name)?", bundle: .module),
                isPresented: $confirmsErasure, titleVisibility: .visible
            ) {
                Button(role: .destructive) { Task { await erase() } } label: {
                    Text("Cancella", bundle: .module)
                }
            } message: {
                Text("Non si può annullare.", bundle: .module)
            }
            .onAppear { model.clearError() }
            .task {
                guard showsProfile, profile == nil else { return }
                profile = await model.profile(of: customer)
                draft = ProfileDraft(profile)
            }
        }
    }

    private func habits(_ profile: CustomerProfile) -> some View {
        Section {
            LabeledContent {
                Text(profile.visits, format: .number).monospacedDigit()
            } label: {
                Text("Visite", bundle: .module)
            }
            if let lastVisit = profile.lastVisit {
                LabeledContent {
                    Text(lastVisit, format: .dateTime.day().month().year())
                } label: {
                    Text("Ultima visita", bundle: .module)
                }
            }
            if profile.spentCents > 0 {
                LabeledContent {
                    EMMoneyText(cents: profile.spentCents)
                } label: {
                    Text("Speso dai suoi tavoli", bundle: .module)
                }
            }
            if profile.noShows > 0 {
                LabeledContent {
                    Text(profile.noShows, format: .number).monospacedDigit()
                } label: {
                    Text("Non si è presentato", bundle: .module)
                }
            }
            if !profile.favourites.isEmpty {
                LabeledContent {
                    Text(profile.favourites, format: .list(type: .and, width: .narrow))
                } label: {
                    Text("Ordina spesso", bundle: .module)
                }
            }
        } header: {
            Text("Abitudini", bundle: .module)
        }
    }

    private var card: some View {
        Section {
            TextField(text: $draft.note, axis: .vertical) { Text("Nota", bundle: .module) }
            TextField(text: $draft.tagText) {
                Text("Etichette, separate da virgola", bundle: .module)
            }
            TextField(text: $draft.allergies, axis: .vertical) {
                Text("Allergie e intolleranze", bundle: .module)
            }
            if draft.needsConsent {
                Toggle(isOn: $draft.consent) {
                    Text("Il cliente è d'accordo che lo segniamo", bundle: .module)
                }
            } else if !draft.allergies.isEmpty, let given = profile?.allergiesConsentAt {
                Text("Consenso dato il \(given.formatted(date: .long, time: .omitted))", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button { Task { await saveCard() } } label: { Text("Salva scheda", bundle: .module) }
                .disabled(!draft.canSave || isWorking)
        } header: {
            Text("Scheda", bundle: .module)
        } footer: {
            Text("La sala legge nota, etichette e allergie quando il cliente si siede. Le allergie sono dati sulla salute: si segnano solo se il cliente è d'accordo, e spariscono se cancelli il testo.", bundle: .module)
        }
    }

    private func saveCard() async {
        isWorking = true
        defer { isWorking = false }
        if let saved = await model.saveProfile(
            of: customer, note: draft.note, tags: draft.tags,
            allergies: draft.allergies, consent: draft.consent
        ) {
            profile = saved
            draft = ProfileDraft(saved)
        }
    }

    private func prepareExport() async {
        isWorking = true
        defer { isWorking = false }
        if let text = await model.export(customer) {
            export = CustomerDataFile(text: text)
        }
    }

    private func erase() async {
        isWorking = true
        defer { isWorking = false }
        if await model.erase(customer) { dismiss() }
    }
}

/// I dati di un cliente come file. Il nome del file non dice di chi sono: passa
/// per la posta e per le cartelle di chi lo riceve.
struct CustomerDataFile: Transferable, Equatable {
    let text: String
    var name: String { "dati-cliente.json" }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { Data($0.text.utf8) }
            .suggestedFileName { $0.name }
    }
}

#if DEBUG
private struct SchedaClientePreview: View {
    @State private var model: LoyaltyModel?

    var body: some View {
        Group {
            if let model {
                SchedaClienteSheet(model: model, customer: CustomerPoints.previewList[0])
            }
        }
        .task { model = LoyaltyModel(data: await InMemoryLoyaltyStore().data) }
    }
}

#Preview("Scheda cliente") { SchedaClientePreview() }
#endif

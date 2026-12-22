import SwiftUI
import EMDesignSystem

struct StationSetupView: View {
    let model: AppModel
    var cambiaAmbiente: (Ambiente) -> Void = { _ in }
    var provaDisponibile = EMCoreHostConfiguration.prova() != nil
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        Form {
            if model.ambiente == .prova { AvvisoProva() }
            Section("Configura postazione") {
                TextField("Email postazione", text: $email)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                SecureField("Password", text: $password)
            }
            if let err = model.lastError {
                EMNotice(EMNoticeState(.errore, err))
            }
            EMButton("Collega postazione") {
                Task { await model.configure(email: email, password: password) }
            }
            if model.ambiente == .prova {
                Button("Torna al locale") { cambiaAmbiente(.locale) }
            } else if provaDisponibile {
                Section {
                    Button("Usa l'ambiente di prova") { cambiaAmbiente(.prova) }
                } footer: {
                    Text("Per provare l'app con dati finti. Servono credenziali diverse da quelle del locale.")
                }
            }
        }
    }
}

// I dati di prova delle anteprime esistono solo in Debug.
#if DEBUG
#Preview("Da configurare") {
    StationSetupView(model: .preview(.needsSetup))
}

#Preview("Con ambiente di prova") {
    StationSetupView(model: .preview(.needsSetup), provaDisponibile: true)
}

#Preview("Nell'ambiente di prova") {
    StationSetupView(model: .preview(.needsSetup, ambiente: .prova))
}

// L'errore arriva da Supabase e può essere lungo: qui si vede se sta nella Form.
#Preview("Credenziali rifiutate") {
    StationSetupView(model: .preview(.needsSetup,
                                     error: "Accesso postazione fallito: Invalid login credentials"))
}
#endif

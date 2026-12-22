import SwiftUI
import EMDesignSystem

struct StationSetupView: View {
    let model: AppModel
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        Form {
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
        }
    }
}

// I dati di prova delle anteprime esistono solo in Debug.
#if DEBUG
#Preview("Da configurare") {
    StationSetupView(model: .preview(.needsSetup))
}

// L'errore arriva da Supabase e può essere lungo: qui si vede se sta nella Form.
#Preview("Credenziali rifiutate") {
    StationSetupView(model: .preview(.needsSetup,
                                     error: "Accesso postazione fallito: Invalid login credentials"))
}
#endif

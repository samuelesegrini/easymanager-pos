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
                Text(err).foregroundStyle(.red)
            }
            EMButton("Collega postazione") {
                Task { await model.configure(email: email, password: password) }
            }
        }
    }
}

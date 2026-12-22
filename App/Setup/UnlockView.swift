import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem

struct UnlockView: View {
    let model: AppModel
    let station: Station
    let cambiaAmbiente: (Ambiente) -> Void
    @State private var staffList: [Staff]
    @State private var selected: Staff?
    @State private var pinPad = PinPadModel()

    init(
        model: AppModel, station: Station, staffList: [Staff] = [],
        cambiaAmbiente: @escaping (Ambiente) -> Void = { _ in }
    ) {
        self.cambiaAmbiente = cambiaAmbiente
        self.model = model
        self.station = station
        _staffList = State(initialValue: staffList)
    }

    var body: some View {
        VStack(spacing: 24) {
            if model.ambiente == .prova { AvvisoProva() }
            if let richiesta = model.requiredVersion { AvvisoVersione(richiesta: richiesta) }
            Text(station.name).font(.largeTitle.bold())
            Picker("Chi sei?", selection: $selected) {
                Text("—").tag(Staff?.none)
                ForEach(staffList) { s in Text(s.name).tag(Staff?.some(s)) }
            }.pickerStyle(.segmented)

            PinPadView(digitsCount: pinPad.digits.count,
                       onDigit: { pinPad.tap($0) },
                       onDelete: { pinPad.deleteLast() })

            if let err = model.lastError { EMNotice(EMNoticeState(.errore, err)) }
            if model.ambiente == .prova {
                HStack(spacing: 24) {
                    Button("Cambia postazione") { model.cambiaPostazione() }
                    Button("Torna al locale") { cambiaAmbiente(.locale) }
                }
            }
        }
        .padding()
        .task {
            // Se la lettura fallisce teniamo la lista che già abbiamo: azzerarla
            // toglierebbe dallo schermo l'unico modo di sbloccare la postazione.
            if let list = try? await model.data.staff.active() {
                staffList = list
            }
        }
        .onChange(of: pinPad.code) { _, code in
            guard let code, let staff = selected else { return }
            Task {
                await model.unlock(staff: staff, pin: code)
                pinPad.clear()
            }
        }
    }
}

// I dati di prova delle anteprime esistono solo in Debug.
#if DEBUG
#Preview("Postazione bloccata") {
    UnlockView(model: .preview(.locked(.previewCassa)),
               station: .previewCassa,
               staffList: Staff.previewList)
}

#Preview("Ambiente di prova") {
    UnlockView(model: .preview(.locked(.previewCassa), ambiente: .prova),
               station: .previewCassa,
               staffList: Staff.previewList)
}

#Preview("PIN errato") {
    UnlockView(model: .preview(.locked(.previewCassa), error: "PIN errato"),
               station: .previewCassa,
               staffList: Staff.previewList)
}

// Nome lungo + testo grande: il Picker segmentato è la cosa che si rompe prima.
#Preview("Dynamic Type massimo") {
    UnlockView(model: .preview(.locked(.previewCassa)),
               station: .previewCassa,
               staffList: Staff.previewList)
        .environment(\.dynamicTypeSize, .accessibility3)
}
#endif

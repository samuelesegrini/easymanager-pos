import SwiftUI
import EMCore
import EMDesignSystem

struct UnlockView: View {
    let model: AppModel
    let station: Station
    @State private var staffList: [Staff] = []
    @State private var selected: Staff?
    @State private var pinPad = PinPadModel()

    var body: some View {
        VStack(spacing: 24) {
            Text(station.name).font(.largeTitle.bold())
            Picker("Chi sei?", selection: $selected) {
                Text("—").tag(Staff?.none)
                ForEach(staffList) { s in Text(s.name).tag(Staff?.some(s)) }
            }.pickerStyle(.segmented)

            PinPadView(digitsCount: pinPad.digits.count,
                       onDigit: { pinPad.tap($0) },
                       onDelete: { pinPad.deleteLast() })

            if let err = model.lastError { Text(err).foregroundStyle(.red) }
        }
        .padding()
        .task {
            staffList = (try? await StaffRepository(client: model.client).activeStaff()) ?? []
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

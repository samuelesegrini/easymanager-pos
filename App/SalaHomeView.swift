import SwiftUI
import EMCore
import FloorPlanManager
import OrderTaking

struct SalaHomeView: View {
    let client: SupabaseClient
    let staff: Staff

    @State private var floor = FloorPlanModel()
    @State private var flow: SalaFlowModel
    @State private var draft = OrderDraft()
    @State private var selected: TableStatus?

    init(client: SupabaseClient, staff: Staff) {
        self.client = client
        self.staff = staff
        let dependencies = SalaFlowModel.Dependencies.live(
            menu: MenuRepository(client: client),
            devices: DeviceRepository(client: client),
            orders: OrderRepository(client: client),
            buildRegistry: { rows in
                await HardwareComposer.buildRegistry(from: rows)
            }
        )
        _flow = State(initialValue: SalaFlowModel(
            staff: staff,
            dependencies: dependencies
        ))
    }

    var body: some View {
        FloorPlanView(model: floor) { table in
            draft.clear()
            selected = table
        }
        .navigationTitle("Sala")
        .navigationDestination(item: $selected) { table in
            OrderTakingView(
                tableName: table.name,
                categories: flow.categories,
                items: flow.items,
                draft: draft,
                isSending: flow.sending
            ) {
                Task {
                    let saved = await flow.send(draft: draft, table: table)
                    await floor.load(using: TableRepository(client: client))
                    if saved {
                        selected = nil
                    }
                }
            }
            .overlay(alignment: .bottom) { banner }
        }
        .overlay(alignment: .bottom) { banner }
        .task {
            await floor.load(using: TableRepository(client: client))
            await flow.load()
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let error = flow.lastError {
            Text(error)
                .padding()
                .background(.red.opacity(0.85))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .padding()
        } else if let message = flow.lastMessage {
            Text(message)
                .padding()
                .background(.green.opacity(0.85))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .padding()
        }
    }
}

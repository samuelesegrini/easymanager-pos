import SwiftUI
import EMCore
import EMDesignSystem

public struct FloorPlanView: View {
    let model: FloorPlanModel
    let onSelectTable: (TableStatus) -> Void

    public init(model: FloorPlanModel,
                onSelectTable: @escaping (TableStatus) -> Void) {
        self.model = model
        self.onSelectTable = onSelectTable
    }

    public var body: some View {
        VStack(spacing: 12) {
            if model.rooms.count > 1 {
                Picker("Sala", selection: Binding(
                    get: { model.selectedRoom?.id },
                    set: { id in model.selectedRoom = model.rooms.first { $0.id == id } }
                )) {
                    ForEach(model.rooms) { room in
                        Text(room.name).tag(Optional(room.id))
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }

            if let room = model.selectedRoom {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(model.tables(in: room.id)) { table in
                            Button { onSelectTable(table) } label: { tile(table) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
                Text("\(model.occupiedCount(in: room.id)) occupati su \(model.tables(in: room.id).count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ContentUnavailableView("Nessuna sala configurata",
                                       systemImage: "square.grid.2x2")
            }

            if let error = model.lastError {
                Text(error).font(.caption).foregroundStyle(.orange).padding(.horizontal)
            }
        }
    }

    private func tile(_ table: TableStatus) -> some View {
        VStack(spacing: 6) {
            Text(table.name).font(.title2.bold())
            Text("\(table.seats) posti").font(.caption)
            if table.occupied {
                Label("\(table.covers ?? 0) coperti", systemImage: "person.2.fill")
                    .font(.caption2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .background(table.occupied ? Color.orange.opacity(0.25) : Color.green.opacity(0.18))
        .clipShape(RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                .stroke(table.occupied ? Color.orange : Color.green, lineWidth: 2)
        }
    }
}

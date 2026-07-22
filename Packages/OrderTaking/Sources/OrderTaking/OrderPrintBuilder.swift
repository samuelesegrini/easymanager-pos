import Foundation
import EMCore
import EMHardwareKit

public enum OrderPrintBuilder {
    public static func jobs(tableName: String, waiter: String, time: String,
                            lines: [OrderLine]) -> [String: PrintJob] {
        Dictionary(grouping: lines, by: \.department).mapValues { departmentLines in
            var printed: [PrintJob.Line] = []
            let byCourse = Dictionary(grouping: departmentLines, by: \.course)
            for course in byCourse.keys.sorted() {
                printed.append(.init(text: courseTitle(course), emphasis: .big))
                for line in (byCourse[course] ?? []).sorted(
                    by: { $0.itemName < $1.itemName }
                ) {
                    printed.append(.init(text: line.itemName, quantity: line.quantity))
                    for variant in line.variants {
                        printed.append(.init(text: variant.name, indented: true))
                    }
                    if let note = line.note {
                        printed.append(.init(text: note, indented: true))
                    }
                }
            }
            return PrintJob(title: "TAVOLO \(tableName)",
                            subtitle: "\(waiter) · \(time)", lines: printed)
        }
    }

    private static func courseTitle(_ course: Int) -> String {
        switch course {
        case 1: "1ª PORTATA"
        case 2: "2ª PORTATA"
        case 3: "DESSERT"
        default: "PORTATA \(course)"
        }
    }
}

import Observation

/// Host-owned state for the station unlock keypad.
@Observable
@MainActor
final class PinPadModel {
    private(set) var digits: [Int] = []
    let length = 4

    var code: String? {
        digits.count == length ? digits.map(String.init).joined() : nil
    }

    func tap(_ digit: Int) {
        guard (0...9).contains(digit), digits.count < length else { return }
        digits.append(digit)
    }

    func deleteLast() { _ = digits.popLast() }
    func clear() { digits.removeAll() }
}

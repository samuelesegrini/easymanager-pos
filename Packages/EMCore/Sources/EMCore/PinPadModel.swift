import Observation

@Observable
@MainActor
public final class PinPadModel {
    public private(set) var digits: [Int] = []
    public let length = 4

    public init() {}

    public var code: String? {
        digits.count == length ? digits.map(String.init).joined() : nil
    }

    public func tap(_ digit: Int) {
        guard (0...9).contains(digit), digits.count < length else { return }
        digits.append(digit)
    }

    public func deleteLast() { _ = digits.popLast() }
    public func clear() { digits.removeAll() }
}

internal import EMMoney

extension Money {
    /// Epson XML represents decimal values with a fixed dot separator.
    var epsonXMLValue: String {
        let sign = cents < 0 ? "-" : ""
        let value = cents.magnitude
        let fractional = String(value % 100)
        let paddedFractional = fractional.count == 1 ? "0\(fractional)" : fractional
        return "\(sign)\(value / 100).\(paddedFractional)"
    }
}

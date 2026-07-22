import Testing
@testable import EMCore

// @MainActor perché PinPadModel è isolato al MainActor.
@MainActor @Test func codeIsNilUntilFourDigits() {
    let m = PinPadModel()
    m.tap(1); m.tap(2); m.tap(3)
    #expect(m.code == nil)
    m.tap(4)
    #expect(m.code == "1234")
}

@MainActor @Test func ignoresDigitsBeyondLength() {
    let m = PinPadModel()
    for d in [1, 2, 3, 4, 5] { m.tap(d) }
    #expect(m.code == "1234")
}

@MainActor @Test func ignoresValuesThatAreNotDigits() {
    let m = PinPadModel()
    for d in [-1, 10, 1, 2, 3, 4] { m.tap(d) }
    #expect(m.digits == [1, 2, 3, 4])
    #expect(m.code == "1234")
}

@MainActor @Test func deleteAndClear() {
    let m = PinPadModel()
    m.tap(9); m.tap(9)
    m.deleteLast()
    #expect(m.digits == [9])
    m.clear()
    #expect(m.digits.isEmpty)
}

// Packages/EMDesignSystem/Tests/EMDesignSystemTests/MoneyTextTests.swift
import Foundation
import Testing
@testable import EMDesignSystem

/// Il formato non lo scriviamo noi: lo chiediamo al sistema, che conosce
/// separatori e posizione del simbolo di ogni lingua. Qui si prova che glielo
/// stiamo davvero chiedendo — con la lingua fissata, o su un simulatore inglese
/// il test fallirebbe per il motivo sbagliato.
struct MoneyTextTests {
    private let italiano = Locale(identifier: "it_IT")

    @Test func italianPutsTheSymbolAfterTheAmount() {
        let testo = EMMoneyFormat.testo(cents: 1250, locale: italiano)
        #expect(testo.contains("12,50"))
        #expect(testo.contains("€"))
        #expect(testo.hasSuffix("€"))
    }

    @Test func centsBelowOneEuroKeepBothDecimals() {
        #expect(EMMoneyFormat.testo(cents: 5, locale: italiano).contains("0,05"))
        #expect(EMMoneyFormat.testo(cents: 50, locale: italiano).contains("0,50"))
    }

    /// I resi sono importi negativi e devono restare riconoscibili come tali.
    @Test func refundsKeepTheirSign() {
        let testo = EMMoneyFormat.testo(cents: -1250, locale: italiano)
        #expect(testo.contains("12,50"))
        #expect(testo.contains("-") || testo.contains("−"))
    }

    @Test func zeroIsNotEmpty() {
        #expect(EMMoneyFormat.testo(cents: 0, locale: italiano).contains("0,00"))
    }

    // Il denaro resta in centesimi interi fino all'ultimo passo: se qui entrasse
    // un Double, 1_000_000_01 centesimi tornerebbero arrotondati.
    @Test func largeAmountsStayExact() {
        #expect(EMMoneyFormat.testo(cents: 100_000_001, locale: italiano).contains("000.000,01"))
    }
}

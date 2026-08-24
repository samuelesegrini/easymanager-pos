public import SwiftUI
import AVFoundation

/// Il momento a cui l'app reagisce — non il modo in cui reagisce.
///
/// La distinzione conta perché **l'iPad non ha il Taptic Engine**: in cucina
/// l'aptica semplicemente non arriva, e la stessa occasione lì deve diventare un
/// suono. Chi chiama dichiara cosa è successo; come si sente lo decide qui.
public enum EMFeedbackOccasion: Sendable, CaseIterable {
    /// Qualcosa è andato a buon fine: comanda inviata, pagamento registrato.
    case confermato
    /// Un passo avanti nel flusso: riga al passe, portata richiamata.
    case avanzato
    /// **Un'azione che non si torna indietro**: scontrino battuto, reso emesso.
    case irreversibile
    /// Qualcosa è fallito.
    case errore
    /// Arriva lavoro nuovo e qualcuno deve accorgersene: comanda in cucina.
    case richiamo

    var sensory: SensoryFeedback {
        switch self {
        case .confermato: .success
        case .avanzato: .impact(weight: .light)
        case .irreversibile: .impact(weight: .heavy)
        case .errore: .error
        case .richiamo: .warning
        }
    }

    /// Se l'occasione merita di farsi sentire anche dove l'aptica non c'è.
    var suona: Bool {
        switch self {
        case .richiamo, .irreversibile, .errore: true
        case .confermato, .avanzato: false
        }
    }
}

/// Come questa postazione vuole essere avvisata.
///
/// Arriva dalla riga `stations` e la compone l'app: `EMDesignSystem` non conosce
/// `EMCore` e non deve iniziare adesso.
public struct EMFeedbackSettings: Sendable, Equatable {
    public var soundEnabled: Bool
    public var hapticsEnabled: Bool
    /// Da 0 a 100.
    public var volume: Int

    public init(soundEnabled: Bool = true, hapticsEnabled: Bool = true, volume: Int = 80) {
        self.soundEnabled = soundEnabled
        self.hapticsEnabled = hapticsEnabled
        self.volume = volume
    }

    /// Ciò che vale prima che la postazione sia configurata: tutto acceso.
    /// Una postazione muta per sbaglio è peggio di una rumorosa.
    public static let predefinite = EMFeedbackSettings()
}

public extension EnvironmentValues {
    /// Le impostazioni di avviso della postazione.
    @Entry var emFeedbackSettings: EMFeedbackSettings = .predefinite
}

/// Tiene vivo un solo lettore: ricrearlo a ogni suono introduce un ritardo
/// percepibile, e in cucina il ritardo è la differenza fra sentire il richiamo e
/// sentirlo dopo che è già passato qualcuno.
@MainActor
final class EMChimePlayer {
    static let shared = EMChimePlayer()
    private var player: AVAudioPlayer?

    private init() {}

    func play(volume: Int) {
        if player == nil {
            player = try? AVAudioPlayer(data: EMChime.wav())
            player?.prepareToPlay()
        }
        player?.volume = Float(max(0, min(100, volume))) / 100
        player?.currentTime = 0
        player?.play()
    }
}

private struct EMFeedbackModifier<T: Equatable>: ViewModifier {
    let occasion: EMFeedbackOccasion
    let trigger: T
    @Environment(\.emFeedbackSettings) private var settings
    @State private var pulsa = false

    func body(content: Content) -> some View {
        content
            // La pulsazione è per la cucina: rumorosa, luminosa e senza aptica.
            .overlay {
                if pulsa {
                    RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                        .stroke(EMPalette.accento(occasion == .errore ? .urgenza : .richiamo),
                                lineWidth: 4)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .sensoryFeedback(occasion.sensory, trigger: trigger) { _, _ in
                settings.hapticsEnabled
            }
            .onChange(of: trigger) { _, _ in
                if settings.soundEnabled && occasion.suona {
                    EMChimePlayer.shared.play(volume: settings.volume)
                }
                // L'annuncio non dipende dalle impostazioni: chi usa VoiceOver
                // deve sapere cosa e' successo anche a suono e aptica spenti.
                AccessibilityNotification.Announcement(occasion.annuncio).post()
                withAnimation(.easeOut(duration: 0.15)) { pulsa = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    withAnimation(.easeIn(duration: 0.3)) { pulsa = false }
                }
            }
    }
}

extension EMFeedbackOccasion {
    /// Cosa VoiceOver dice quando l'occasione scatta. Risolta qui, contro il
    /// bundle del pacchetto: una `LocalizedStringResource` costruita dentro un
    /// pacchetto cercherebbe la traduzione nel bundle principale.
    var annuncio: String {
        switch self {
        case .confermato: String(localized: "Fatto", bundle: .module)
        case .avanzato: String(localized: "Avanzato", bundle: .module)
        case .irreversibile: String(localized: "Emesso", bundle: .module)
        case .errore: String(localized: "Errore", bundle: .module)
        case .richiamo: String(localized: "Nuova comanda", bundle: .module)
        }
    }
}

public extension View {
    /// Fa sentire un'occasione quando `trigger` cambia.
    ///
    /// Rende aptica dove il motore c'è, suono dove non c'è, una pulsazione
    /// sempre, e **sempre** un annuncio a VoiceOver — che è la parte che oggi
    /// non esiste affatto.
    func emFeedback<T: Equatable>(_ occasion: EMFeedbackOccasion,
                                  trigger: T) -> some View {
        modifier(EMFeedbackModifier(occasion: occasion, trigger: trigger))
    }
}

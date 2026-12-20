import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Optionale KI-Kurzbeschreibung mit dem Sprachmodell des Systems (FoundationModels, ab macOS 26, braucht Apple Intelligence). Läuft
/// vollständig auf dem Gerät. Unter macOS 14/15, bei ausgeschalteter oder noch nicht bereiter Apple Intelligence liefert `zustand`
/// den Grund und `beschreibung(fuer:)` nil; die Facade lässt dann die extraktive Beschreibung der Textstufe stehen. Nur Freitext:
/// keine geführte Erzeugung (kein `@Generable`, keine KI-Schlagwörter) und nie `PrivateCloudComputeLanguageModel` (Netz).
/// (Paket 4, Werkzeuge/logik/p4-tags.md)
enum TagKI {

    enum Zustand: Equatable, Sendable {
        case bereit
        case nichtVerfuegbar(grund: String)      // Klartext für die Einstellungen
    }

    /// Das Kontextfenster hat unter macOS 26 4.096, unter macOS 27 8.192 Token (Anweisung + Eingabe + Antwort). Deutscher Text
    /// kostet ~4 Zeichen je Token (gemessen: 3,9–4,2) → 3.000 Zeichen ≈ 760 Token lassen auch unter macOS 26 reichlich Luft. Mehr
    /// Eingabe macht die Antwort nicht besser, nur langsamer.
    static let maxEingabeZeichen = 3_000
    static let minEingabeZeichen = 200      // kürzere Texte sind schon so kurz wie eine Beschreibung → keine 1–5 s Modellzeit dafür
    static let maxBeschreibungZeichen = 240

    /// Muss überall stehen, wo eine KI-Beschreibung angezeigt wird.
    static let kennzeichnung = "KI-generiert – bitte prüfen"

    static var zustand: Zustand {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return FMBackend.zustand }
        #endif
        return .nichtVerfuegbar(grund: "Benötigt macOS 26 oder neuer.")
    }

    /// Freitext-Antwort (1–2 Sätze). Nil bei jedem Problem – der Aufrufer fällt dann zurück.
    static func beschreibung(fuer text: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return await FMBackend.beschreibung(fuer: text) }
        #endif
        return nil
    }

    /// Wärmt das Modell vor (z. B. wenn der Nutzer die Funktion einschaltet). Kehrt sofort zurück.
    static func aufwaermen() {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { FMBackend.aufwaermen() }
        #endif
    }

    /// Reine Nachbearbeitung der Modellantwort (testbar ohne Modell).
    static func bereinigeAntwort(_ roh: String) -> String? {
        var s = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"„“”»«'"))
        for praefix in ["Zusammenfassung:", "Beschreibung:", "Kurzbeschreibung:"] where s.hasPrefix(praefix) {
            s = String(s.dropFirst(praefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        s = s.replacingOccurrences(of: "\n", with: " ")
        guard s.count >= 12, s.filter(\.isLetter).count >= 8 else { return nil }   // „-“, leere oder Müll-Antworten
        return TagKurzbeschreibung.kuerze(s, auf: maxBeschreibungZeichen)
    }

    static let anweisung = """
        Du hilfst bei der Verwaltung von Dateien und Dokumenten. Fasse den Inhalt in höchstens zwei kurzen \
        deutschen Sätzen zusammen, zusammen höchstens 220 Zeichen. Nenne nur, was im Text steht, und erfinde nichts. \
        Beginne nicht mit „Der Text“ oder „Dieses Dokument“. Wenn der Text keinen Sinn ergibt, antworte nur mit „-“.
        """

    static func eingabe(aus text: String) -> String {
        String(TagTextaufbereitung.bereinige(text, maxZeichen: maxEingabeZeichen).prefix(maxEingabeZeichen))
    }
}

#if canImport(FoundationModels)

@available(macOS 26.0, *)
enum FMBackend {

    static var zustand: TagKI.Zustand {
        let modell = SystemLanguageModel.default
        return zustand(fuer: modell.availability, deutsch: modell.supportsLocale(Locale(identifier: "de")))
    }

    /// Getrennt von `SystemLanguageModel`, damit sich jeder Zweig auch ohne ausgeschaltete Apple Intelligence testen lässt.
    static func zustand(fuer availability: SystemLanguageModel.Availability, deutsch: Bool) -> TagKI.Zustand {
        switch availability {
        case .available:
            return deutsch ? .bereit : .nichtVerfuegbar(grund: "Das Sprachmodell unterstützt Deutsch auf diesem Mac nicht.")
        case .unavailable(let grund):
            switch grund {
            case .deviceNotEligible:           return .nichtVerfuegbar(grund: "Dieser Mac unterstützt Apple Intelligence nicht.")
            case .appleIntelligenceNotEnabled: return .nichtVerfuegbar(grund: "Apple Intelligence ist in den Systemeinstellungen ausgeschaltet.")
            case .modelNotReady:               return .nichtVerfuegbar(grund: "Das Sprachmodell wird noch geladen – später erneut versuchen.")
            @unknown default:                  return .nichtVerfuegbar(grund: "Das Sprachmodell ist nicht verfügbar.")
            }
        }
    }

    static func aufwaermen() {
        guard zustand == .bereit else { return }
        LanguageModelSession(instructions: TagKI.anweisung).prewarm()
    }

    // Eine Sitzung je Anfrage: kein wachsendes Transkript, kein `concurrentRequests`-Fehler.
    // Fehler bewusst NICHT einzeln behandeln: `LanguageModelSession.GenerationError` ist ab macOS 27 veraltet
    // (Nachfolger `LanguageModelError`), ein pauschales catch gilt für beide Systeme.
    static func beschreibung(fuer text: String) async -> String? {
        guard zustand == .bereit else { return nil }
        let eingabe = TagKI.eingabe(aus: text)
        guard eingabe.count >= 40 else { return nil }
        do {
            let sitzung = LanguageModelSession(instructions: TagKI.anweisung)
            let antwort = try await sitzung.respond(to: "Text:\n\(eingabe)",
                                                    options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 120))
            return TagKI.bereinigeAntwort(antwort.content)
        } catch { return nil }
    }
}

#endif

import CoreGraphics
import EvalCore
import Foundation
import os
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Reads handwritten or printed formulas in a photo and writes them as lines of a
/// sheet. Vision reads the characters, and `RecognizedMath` rebuilds exponents and
/// fraction bars from where they lie. With Apple Intelligence (iOS 27 or later), the
/// on-device model also reads the image itself, fractions, exponents and roots
/// included; its reading is kept when it agrees with Vision's, since a model that
/// misses the image can make up plausible formulas. The image never leaves the device.
enum FormulaRecognizer {
    enum Engine: Sendable {
        case appleIntelligence, textRecognition
    }

    struct Recognition: Sendable {
        let lines: [String]
        let engine: Engine
    }

    enum Failure: LocalizedError {
        case nothingRead

        var errorDescription: String? {
            String(localized: "Aucune formule n’a été reconnue. Rapprochez-vous, éclairez la page et ajustez le cadre autour de la formule.")
        }
    }

    private static let logger = Logger(subsystem: "com.atom.Eval", category: "Scanner")

    /// Whether this device reads formulas at all: Vision's text recognition needs iOS 18.
    static var isSupported: Bool {
        if #available(iOS 18, *) { return true }
        return false
    }

    /// The engine a recognition would use now.
    static var engine: Engine {
        unavailabilityReason == nil ? .appleIntelligence : .textRecognition
    }

    /// Why Apple Intelligence cannot read images on this device now; nil when it can.
    static var unavailabilityReason: LocalizedStringResource? {
        #if canImport(FoundationModels)
        guard #available(iOS 27, *) else { return "La lecture par Apple Intelligence nécessite iOS 27." }
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.capabilities.contains(.vision) ? nil
                : "Le modèle d’Apple Intelligence de cet appareil ne lit pas les images."
        case .unavailable(.deviceNotEligible):
            return "Cet appareil ne prend pas en charge Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Apple Intelligence est désactivée. Activez-la dans Réglages › Apple Intelligence et Siri pour une lecture fiable."
        case .unavailable(.modelNotReady):
            return "Le modèle d’Apple Intelligence est en cours de préparation. Réessayez plus tard pour une lecture fiable."
        case .unavailable:
            return "Apple Intelligence n’est pas disponible sur cet appareil."
        }
        #else
        return "La lecture par Apple Intelligence nécessite iOS 27."
        #endif
    }

    /// The lines read in `image`, top to bottom.
    static func recognize(_ image: CGImage) async throws -> Recognition {
        guard #available(iOS 18, *) else { throw Failure.nothingRead }
        let textLines = RecognizedMath.lines(from: try await readText(image))
        #if canImport(FoundationModels)
        if #available(iOS 27, *), engine == .appleIntelligence {
            do {
                let lines = try await readWithModel(image)
                if !lines.isEmpty, textLines.isEmpty || RecognizedMath.agreement(lines, textLines) >= 0.3 {
                    return Recognition(lines: lines, engine: .appleIntelligence)
                }
                logger.notice("Apple Intelligence's reading differs from the text recognizer's: kept the latter.")
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                logger.notice("Apple Intelligence could not read the image: \(error.localizedDescription, privacy: .public)")
            }
        }
        #endif
        guard !textLines.isEmpty else { throw Failure.nothingRead }
        return Recognition(lines: textLines, engine: .textRecognition)
    }

    // MARK: Vision

    @available(iOS 18, *)
    private static func readText(_ image: CGImage) async throws -> [RecognizedMath.Fragment] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Formulas are not words: a dictionary would turn « mv » into « me ».
        request.usesLanguageCorrection = false
        let languages = EvalLanguage.current == .spanish ? ["es-ES", "en-US", "fr-FR"] : ["fr-FR", "en-US"]
        request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        let observations = try await request.perform(on: image, orientation: nil)
        return observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string
            let characters = text.indices.map { index in
                candidate.boundingBox(for: index..<text.index(after: index)).map { box($0.boundingBox) }
            }
            return RecognizedMath.Fragment(text: text, box: box(observation.boundingBox),
                                           characterBoxes: characters.contains(nil) ? nil : characters.compactMap { $0 })
        }
    }

    /// Vision's rectangle, whose origin is at the lower left, with y growing downward.
    @available(iOS 18, *)
    private static func box(_ rect: NormalizedRect) -> RecognizedMath.Box {
        let flipped = rect.verticallyFlipped()
        return RecognizedMath.Box(x: flipped.origin.x, y: flipped.origin.y, width: flipped.width, height: flipped.height)
    }

    // MARK: Apple Intelligence

    #if canImport(FoundationModels)
    @available(iOS 27, *)
    private static func readWithModel(_ image: CGImage) async throws -> [String] {
        let session = LanguageModelSession(instructions: FormulaReadingPrompt.instructions)
        let response = try await session.respond(generating: RecognizedSheet.self,
                                                  options: GenerationOptions(samplingMode: .greedy)) {
            FormulaReadingPrompt.request
            Attachment(image)
        }
        // The model sometimes cuts a formula after an operator.
        return RecognizedMath.joiningBrokenLines(response.content.lines.map(RecognizedMath.normalized))
    }
    #endif
}

/// What the model is asked, in the language of the app, so that it does not translate the
/// words of a photo. Short and without examples: a small model copies the examples of a
/// long prompt when it cannot read the image.
private enum FormulaReadingPrompt {
    static var request: String {
        switch EvalLanguage.current {
        case .french: "Recopie les formules de cette image."
        case .english: "Copy the formulas in this image."
        case .spanish: "Copia las fórmulas de esta imagen."
        }
    }

    static var schema: String {
        switch EvalLanguage.current {
        case .french: "Les lignes d’une feuille de calcul recopiées depuis une image"
        case .english: "The lines of a calculation sheet copied from an image"
        case .spanish: "Las líneas de una hoja de cálculo copiadas de una imagen"
        }
    }

    static var lines: String {
        switch EvalLanguage.current {
        case .french: "Une ligne par ligne de l’image, de haut en bas"
        case .english: "One line for each line of the image, from top to bottom"
        case .spanish: "Una línea por cada línea de la imagen, de arriba abajo"
        }
    }

    static var instructions: String {
        let hasPoint = EvalLanguage.decimalSeparator == "."
        return switch EvalLanguage.current {
        case .french: """
            Tu transcris fidèlement les formules visibles dans une image, pour une calculatrice, sans \
            rien inventer ni compléter. Chaque ligne écrite dans l’image donne une seule ligne de ta \
            réponse, entière, de haut en bas. Écris les exposants avec ^, les fractions avec / et des \
            parenthèses, la racine carrée avec sqrt(…), les décimaux avec \(hasPoint ? "un point" : "une virgule"). Ne calcule rien \
            et ne résous rien. Si l’image ne contient aucune formule, renvoie une liste vide.
            """
        case .english: """
            You faithfully transcribe the formulas visible in an image, for a calculator, without \
            inventing or completing anything. Each line written in the image gives a single line of \
            your answer, whole, from top to bottom. Write exponents with ^, fractions with / and \
            parentheses, the square root with sqrt(…), decimals with a \(hasPoint ? "point" : "comma"). Do not compute \
            or solve anything. If the image contains no formula, return an empty list.
            """
        case .spanish: """
            Transcribes fielmente las fórmulas visibles en una imagen, para una calculadora, sin \
            inventar ni completar nada. Cada línea escrita en la imagen da una sola línea de tu \
            respuesta, entera, de arriba abajo. Escribe los exponentes con ^, las fracciones con / y \
            paréntesis, la raíz cuadrada con sqrt(…), los decimales con \(hasPoint ? "un punto" : "una coma"). No calcules \
            ni resuelvas nada. Si la imagen no contiene ninguna fórmula, devuelve una lista vacía.
            """
        }
    }
}

#if canImport(FoundationModels)
@available(iOS 27, *)
@Generable(description: FormulaReadingPrompt.schema)
private struct RecognizedSheet {
    @Guide(description: FormulaReadingPrompt.lines, .maximumCount(60))
    var lines: [String]
}
#endif

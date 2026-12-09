import Foundation
#if canImport(FoundationModels) && !os(tvOS)
import FoundationModels
#endif

enum FoundationModelBridge {
    static func respond(_ id: String, prompt: String, instructions: String?) {
        #if canImport(FoundationModels) && !os(tvOS)
        if #available(iOS 26.0, macOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard case .available = model.availability else {
                answerRequest(id, "error", "unavailable")
                return
            }
            Task {
                do {
                    let session: LanguageModelSession
                    if let instructions, !instructions.isEmpty {
                        session = LanguageModelSession(instructions: instructions)
                    } else {
                        session = LanguageModelSession()
                    }
                    let response = try await session.respond(to: prompt)
                    answerRequest(id, "ok", response.content)
                } catch {
                    answerRequest(id, "error", error.localizedDescription)
                }
            }
            return
        }
        #endif
        answerRequest(id, "error", "unavailable")
    }
}

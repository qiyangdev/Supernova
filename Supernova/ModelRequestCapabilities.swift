import Foundation
import OpenAI

enum ConversationModel: Hashable {
    case openAI(Model)
    case ollama(String, host: URL)

    var name: String {
        switch self {
        case .openAI(let model), .ollama(let model, _): model
        }
    }

    var isOllama: Bool {
        if case .ollama = self { return true }
        return false
    }

    var supportedReasoningEfforts: [ModelSpec.ReasoningEffort] {
        guard case .openAI(let model) = self else { return [] }
        return model.supportedReasoningEfforts
    }

    var supportsFastMode: Bool {
        guard case .openAI(let model) = self else { return false }
        return model.supportsFastMode
    }
}

extension Model {
    var supportedReasoningEfforts: [ModelSpec.ReasoningEffort] {
        guard let spec = ModelSpec.all.first(where: { $0.id == self }) else { return [] }
        return ModelSpec.ReasoningEffort.allCases.filter(spec.reasoningEfforts.contains)
    }

    var contextWindowSize: Int? {
        // Published context windows for the models in the current picker.
        switch self {
        case .gpt6_astra, .gpt6_sol, .gpt6_luna, .gpt5_6_sol, .gpt5_6_terra, .gpt5_6_luna:
            1_050_000
        default:
            nil
        }
    }

    var supportsFastMode: Bool {
        // https://developers.openai.com/api/docs/guides/fast-mode
        switch self {
        case .gpt6_astra, .gpt6_sol, .gpt6_luna, .gpt5_6_sol:
            true
        default:
            false
        }
    }
}

struct ContextWindowUsage: Equatable {
    let model: String
    let totalTokens: Int

    var fraction: Double? {
        guard let limit = model.contextWindowSize else { return nil }
        return Double(totalTokens) / Double(limit)
    }
}

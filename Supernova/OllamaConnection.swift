import Foundation
import Observation
import Ollama

@MainActor
@Observable
final class OllamaConnection {
    enum Status: Equatable {
        case idle
        case checking
        case connected([String])
        case failed(ReplyFailure)
    }

    private static let settingsKey = "ollamaServer"
    private let defaults: UserDefaults
    private(set) var host: URL?
    private(set) var status: Status = .idle
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        host = defaults.string(forKey: Self.settingsKey).flatMap(Self.serverURL)
    }

    var availableModels: [ConversationModel] {
        guard let host, case .connected(let names) = status else { return [] }
        return names.map { .ollama($0, host: host) }
    }

    static func serverURL(_ address: String) -> URL? {
        guard var components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
            let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = components.host, !host.isEmpty,
            components.port.map({ (1...65535).contains($0) }) ?? true,
            components.user == nil, components.password == nil,
            components.query == nil, components.fragment == nil,
            components.path.isEmpty || components.path == "/"
        else { return nil }

        components.scheme = scheme
        components.host = host.lowercased()
        components.path = ""
        return components.url
    }

    func loadSavedHost() {
        guard status == .idle, let host else { return }
        refresh(host)
    }

    func connect(to host: URL) {
        self.host = host
        defaults.set(host.absoluteString, forKey: Self.settingsKey)
        refresh(host)
    }

    func disconnect() {
        refreshTask?.cancel()
        refreshTask = nil
        host = nil
        status = .idle
        defaults.removeObject(forKey: Self.settingsKey)
    }

    private func refresh(_ host: URL) {
        refreshTask?.cancel()
        status = .checking
        refreshTask = Task { [weak self] in
            let result: Status
            do {
                let response = try await Client(host: host).listModels()
                let names = response.models.map(\.name)
                    .filter { Ollama.Model.ID(rawValue: $0) != nil }
                result = .connected(Set(names).sorted())
            } catch {
                result = .failed(Self.classify(error))
            }
            guard !Task.isCancelled else { return }
            self?.status = result
            self?.refreshTask = nil
        }
    }

    static func stream(
        host: URL,
        model: String,
        history: [ConversationPromptMessage],
        onDelta: (String) -> Void
    ) async throws {
        guard let modelID = Ollama.Model.ID(rawValue: model) else {
            throw ReplyFailure.modelUnavailable
        }
        let messages: [Chat.Message] = history.map {
            switch $0 {
            case .user(let text): .user(text)
            case .assistant(let text): .assistant(text)
            }
        }
        do {
            let stream = try Client(host: host).chatStream(
                model: modelID, messages: messages, think: false
            )
            for try await chunk in stream {
                try Task.checkCancellation()
                onDelta(chunk.message.content)
                if chunk.done { return }
            }
        } catch {
            try Task.checkCancellation()
            throw classify(error, isChat: true)
        }
        try Task.checkCancellation()
        throw ReplyFailure.interrupted
    }

    private static func classify(_ error: any Error, isChat: Bool = false) -> ReplyFailure {
        if let clientError = error as? Client.Error,
            case .responseError(let response, _) = clientError
        {
            switch response.statusCode {
            case 404 where isChat: return .modelUnavailable
            case 408, 504: return .timedOut
            case 413: return .contextLimit
            case 429: return .rateLimited
            case 500...599: return .ollamaUnavailable
            default: return .requestFailed
            }
        }
        return ReplyFailure(classifying: error)
    }
}

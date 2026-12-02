import Foundation
import Observation
import OpenAI

@MainActor
@Observable
final class OpenAIConnection {
    enum Status: Equatable {
        case idle
        case missingKey
        case checking
        case connected([Model])
        case failed(ReplyFailure)
    }

    private(set) var status: Status = .idle
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    private let listModels: (String) async throws -> [Model]

    init(listModels: @escaping (String) async throws -> [Model] = OpenAIConnection.fetchModels) {
        self.listModels = listModels
    }

    var availableModels: [Model] {
        guard case .connected(let models) = status else { return [] }
        return models
    }

    func loadSavedKey() async {
        guard status == .idle else { return }
        do {
            let key = try await OpenAIKeyStore.shared.load()
            guard status == .idle else { return }
            refresh(for: key ?? "")
        } catch {
            guard status == .idle else { return }
            status = .failed(.keychainUnavailable)
        }
    }

    @discardableResult
    func refresh(for key: String) -> Task<Void, Never>? {
        refreshTask?.cancel()
        guard !key.isEmpty else {
            refreshTask = nil
            status = .missingKey
            return nil
        }

        status = .checking
        let task = Task { [weak self, listModels] in
            let result: Status
            do {
                let models = try await listModels(key)
                let supported = Model.allModels(satisfying: .init(supportedEndpoints: [.responses]))
                    .subtracting([.computer_use_preview])
                result = .connected(supported.intersection(models).sorted(by: >))
            } catch {
                result = .failed(ReplyFailure(classifying: error))
            }
            guard !Task.isCancelled else { return }
            self?.status = result
            self?.refreshTask = nil
        }
        refreshTask = task
        return task
    }

    private static func fetchModels(key: String) async throws -> [Model] {
        #if DEBUG
            if let fixture = ProcessInfo.processInfo.environment["SUPERNOVA_UI_TEST_MODELS"] {
                guard key == "fixture-key" else { throw ReplyFailure.authentication }
                return fixture.split(separator: ",").map(String.init)
            }
        #endif
        return try await OpenAI(apiToken: key).models().data.map(\.id)
    }
}

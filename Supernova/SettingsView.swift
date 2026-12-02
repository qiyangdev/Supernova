import SwiftUI
import SwiftUIIntrospect

struct SettingsView: View {
    private static let formCoordinateSpace = "settingsForm"

    let connection: OpenAIConnection
    let ollama: OllamaConnection

    @Environment(\.dismiss) private var dismiss

    @State private var apiKey = ""
    @State private var savedKey: String?
    @State private var apiKeyFrame: CGRect = .null
    @State private var isSaving = false
    @State private var isCancelling = false
    @State private var isDiscardConfirmationPresented = false
    @State private var errorMessage: LocalizedStringResource?

    @FocusState private var isAPIKeyFocused: Bool

    private var trimmedKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasUnsavedChanges: Bool {
        guard let savedKey else { return false }
        return trimmedKey != savedKey
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("API Key", text: $apiKey)
                        #if os(iOS) || os(visionOS)
                            .textInputAutocapitalization(.never)
                            .introspect(
                                .secureField,
                                on: .iOS(.v26, .v27),
                                .visionOS(.v27)
                            ) { textField in
                                textField.clearButtonMode = .always
                            }
                        #endif
                        .autocorrectionDisabled()
                        .focused($isAPIKeyFocused)
                        .onSubmit { isAPIKeyFocused = false }
                        .disabled(savedKey == nil || isSaving)
                        .accessibilityIdentifier("openAIAPIKey")
                        .onGeometryChange(for: CGRect.self) { geometry in
                            geometry.frame(in: .named(Self.formCoordinateSpace))
                        } action: { frame in
                            apiKeyFrame = frame
                        }
                } header: {
                    HStack {
                        Text("OpenAI")
                        Spacer()
                        Button("Test Connection", action: testConnection)
                            .buttonStyle(.borderless)
                            .disabled(savedKey == nil || trimmedKey.isEmpty || isSaving
                                || (connection.status == .checking && !hasUnsavedChanges))
                            .accessibilityIdentifier("testOpenAIConnection")
                    }
                } footer: {
                    connectionFooter
                }
                Section {
                    NavigationLink("Ollama") {
                        OllamaSettingsView(connection: ollama)
                    }
                    .accessibilityIdentifier("ollamaSettings")
                }
            }
            .formStyle(.grouped)
            .coordinateSpace(.named(Self.formCoordinateSpace))
            .contentShape(Rectangle())
            .simultaneousGesture(
                SpatialTapGesture(
                    coordinateSpace: .named(Self.formCoordinateSpace)
                )
                .onEnded { tap in
                    if !apiKeyFrame.contains(tap.location) {
                        isAPIKeyFocused = false
                    }
                }
            )
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel, action: cancel)
                        .disabled(isSaving)
                        .accessibilityIdentifier("cancelSettings")
                }
            }
            .task {
                do {
                    let key = try await OpenAIKeyStore.shared.load() ?? ""
                    apiKey = key
                    savedKey = key
                } catch {
                    errorMessage = "Unable to load the API key from Keychain."
                }
            }
        }
        .onChange(of: isAPIKeyFocused) { _, isFocused in
            if !isFocused { saveKeyIfNeeded() }
        }
        .onChange(of: apiKey) {
            if !isAPIKeyFocused { saveKeyIfNeeded() }
        }
        .alert("Discard changes?", isPresented: $isDiscardConfirmationPresented)
        {
            Button("Keep Editing", role: .cancel) {
                isAPIKeyFocused = true
                isCancelling = false
            }
            Button("Discard", role: .destructive) { dismiss() }
        } message: {
            Text("Your unsaved change to the OpenAI API key will be lost.")
        }
        .onDisappear { saveKeyIfNeeded() }
        .interactiveDismissDisabled(isSaving || isCancelling)
        #if os(macOS)
            .frame(minWidth: 420, minHeight: 240)
            .onExitCommand(perform: cancel)
        #endif
    }

    @ViewBuilder
    private var connectionFooter: some View {
        if let errorMessage {
            Text(errorMessage)
                .foregroundStyle(.red)
        } else if hasUnsavedChanges {
            Text("Test the connection to check which models this key can access.")
        } else {
            switch connection.status {
            case .idle, .missingKey:
                Text("Enter an API key to check which models it can access.")
            case .checking:
                ProgressView("Checking OpenAI connection…")
                    .controlSize(.small)
                    .accessibilityIdentifier("openAIConnectionChecking")
            case .connected(let models):
                if models.isEmpty {
                    Text("Connected to OpenAI. This key has no supported conversation models.")
                } else {
                    Text("Connected to OpenAI. Models available: \(models.count).")
                        .accessibilityIdentifier("openAIConnectionSuccess")
                }
            case .failed(let failure):
                Text(connectionFailureMessage(failure))
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("openAIConnectionFailure")
            }
        }
    }

    private func connectionFailureMessage(_ failure: ReplyFailure) -> LocalizedStringResource {
        switch failure {
        case .authentication: "OpenAI rejected this API key. Check the key and try again."
        case .accessDenied: "This key can’t list models. Check your OpenAI project permissions."
        case .keychainUnavailable: "Unable to load the API key from Keychain."
        case .networkUnavailable: "Couldn’t reach OpenAI. Check your network and try again."
        case .timedOut: "The connection timed out. Try again."
        case .rateLimited, .requestLimit: "OpenAI rate limited the connection. Wait and try again."
        case .serviceUnavailable: "OpenAI is temporarily unavailable. Try again later."
        default: "Couldn’t check the OpenAI connection. Try again."
        }
    }

    private func testConnection() {
        guard !isSaving, !isCancelling, !trimmedKey.isEmpty else { return }
        isAPIKeyFocused = false
        if hasUnsavedChanges {
            saveKeyIfNeeded()
        } else {
            errorMessage = nil
            connection.refresh(for: trimmedKey)
        }
    }

    private func cancel() {
        guard !isSaving, !isCancelling else { return }
        isCancelling = true
        if hasUnsavedChanges {
            isDiscardConfirmationPresented = true
        } else {
            dismiss()
        }
    }

    private func saveKeyIfNeeded() {
        guard hasUnsavedChanges, !isSaving, !isCancelling else { return }
        let key = trimmedKey
        isSaving = true

        Task {
            defer { isSaving = false }

            do {
                try await OpenAIKeyStore.shared.save(key)
                self.savedKey = key
                errorMessage = nil
                connection.refresh(for: key)
            } catch {
                errorMessage = "Unable to save the API key to Keychain."
            }
        }
    }
}

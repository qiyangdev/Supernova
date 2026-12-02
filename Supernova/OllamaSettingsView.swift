import SwiftUI

struct OllamaSettingsView: View {
    let connection: OllamaConnection

    @State private var address: String
    @FocusState private var isAddressFocused: Bool

    init(connection: OllamaConnection) {
        self.connection = connection
        _address = State(initialValue: connection.host?.absoluteString ?? "")
    }

    private var host: URL? { OllamaConnection.serverURL(address) }

    var body: some View {
        Form {
            Section {
                TextField("Server URL", text: $address, prompt: Text("http://localhost:11434"))
                    #if os(iOS) || os(visionOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .focused($isAddressFocused)
                    .onSubmit(connect)
                    .accessibilityIdentifier("ollamaServerURL")
            } footer: {
                connectionStatus
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Ollama")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Connect", action: connect)
                    .disabled(host == nil || (host == connection.host && connection.status == .checking))
                    .accessibilityIdentifier("connectOllama")
            }
            if connection.host != nil {
                ToolbarItem {
                    Button("Disconnect", systemImage: "link.badge.minus") {
                        connection.disconnect()
                        address = ""
                    }
                    .accessibilityIdentifier("disconnectOllama")
                }
            }
        }
    }

    @ViewBuilder
    private var connectionStatus: some View {
        if host == nil && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Enter an HTTP or HTTPS server URL with no path.")
                .foregroundStyle(.red)
        } else if host != connection.host || connection.status == .idle {
            Text("Enter the URL of a running Ollama server.")
        } else {
            switch connection.status {
            case .idle:
                EmptyView()
            case .checking:
                ProgressView("Connecting to Ollama…")
                    .controlSize(.small)
            case .connected(let models):
                if models.isEmpty {
                    Text("Connected. No models are installed on this server.")
                } else {
                    Text("Connected. Models available: \(models.count).")
                }
            case .failed(.networkUnavailable):
                Text("Couldn’t reach the server. Check the URL and your network.")
                    .foregroundStyle(.red)
            case .failed(.timedOut):
                Text("The connection timed out. Try again.")
                    .foregroundStyle(.red)
            case .failed:
                Text("Couldn’t list models. Check that the URL points to an Ollama server.")
                    .foregroundStyle(.red)
            }
        }
    }

    private func connect() {
        guard let host, host != connection.host || connection.status != .checking else { return }
        isAddressFocused = false
        address = host.absoluteString
        connection.connect(to: host)
    }
}

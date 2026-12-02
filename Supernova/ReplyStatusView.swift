import SwiftUI
import ThinkingOrbs

struct ReplyStatusView: View {
    let status: ReplyStatus
    let failure: ReplyFailure?
    let isRetryDisabled: () -> Bool
    let retry: () -> Void

    var body: some View {
        let retryDisabled = isRetryDisabled()
        Button(action: retry) {
            Label {
                Text(message)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "arrow.clockwise")
            }
        }
        .buttonStyle(.plain)
        .disabled(retryDisabled)
        .accessibilityHint("Retries this reply.")
        .accessibilityIdentifier("retryReply")
        .font(.callout)
        .foregroundStyle(.tint)
        .opacity(retryDisabled ? 0.5 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var message: LocalizedStringResource {
        switch failure {
        case .keychainUnavailable: "Couldn’t read the API key from Keychain."
        case .authentication: "Authentication failed. Check the API key in Config."
        case .accessDenied: "Access denied. Check your OpenAI project permissions."
        case .modelUnavailable: "Model unavailable. Choose another model."
        case .serviceTierUnavailable: "Service tier unavailable. Check Fast Mode."
        case .quotaExceeded: "API quota exhausted. Check OpenAI billing and limits."
        case .rateLimited: "Rate limit reached. Wait before retrying."
        case .requestLimit: "OpenAI request limit reached. Check usage and limits."
        case .networkUnavailable: "Connection failed. Check your network."
        case .timedOut: "Request timed out. Try again."
        case .serviceUnavailable: "OpenAI is temporarily unavailable. Try again later."
        case .ollamaUnavailable: "Ollama couldn’t process the request. Check the server and try again."
        case .contextLimit: "Request is too large. Shorten the conversation."
        case .outputLimit: "The reply reached its output limit."
        case .contentFiltered: "OpenAI stopped the reply due to a content filter."
        case .missingAPIKey, .interrupted, .requestFailed, nil:
            switch status {
            case .stopped: "Stopped"
            case .interrupted: "Reply interrupted"
            case .failed, .completed: "Couldn’t get a reply"
            }
        }
    }
}

struct RetryActivityView: View {
    var body: some View {
        ThinkingOrbLabel("Retrying…", design: .breathing, size: .small)
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

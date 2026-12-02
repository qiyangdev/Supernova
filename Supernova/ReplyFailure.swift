import Foundation
import OpenAI

enum ReplyFailure: String, Error {
    case missingAPIKey
    case keychainUnavailable
    case authentication
    case accessDenied
    case modelUnavailable
    case serviceTierUnavailable
    case quotaExceeded
    case rateLimited
    case requestLimit
    case networkUnavailable
    case timedOut
    case serviceUnavailable
    case ollamaUnavailable
    case contextLimit
    case outputLimit
    case contentFiltered
    case interrupted
    case requestFailed

    init(classifying error: any Error) {
        switch error {
        case let failure as Self:
            self = failure
        case let response as APIErrorResponse:
            self.init(code: response.error.code, type: response.error.type, parameter: response.error.param)
        case let error as APIError:
            self.init(code: error.code, type: error.type, parameter: error.param)
        case OpenAIError.statusError(_, let status):
            switch status {
            case 401: self = .authentication
            case 403: self = .accessDenied
            case 408, 504: self = .timedOut
            case 413: self = .contextLimit
            case 429: self = .requestLimit
            case 500...599: self = .serviceUnavailable
            default: self = .requestFailed
            }
        case let error as URLError:
            switch error.code {
            case .timedOut:
                self = .timedOut
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed, .dataNotAllowed:
                self = .networkUnavailable
            default:
                self = .requestFailed
            }
        default:
            self = .requestFailed
        }
    }

    init(code: String?, type: String? = nil, parameter: String? = nil) {
        self = Self.classify(code) ?? Self.classify(type)
            ?? (parameter == "service_tier" ? .serviceTierUnavailable : .requestFailed)
    }

    private static func classify(_ identifier: String?) -> Self? {
        switch identifier {
        case "invalid_api_key", "authentication_error":
            .authentication
        case "permission_denied", "permission_error", "insufficient_permissions",
            "organization_deactivated", "ip_not_authorized", "unsupported_country_region_territory":
            .accessDenied
        case "model_not_found", "model_not_available":
            .modelUnavailable
        case "invalid_service_tier", "unsupported_service_tier":
            .serviceTierUnavailable
        case "insufficient_quota", "credit_balance_exhausted", "billing_hard_limit_reached",
            "organization_spend_limit_exceeded", "project_spend_limit_exceeded",
            "organization_usage_limit_exceeded":
            .quotaExceeded
        case "rate_limit_exceeded", "rate_limit_error", "slow_down":
            .rateLimited
        case "server_error", "internal_server_error", "server_is_overloaded", "service_unavailable_error":
            .serviceUnavailable
        case "context_length_exceeded", "max_messages":
            .contextLimit
        case "max_output_tokens":
            .outputLimit
        case "content_filter", "content_policy_violation", "bio_policy", "misalignment_policy_violation":
            .contentFiltered
        default:
            nil
        }
    }
}

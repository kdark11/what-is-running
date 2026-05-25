import Foundation

public enum LocalPortAddress: String, CaseIterable, Sendable {
    case loopbackIPv4 = "127.0.0.1"
    case loopbackIPv6 = "::1"
    case wildcard = "0.0.0.0"
    case wildcardIPv6 = "::"

    public var displayValue: String {
        switch self {
        case .loopbackIPv4:
            return "127.0.0.1"
        case .loopbackIPv6:
            return "::1"
        case .wildcard:
            return "0.0.0.0"
        case .wildcardIPv6:
            return "::"
        }
    }

    public var endpointDisplayName: String {
        switch self {
        case .loopbackIPv4, .loopbackIPv6:
            return "localhost"
        case .wildcard, .wildcardIPv6:
            return "all interfaces"
        }
    }

    public static func isRelevant(_ address: String) -> Bool {
        LocalPortAddress(rawValue: address) != nil
    }

    public static func friendlyEndpointDescription(address: String?, port: Int?) -> String {
        guard let address, let port else {
            return "no listening port"
        }

        if let localAddress = LocalPortAddress(rawValue: address) {
            return "\(localAddress.endpointDisplayName):\(port)"
        }

        return "\(address):\(port)"
    }
}

import Foundation

struct TerminalStyle: Sendable {
    let useColor: Bool

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        useColor = environment["NO_COLOR"] == nil && environment["TERM"] != "dumb"
    }

    func dim(_ value: String) -> String {
        color(value, code: "2")
    }

    func bold(_ value: String) -> String {
        color(value, code: "1")
    }

    func cyan(_ value: String) -> String {
        color(value, code: "36")
    }

    func green(_ value: String) -> String {
        color(value, code: "32")
    }

    func yellow(_ value: String) -> String {
        color(value, code: "33")
    }

    func red(_ value: String) -> String {
        color(value, code: "31")
    }

    func magenta(_ value: String) -> String {
        color(value, code: "35")
    }

    private func color(_ value: String, code: String) -> String {
        useColor ? "\u{001B}[\(code)m\(value)\u{001B}[0m" : value
    }
}

enum Terminal {
    static var width: Int {
        let value = ProcessInfo.processInfo.environment["COLUMNS"].flatMap(Int.init) ?? 100
        return min(max(value, 72), 140)
    }

    static var clearScreen: String {
        "\u{001B}[2J\u{001B}[H"
    }
}

import Foundation

extension Sequence where Element: Equatable {
    func uniqued() -> [Element] {
        var values: [Element] = []
        for element in self where !values.contains(element) {
            values.append(element)
        }
        return values
    }
}

extension Sequence {
    func uniqued<ID: Hashable>(by identifier: (Element) -> ID) -> [Element] {
        var seen = Set<ID>()
        return filter { seen.insert(identifier($0)).inserted }
    }
}

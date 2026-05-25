import Foundation

extension String {
    func clipped(to width: Int) -> String {
        guard width > 0 else {
            return ""
        }

        if count <= width {
            return self
        }

        if width == 1 {
            return "…"
        }

        return String(prefix(width - 1)) + "…"
    }

    func padded(to width: Int) -> String {
        let clippedValue = clipped(to: width)
        guard clippedValue.count < width else {
            return clippedValue
        }

        return clippedValue + String(repeating: " ", count: width - clippedValue.count)
    }
}

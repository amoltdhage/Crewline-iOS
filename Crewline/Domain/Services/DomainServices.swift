import Foundation

// MARK: - Domain Services (Pure Swift)

public enum DomainError: LocalizedError, Equatable, Sendable {
    case notFound(String)
    case unauthorized(String)
    case invalidStateTransition(from: WorkOrderState, to: WorkOrderState)
    case missingClosureEvidence(String)
    case blockerReasonRequired
    case rejectionNoteRequired
    case validationFailed(String)
    case persistenceFailure(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let msg): return "Not found: \(msg)"
        case .unauthorized(let msg): return msg
        case .invalidStateTransition(let from, let to):
            return "Cannot transition from \(from.displayName) to \(to.displayName)."
        case .missingClosureEvidence(let detail):
            return "Required evidence missing: \(detail)"
        case .blockerReasonRequired:
            return "Please select a blocker reason and add a note."
        case .rejectionNoteRequired:
            return "A rejection note is required when returning a job."
        case .validationFailed(let msg):
            return msg
        case .persistenceFailure(let msg):
            return "Storage error: \(msg)"
        }
    }
}

/// Thread-safe monotonic Crockford Base32 ULID generator (PRD §10).
public enum ULIDGenerator {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let lock = NSLock()
    nonisolated(unsafe) private static var lastTimestampMs: UInt64 = 0
    nonisolated(unsafe) private static var lastRandomBytes: [UInt8] = Array(repeating: 0, count: 10)

    public static func generate(date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }

        let tsMs = UInt64(max(0, date.timeIntervalSince1970 * 1000.0))
        var randomBytes = [UInt8](repeating: 0, count: 10)

        if tsMs == lastTimestampMs {
            // Increment 80-bit random component monotonically
            randomBytes = lastRandomBytes
            for i in stride(from: 9, through: 0, by: -1) {
                if randomBytes[i] < 255 {
                    randomBytes[i] &+= 1
                    break
                } else {
                    randomBytes[i] = 0
                }
            }
        } else {
            lastTimestampMs = tsMs
            for i in 0..<10 {
                randomBytes[i] = UInt8.random(in: 0...255)
            }
        }
        lastRandomBytes = randomBytes

        var chars = [Character](repeating: "0", count: 26)
        // Encode 48-bit timestamp into first 10 chars
        var ts = tsMs
        for i in stride(from: 9, through: 0, by: -1) {
            chars[i] = alphabet[Int(ts & 0x1F)]
            ts >>= 5
        }

        // Encode 80-bit random into last 16 chars
        var bitBuffer: UInt64 = 0
        var bitsInBuffer = 0
        var byteIndex = 0
        for charIndex in 10..<26 {
            while bitsInBuffer < 5 && byteIndex < 10 {
                bitBuffer = (bitBuffer << 8) | UInt64(randomBytes[byteIndex])
                bitsInBuffer += 8
                byteIndex += 1
            }
            let shift = bitsInBuffer - 5
            let idx = Int((bitBuffer >> shift) & 0x1F)
            bitsInBuffer -= 5
            chars[charIndex] = alphabet[idx]
        }

        return String(chars)
    }
}

public protocol DateProviding: Sendable {
    func now() -> Date
}

public struct SystemDateProvider: DateProviding {
    public init() {}
    public func now() -> Date { Date() }
}

/// WCAG 2.2 AA contrast verification utility (Design System §5.11).
public enum AccessibilityContrastHelper {
    public static func relativeLuminance(hex: String) -> Double {
        let cleaned = hex.replacingOccurrences(of: "#", with: "")
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    public static func contrastRatio(foregroundHex: String, backgroundHex: String) -> Double {
        let l1 = relativeLuminance(hex: foregroundHex)
        let l2 = relativeLuminance(hex: backgroundHex)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

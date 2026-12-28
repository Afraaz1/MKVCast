import Foundation

/// The last few thousand log lines, kept so a cast that went wrong can be shared from the player.
/// AetherEngine calls it from its own threads, so everything goes through one queue.
final class DiagnosticLog: @unchecked Sendable {
    static let shared = DiagnosticLog()

    private let queue = DispatchQueue(label: "mkvcast.log")
    private var lines: [String] = []
    private let limit = 6000
    private let started = Date()
    /// Set by the build's smoke test, which reads the app's output.
    private let prints = UserDefaults.standard.bool(forKey: "printLog")

    func add(_ line: String) {
        let stamp = String(format: "%8.2f", Date().timeIntervalSince(started))
        queue.async {
            if self.prints { print(stamp, line); fflush(stdout) }
            self.lines.append("\(stamp) \(line)")
            if self.lines.count > self.limit { self.lines.removeFirst(self.limit / 4) }
        }
    }

    /// Writes the log to a file that can go on the share sheet.
    func export() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MKVCast-log.txt")
        let text = queue.sync { lines.joined(separator: "\n") }
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

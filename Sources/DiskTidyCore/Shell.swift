import Foundation

public enum ShellError: Error, LocalizedError {
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .notFound:
            return "앱에 포함된 정리 도구(Mole)를 찾을 수 없어요. DiskTidy를 다시 받아 설치해 주세요."
        }
    }
}

public enum Shell {
    /// The Mole copy shipped inside the app bundle, falling back to a Homebrew install
    /// so the command-line checks and unbundled builds still work.
    public static let molePath: String = {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("mole/mole").path,
            "/opt/homebrew/bin/mo",
            "/usr/local/bin/mo",
        ].compactMap { $0 }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? candidates[0]
    }()

    public static var isMoleInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: molePath)
    }

    /// Runs `mo` with the given arguments off the main thread and returns its combined output.
    public static func mole(_ args: [String]) async throws -> String {
        guard isMoleInstalled else { throw ShellError.notFound(molePath) }
        return try await run(molePath, args)
    }

    public static func run(_ executable: String, _ args: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["NO_COLOR"] = "1"
            env["TERM"] = "dumb"
            process.environment = env
            process.standardInput = FileHandle.nullDevice

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            // Drain the pipe continuously so large outputs never block the child process.
            let collector = OutputCollector()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                collector.append(handle.availableData)
            }
            process.terminationHandler = { _ in
                pipe.fileHandleForReading.readabilityHandler = nil
                collector.append(pipe.fileHandleForReading.readDataToEndOfFile())
                continuation.resume(returning: collector.string)
            }
            do {
                try process.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}

private final class OutputCollector: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()

    func append(_ chunk: Data) {
        lock.lock(); data.append(chunk); lock.unlock()
    }

    var string: String {
        lock.lock(); defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

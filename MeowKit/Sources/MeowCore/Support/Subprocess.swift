#if os(macOS)
import Foundation

/// 외부 명령 실행.
public enum Subprocess {
    public struct Result: Sendable {
        public let status: Int32
        public let output: String
        public let errorOutput: String
    }

    /// 시간이 지나거나 취소되면 프로세스를 끝낸다.
    public static func run(_ path: String, _ arguments: [String], input: Data? = nil, directory: URL? = nil, timeout: Duration) async throws -> Result {
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        let (stdin, stdout, stderr) = (Pipe(), Pipe(), Pipe())
        (process.standardInput, process.standardOutput, process.standardError) = (stdin, stdout, stderr)

        let running = Running(process)
        let (exits, exit) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = {
            exit.yield($0.terminationStatus)
            exit.finish()
        }
        return try await withTimeout(timeout) {
            try await withTaskCancellationHandler {
                try running.start()
                // 출력이 파이프를 채워 멈추지 않도록 끝나기 전부터 읽는다.
                let output = Collector(stdout), errorOutput = Collector(stderr)
                if let input { try? stdin.fileHandleForWriting.write(contentsOf: input) }
                try? stdin.fileHandleForWriting.close()
                var status: Int32 = -1
                for await code in exits { status = code }
                try Task.checkCancellation()
                return await Result(status: status, output: output.finish(), errorOutput: errorOutput.finish())
            } onCancel: { running.stop() }
        }
    }

    /// 파이프에 나오는 대로 모은다.
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var isDone = false
        private let handle: FileHandle

        init(_ pipe: Pipe) {
            handle = pipe.fileHandleForReading
            handle.readabilityHandler = { [weak self] handle in
                let chunk = handle.availableData
                self?.lock.withLock {
                    self?.data.append(chunk)
                    if chunk.isEmpty { self?.isDone = true }
                }
                if chunk.isEmpty { handle.readabilityHandler = nil }
            }
        }

        /// 명령이 남긴 자식이 파이프를 쥐고 있을 수 있어 끝난 뒤 1초까지만 기다린다.
        func finish() async -> String {
            for _ in 0..<100 where !lock.withLock({ isDone }) { try? await Task.sleep(for: .milliseconds(10)) }
            handle.readabilityHandler = nil
            return lock.withLock { String(decoding: data, as: UTF8.self) }
        }
    }

    /// 시작 전에 취소되면 시작하지 않는다.
    private final class Running: @unchecked Sendable {
        private let process: Process
        private let lock = NSLock()
        private var isStopped = false
        init(_ process: Process) { self.process = process }

        func start() throws {
            try lock.withLock {
                if isStopped { throw CancellationError() }
                try process.run()
            }
        }

        func stop() {
            lock.withLock {
                isStopped = true
                if process.isRunning { process.terminate() }
            }
        }
    }
}
#endif

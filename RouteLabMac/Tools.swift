import Foundation

enum Tools {
    @discardableResult static func run(_ args: [String], timeout: Duration = .seconds(20)) async throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = args
        return try await execute(process, timeout: timeout)
    }

    static func execute(_ process: Process, timeout: Duration) async throws -> Data {
        // 子进程可能继承输出句柄。使用匿名临时文件，主进程退出后无需等管道 EOF。
        guard let stdout = tmpfile() else { throw Issue("无法创建命令输出文件。") }
        defer { fclose(stdout) }
        guard let stderr = tmpfile() else { throw Issue("无法创建错误输出文件。") }
        defer { fclose(stderr) }
        process.standardInput = FileHandle.nullDevice
        let output = FileHandle(fileDescriptor: fileno(stdout), closeOnDealloc: false)
        let errors = FileHandle(fileDescriptor: fileno(stderr), closeOnDealloc: false)
        process.standardOutput = output
        process.standardError = errors
        try Task.checkCancellation()
        let deadline = ContinuousClock.now + timeout
        try process.run()
        do {
            while process.isRunning {
                guard ContinuousClock.now < deadline else {
                    throw Issue("命令超时，请检查设备连接后重试。")
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            try Task.checkCancellation()
        } catch {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            throw error
        }
        try output.seek(toOffset: 0)
        let data = try output.readToEnd() ?? Data()
        guard process.terminationStatus == 0 else {
            try errors.seek(toOffset: 0)
            let diagnostics = try errors.readToEnd() ?? Data()
            let text = String(decoding: diagnostics.isEmpty ? data : diagnostics, as: UTF8.self)
            throw Issue(text.isEmpty ? "命令退出码 \(process.terminationStatus)" : String(text.suffix(1800)))
        }
        return data
    }
}

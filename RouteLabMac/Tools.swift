import Foundation

enum Tools {
    @discardableResult static func run(_ args: [String]) async throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try process.run()
            if Task.isCancelled && process.isRunning { process.terminate() }
            let errors = Task.detached { stderr.fileHandleForReading.readDataToEndOfFile() }
            let output = await Task.detached { stdout.fileHandleForReading.readDataToEndOfFile() }.value
            let diagnostics = await errors.value
            process.waitUntilExit()
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else {
                let text = String(decoding: diagnostics.isEmpty ? output : diagnostics, as: UTF8.self)
                throw Issue(text.isEmpty ? "\(args[0]) 退出码 \(process.terminationStatus)" : String(text.suffix(1800)))
            }
            return output
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

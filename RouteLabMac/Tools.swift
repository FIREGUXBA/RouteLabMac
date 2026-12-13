import Foundation

struct Probe {
    let team: String
    let bundle: String
    let project: String

    func identifier() throws -> String {
        if !bundle.isEmpty { return bundle }
        let url = project.isEmpty ? Bundle.main.url(forResource: "Probe", withExtension: nil)?
            .appendingPathComponent("RouteLab.xcodeproj") : URL(fileURLWithPath: project)
        typealias Object = [String: Any]
        guard let url, let data = try? Data(contentsOf: url.appendingPathComponent("project.pbxproj")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? Object,
              let objects = plist["objects"] as? [String: Object],
              let target = objects.values.first(where: { $0["isa"] as? String == "PBXNativeTarget" && $0["name"] as? String == "RouteLab" }),
              let list = target["buildConfigurationList"] as? String,
              let configs = objects[list]?["buildConfigurations"] as? [String],
              let debug = configs.compactMap({ objects[$0] }).first(where: { $0["name"] as? String == "Debug" }),
              let settings = debug["buildSettings"] as? Object,
              let id = settings["PRODUCT_BUNDLE_IDENTIFIER"] as? String, !id.isEmpty, !id.contains("$") else {
            throw Issue("请在「设置 → 通用」填写 RouteLab 的 Bundle ID。")
        }
        return id
    }

    static func installed(on device: String, identifier: String) async throws -> Bool {
        let data = try await Tools.run(["devicectl", "device", "info", "apps", "--device", device,
                                        "--bundle-id", identifier, "-t", "12", "-q", "-j", "-"])
        struct Response: Decodable {
            struct App: Decodable { let bundleIdentifier: String }
            struct Result: Decodable { let apps: [App] }
            let result: Result
        }
        return try JSONDecoder().decode(Response.self, from: data).result.apps.contains { $0.bundleIdentifier == identifier }
    }
}

// Read both pipes off the main thread, including during long-lived console sessions.
enum Tools {
    typealias Output = @Sendable (String) -> Void
    @discardableResult static func run(_ args: [String], stream: Output? = nil) async throws -> Data {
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
            let errors = Task.detached { drain(stderr, stream: stream) }
            let output = await Task.detached { drain(stdout, stream: stream) }.value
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

    private static func drain(_ pipe: Pipe, stream: Output?) -> Data {
        let reader = pipe.fileHandleForReading
        guard let stream else { return reader.readDataToEndOfFile() }
        var buffer = Data(), tail = Data()
        while true {
            let chunk = reader.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            tail = (tail + chunk).suffix(4096)
            while let end = buffer.firstIndex(of: 10) {
                stream(String(decoding: buffer[..<end], as: UTF8.self).trimmingCharacters(in: .newlines))
                buffer.removeSubrange(...end)
            }
        }
        if !buffer.isEmpty { stream(String(decoding: buffer, as: UTF8.self)) }
        return tail
    }

    static func build(id: String, team: String, bundle: String, custom: String, stream: @escaping Output) async throws -> URL {
        let fm = FileManager.default
        let work = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("com.routelab.mac/Build")
        let sources = work.appendingPathComponent("Probe")
        let project: URL
        if custom.isEmpty {
            guard let embedded = Bundle.main.url(forResource: "Probe", withExtension: nil) else { throw Issue("缺少随包工程") }
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            if fm.fileExists(atPath: sources.path) { try fm.removeItem(at: sources) }
            try fm.copyItem(at: embedded, to: sources)
            project = sources.appendingPathComponent("RouteLab.xcodeproj")
        } else { project = URL(fileURLWithPath: custom) }
        guard fm.fileExists(atPath: project.appendingPathComponent("project.pbxproj").path) else { throw Issue("请选择 RouteLab.xcodeproj") }
        let derived = work.appendingPathComponent("DerivedData")
        var args = ["xcodebuild", "-project", project.path, "-scheme", "RouteLab", "-configuration", "Debug",
                    "-destination", "platform=iOS,id=\(id)", "-derivedDataPath", derived.path, "-allowProvisioningUpdates"]
        if !team.isEmpty { args.append("DEVELOPMENT_TEAM=\(team)") }
        if !bundle.isEmpty { args.append("PRODUCT_BUNDLE_IDENTIFIER=\(bundle)") }
        try await run(args + ["build"], stream: stream)
        return derived.appendingPathComponent("Build/Products/Debug-iphoneos/RouteLab.app")
    }
}

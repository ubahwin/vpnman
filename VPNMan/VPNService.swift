import Foundation

struct VPNConfiguration: Equatable, Sendable {
    enum Status: String, Sendable {
        case disconnected = "Disconnected"
        case connecting = "Connecting"
        case connected = "Connected"
        case disconnecting = "Disconnecting"
        case unavailable

        var canToggle: Bool {
            self == .connected || self == .disconnected
        }
    }

    let id: String
    let name: String
    let status: Status
}

enum VPNService {
    static func configurations() async throws -> [VPNConfiguration] {
        parse(try await run(["list"]))
    }

    static func setConnected(_ connected: Bool, id: String) async throws {
        _ = try await run([connected ? "start" : "stop", id])
    }

    static func parse(_ output: String) -> [VPNConfiguration] {
        // scutil puts the interface type at the end of each row. The display name
        // can contain spaces and quotes, and some versions truncate the closing quote.
        let row = #/^\s*(\*)?\s*\(([^)]+)\)\s+(\S+)\s+[^"]*"(.*?)"?\s+\[([^\]]+)\]\s*$/#
        return output.split(whereSeparator: \.isNewline).compactMap { line in
            guard let match = line.wholeMatch(of: row) else { return nil }
            let (_, enabled, status, id, name, type) = match.output
            let serviceType = type.lowercased()
            guard serviceType == "vpn" || serviceType.hasPrefix("vpn:")
                || serviceType == "ipsec" || serviceType == "ppp:l2tp"
                || serviceType == "ppp:pptp" else { return nil }

            let parsedStatus = VPNConfiguration.Status(rawValue: String(status)) ?? .unavailable
            return VPNConfiguration(
                id: String(id),
                name: name.isEmpty ? String(id) : String(name),
                status: enabled == nil ? .unavailable : parsedStatus
            )
        }
    }

    private static func run(_ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result {
                    let process = Process()
                    let pipe = Pipe()
                    process.executableURL = URL(fileURLWithPath: "/usr/sbin/scutil")
                    process.arguments = ["--nc"] + arguments
                    process.standardOutput = pipe
                    process.standardError = pipe
                    try process.run()

                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    let output = String(decoding: data, as: UTF8.self)
                    guard process.terminationStatus == 0 else {
                        throw CommandFailure(
                            output: output.trimmingCharacters(in: .whitespacesAndNewlines),
                            exitCode: process.terminationStatus
                        )
                    }
                    return output
                })
            }
        }
    }

    private struct CommandFailure: LocalizedError {
        let output: String
        let exitCode: Int32

        var errorDescription: String? {
            output.isEmpty ? "scutil exited with code \(exitCode)." : output
        }
    }
}

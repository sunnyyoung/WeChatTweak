//
//  Command.swift
//
//  Created by Sunny Young.
//

import Foundation

struct Command {
    enum Error: @unchecked Sendable, LocalizedError {
        case executing(command: String, error: NSDictionary)

        var errorDescription: String? {
            switch self {
            case let .executing(command, error):
                return "executing: \(command) error: \(error)"
            }
        }
    }

    static func version(app: URL) throws -> String {
        let url = app.appendingPathComponent("Contents/Info.plist")
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        guard let values = info as? [String: Any],
              let version = values["CFBundleVersion"] as? String, !version.isEmpty else {
            throw Tweak.Error.invalidVersion
        }
        return version
    }

    static func patch(app: URL, config: Config) async throws {
        try Patcher.patch(binary: app.appendingPathComponent((config.binary ?? .launcher).rawValue), config: config)
    }

    static func resign(app: URL, config: Config) throws {
        if config.binary == .library {
            let library = app.appendingPathComponent(Config.Binary.library.rawValue)
            try sign(["--force", "--sign", "-", library.path])
            try sign(["--force", "--deep", "--sign", "-", "--preserve-metadata=entitlements", app.path])
        } else {
            try sign(["--force", "--deep", "--sign", "-", app.path])
        }
        try sign(["--verify", "--deep", "--strict", app.path])
    }

    private static func sign(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Error.executing(command: "codesign", error: ["status": process.terminationStatus])
        }
    }
}

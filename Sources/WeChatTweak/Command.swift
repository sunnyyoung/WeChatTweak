//
//  Command.swift
//
//  Created by Sunny Young.
//

import Foundation
import Security
import ArgumentParser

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

    static func version(app: URL) async throws -> String? {
        try await Command.execute(command: "defaults read \(app.appendingPathComponent("Contents/Info.plist").path) CFBundleVersion")
    }

    static func patch(app: URL, config: Config) async throws {
        let binary = app.appendingPathComponent(config.binary?.rawValue ?? "Contents/MacOS/WeChat")
        if config.binary == .resourceLibrary {
            #if !arch(arm64)
            throw Patcher.Error.noArchMatched
            #else
            let staged = binary.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            try FileManager.default.copyItem(at: binary, to: staged)
            defer { try? FileManager.default.removeItem(at: staged) }
            try Patcher.patch(binary: staged, config: config)
            try codesign(["--force", "--sign", "-", staged.path])
            _ = try FileManager.default.replaceItemAt(binary, withItemAt: staged)
            #endif
        } else {
            try Patcher.patch(binary: binary, config: config)
        }
    }

    private static func codesign(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Patcher.Error.invalidFile }
    }

    private static func signResourceBuild(app: URL) throws {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let properties = info as? [String: Any],
              var entitlements = properties[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
              entitlements["com.apple.security.app-sandbox"] as? Bool == true else {
            throw Patcher.Error.invalidFile
        }
        // Ad hoc signatures cannot claim Tencent's team.
        for key in ["com.apple.application-identifier", "com.apple.developer.team-identifier"] {
            entitlements.removeValue(forKey: key)
        }
        let plist = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: plist) }
        try PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0).write(to: plist)
        try codesign(["--force", "--sign", "-", "--entitlements", plist.path, app.path])
        try codesign(["--verify", "--deep", "--strict", app.path])
    }

    static func resign(app: URL, config: Config) async throws {
        if config.binary == .resourceLibrary {
            try signResourceBuild(app: app)
            return
        }
        try await Command.execute(command: "codesign --remove-sign \(app.path)")
        try await Command.execute(command: "codesign --force --deep --sign - \(app.path)")
        try await Command.execute(command: "xattr -cr \(app.path)")
    }

    @discardableResult
    private static func execute(command: String) async throws -> String? {
        guard let script = NSAppleScript(source: "do shell script \"\(command)\"") else {
            throw Error.executing(
                command: command,
                error: ["error": "Create script failed."]
            )
        }

        var error: NSDictionary?
        let descriptor = script.executeAndReturnError(&error)

        if let error = error {
            throw Error.executing(
                command: command,
                error: error
            )
        } else {
            return descriptor.stringValue
        }
    }
}

//
//  LoopCommandRequest.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-22.
//

import CoreGraphics
import Foundation

/// A `loop://` request, parsed and checked before anything runs.
/// Routes are `loop://list/<subject>` and `loop://run/<target>`, with `?windowID=`, `?bundleID=` and `?screenID=`.
struct LoopCommandRequest: Equatable {
    enum Command: Equatable {
        case list(LoopListSubject)
        case run(LoopTarget)
        /// `action/<name>` and `keybind/<name>` from older versions, which matched keybinds by name
        case keybindNamed(String, orBuiltIn: Bool)

        /// Lists only read, so URLs show their output instead of only reporting failures
        var isRead: Bool {
            if case .list = self { true } else { false }
        }
    }

    struct TargetParams: Equatable {
        var windowID: CGWindowID?
        var bundleID: String?
        var screenID: CGDirectDisplayID?

        var isEmpty: Bool {
            windowID == nil && bundleID == nil && screenID == nil
        }
    }

    let command: Command
    let params: TargetParams

    init(command: Command, params: TargetParams = TargetParams()) {
        self.command = command
        self.params = params
    }

    private static let listRoutes: [LoopRoute] = LoopListSubject.allCases.map { .list($0) }

    private static let exampleRunRoutes: [LoopRoute] = [
        .run(.action("right-half")),
        .run(.action("next-screen")),
        .run(.binding(.keybind, id: "<id>")),
        .run(.binding(.radialMenu, id: "<id>"))
    ]

    /// The route as written, such as "list windows", or `nil` when `url` isn't a `loop://` URL
    static func title(of url: URL) -> String? {
        guard url.scheme?.lowercased() == "loop" else {
            return nil
        }

        return LoopRoute.pathComponents(of: url.absoluteString)?.joined(separator: " ")
    }

    static func parse(_ url: URL) -> Result<Self, LoopAutomationError> {
        guard url.scheme?.lowercased() == "loop",
              let components = LoopRoute.pathComponents(of: url.absoluteString)
        else {
            return .failure(LoopAutomationError(.invalidRequest, message: "URLs must start with loop://"))
        }

        let params: TargetParams
        switch targetParams(from: URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []) {
        case let .success(parsed):
            params = parsed
        case let .failure(error):
            return .failure(error)
        }

        guard let command = command(from: components) else {
            return .failure(invalidRouteError(components))
        }

        if command.isRead, !params.isEmpty {
            return .failure(LoopAutomationError(.invalidRequest, message: "list doesn’t take windowID, bundleID or screenID"))
        }

        return .success(Self(command: command, params: params))
    }

    // MARK: - Parameters

    /// Present but malformed values are errors, so a typo can't act on some other window
    private static func targetParams(from queryItems: [URLQueryItem]) -> Result<TargetParams, LoopAutomationError> {
        // So a parameter added later isn't silently ignored by this version
        let knownNames: Set = ["windowid", "bundleid", "screenid"]
        if let unknown = queryItems.first(where: { !knownNames.contains($0.name.lowercased()) }) {
            return .failure(LoopAutomationError(.invalidRequest, message: "Unknown parameter: \(unknown.name)"))
        }

        func value(_ name: String) -> String? {
            queryItems.first { $0.name.lowercased() == name.lowercased() }.map { $0.value ?? "" }
        }

        var params = TargetParams()

        if let windowID = value("windowID") {
            guard let parsed = CGWindowID(windowID) else {
                return .failure(LoopAutomationError(.invalidRequest, message: "Invalid window ID: \(windowID)", suggesting: .list(.windows)))
            }
            params.windowID = parsed
        }

        if let bundleID = value("bundleID") {
            guard !bundleID.isEmpty else {
                return .failure(LoopAutomationError(.invalidRequest, message: "Empty bundle ID"))
            }
            params.bundleID = bundleID
        }

        if let screenID = value("screenID") {
            guard let parsed = CGDirectDisplayID(screenID) else {
                return .failure(LoopAutomationError(.invalidRequest, message: "Invalid screen ID: \(screenID)", suggesting: .list(.screens)))
            }
            params.screenID = parsed
        }

        if params.windowID != nil, params.bundleID != nil {
            return .failure(LoopAutomationError(.invalidRequest, message: "windowID and bundleID can’t be used together"))
        }

        return .success(params)
    }

    // MARK: - Routes

    private static func command(from components: [String]) -> Command? {
        switch LoopRoute(components: components) {
        case let .list(subject)?:
            .list(subject)
        case let .run(target)?:
            .run(target)
        case nil:
            legacyCommand(from: components)
        }
    }

    /// Routes from before the CLI, which shipped in the URL scheme's documentation
    private static func legacyCommand(from components: [String]) -> Command? {
        guard components.count == 2 else {
            return nil
        }

        let command = components[0].lowercased()
        let argument = components[1]

        // `direction/` sent names starting with "custom" or "stash" to the custom action lookup, like `action/`
        if command == "direction", ["custom", "stash"].contains(where: argument.lowercased().hasPrefix) {
            return .keybindNamed(argument, orBuiltIn: true)
        }

        switch legacyRoute(from: components) {
        case let .list(subject)?:
            return .list(subject)
        case let .run(target)?:
            return .run(target)
        case nil:
            break
        }

        switch command {
        case "action":
            return .keybindNamed(argument, orBuiltIn: true)
        case "keybind":
            return .keybindNamed(argument, orBuiltIn: false)
        default:
            return nil
        }
    }

    static func legacyRoute(from components: [String]) -> LoopRoute? {
        guard components.count == 2 else {
            return nil
        }

        let argument = components[1]

        switch components[0].lowercased() {
        case "direction":
            return WindowDirection.matchingDirectionCommand(argument)
                .map { .run(.action($0.automationKey)) }
        case "screen":
            switch argument.lowercased() {
            case "next": return .run(.action(WindowDirection.nextScreen.automationKey))
            case "previous": return .run(.action(WindowDirection.previousScreen.automationKey))
            default: return nil
            }
        case "list":
            switch argument.lowercased() {
            case "actions", "all": return .list(.actions)
            default: return nil
            }
        default:
            return nil
        }
    }

    private static func invalidRouteError(_ components: [String]) -> LoopAutomationError {
        guard let command = components.first?.lowercased() else {
            return LoopAutomationError(.invalidRequest, message: "No command given", suggesting: nil, available: listRoutes + exampleRunRoutes)
        }

        let arguments = components.dropFirst()

        switch command {
        case "list":
            return LoopAutomationError(
                .invalidRequest,
                message: arguments.isEmpty ? "No list type given" : "Unknown list type: \(arguments.joined(separator: "/"))",
                suggesting: nil,
                available: listRoutes
            )
        case "run":
            return LoopAutomationError(
                .invalidRequest,
                message: arguments.isEmpty ? "No action given" : "Invalid action: \(arguments.joined(separator: "/"))",
                suggesting: nil,
                available: exampleRunRoutes
            )
        default:
            return LoopAutomationError(.invalidRequest, message: "Unknown command: \(command)", suggesting: nil, available: listRoutes + exampleRunRoutes)
        }
    }
}

extension WindowDirection {
    /// Also accepts `left`, `right`, `top` and `bottom` for the halves, like `loop://direction/` always has
    static func matchingDirectionCommand(_ name: String) -> WindowDirection? {
        if let direction = matching(name) {
            return direction
        }

        switch name.lowercased() {
        case "left": return .leftHalf
        case "right": return .rightHalf
        case "top": return .topHalf
        case "bottom": return .bottomHalf
        default: return matching(name.lowercased().replacingOccurrences(of: "half", with: ""))
        }
    }
}

extension LoopAutomationError {
    init(_ code: LoopAutomationErrorCode, message: String, suggesting replacement: LoopRoute?, available: [LoopRoute] = []) {
        self.init(
            code,
            message: message,
            replacementRoute: replacement?.displayString,
            availableRoutes: available.isEmpty ? nil : available.map(\.displayString)
        )
    }
}

//
//  LoopCommandResult.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-22.
//

import AppKit

/// A command's JSON response, plus what a `loop://` URL shows for it: a list's output, or an alert when it fails
struct LoopCommandResult {
    fileprivate enum Presentation {
        case output(title: String, text: LoopAutomationText)
        case failureAlert(message: String)
    }

    let jsonResponse: String
    /// Only built for the URL scheme, since the CLI only reads `jsonResponse`
    private let presentation: Presentation?

    init(_ response: LoopAutomationResponse, source: LoopCommandHandler.InvocationSource, title: String?, isRead: Bool) {
        self.jsonResponse = LoopAutomationJSON.encodeString(response)

        guard source == .urlScheme else {
            self.presentation = nil
            return
        }

        self.presentation = if isRead {
            .output(
                title: Self.outputTitle(for: title),
                text: response.result.map { LoopAutomationFormatter().format($0) }
                    ?? LoopAutomationText(response.error?.message ?? jsonResponse)
            )
        } else {
            response.error.map { .failureAlert(message: $0.message) }
        }
    }

    @MainActor
    func presentIfNeeded() {
        switch presentation {
        case let .output(title, text):
            CommandOutputWindowManager.shared.show(
                title: title,
                text: text,
                json: jsonResponse
            )
        case let .failureAlert(message):
            let alert = NSAlert()
            alert.messageText = String(localized: "The command couldn’t be run.", comment: "Title of the alert shown when a loop:// URL fails. The reason is shown below it.")
            alert.informativeText = message
            alert.alertStyle = .warning

            let button = alert.addButton(withTitle: String(localized: "OK"))
            if #available(macOS 26.0, *) {
                button.tintProminence = .primary
            }

            if #available(macOS 14.0, *) {
                NSApp.activate()
            } else {
                NSApp.activate(ignoringOtherApps: true)
            }

            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                alert.beginSheetModal(for: window)
            } else {
                alert.runModal()
            }
        case nil:
            return
        }
    }

    private static func outputTitle(for command: String?) -> String {
        guard let command, !command.isEmpty else {
            return String(localized: "Loop Output", comment: "Title of the window that shows the result of a loop:// list URL.")
        }

        return String(localized: "Loop Output: \(command)", comment: "Title of the window that shows the result of a loop:// list URL. %@ is the command that was run, such as “list windows”.")
    }
}

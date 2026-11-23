//
//  LoopCommandHandler.swift
//  Loop
//
//  Created by Kami on 06/03/2025.
//

import Foundation
import Scribe

/// Handles Loop automation commands for both the URL scheme and `loop-cli`.
/// Commands run one at a time, in the order they arrive, so two of them can't pick the same next cycle step.
@Loggable
@MainActor
final class LoopCommandHandler {
    static let shared = LoopCommandHandler()
    private init() {}

    enum InvocationSource {
        case urlScheme
        case cli
    }

    private var lastCommand: Task<(), Never>?

    /// Handles incoming `loop://` requests and returns command metadata.
    @discardableResult
    func handle(_ url: URL, source: InvocationSource = .urlScheme) async -> LoopCommandResult {
        log.info("Processing request: \(url.absoluteString)")

        let previousCommand = lastCommand
        let command = Task { @MainActor in
            await previousCommand?.value
            return await self.process(url, source: source)
        }
        lastCommand = Task { _ = await command.value }

        // Time spent waiting for earlier commands counts, so a client never waits longer than the timeout
        let result = await withTimeout(LoopAutomationJSON.commandTimeout) {
            await command.value
        }

        return result ?? LoopCommandResult(
            .failure(.timeout, message: "Command timed out, so the action may still complete"),
            source: source,
            title: nil,
            isRead: false
        )
    }

    @discardableResult
    func handleRequestURLString(_ request: String, source: InvocationSource) async -> LoopCommandResult {
        guard let url = URL(string: request) else {
            return LoopCommandResult(
                .failure(.invalidRequest, message: "Invalid request URL: \(request)"),
                source: source,
                title: nil,
                isRead: false
            )
        }

        return await handle(url, source: source)
    }

    private func process(_ url: URL, source: InvocationSource) async -> LoopCommandResult {
        let title = LoopCommandRequest.title(of: url)

        switch LoopCommandRequest.parse(url) {
        case let .success(request):
            let response = await LoopCommandRunner(canLaunchApps: source == .cli).response(for: request)
            return LoopCommandResult(response, source: source, title: title, isRead: request.command.isRead)
        case let .failure(error):
            return LoopCommandResult(LoopAutomationResponse(error: error), source: source, title: title, isRead: false)
        }
    }
}

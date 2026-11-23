//
//  WithTimeout.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-22.
//

import Foundation
import os

/// Returns `nil` if `operation` doesn't finish in time. It isn't cancelled, so it still completes after the timeout.
/// Cancelling could stop a resize partway through.
func withTimeout<T: Sendable>(
    _ timeout: Duration,
    _ operation: @escaping @MainActor @Sendable () async -> T
) async -> T? {
    await withCheckedContinuation { continuation in
        let race = TimeoutRace(continuation)

        let work = Task { @MainActor in
            await race.finish(with: operation())
        }

        let timer = Task {
            try? await Task.sleep(for: timeout)
            race.finish(with: nil)
        }

        Task {
            _ = await work.value
            timer.cancel()
        }
    }
}

private final class TimeoutRace<T: Sendable>: Sendable {
    private let continuation: OSAllocatedUnfairLock<CheckedContinuation<T?, Never>?>

    init(_ continuation: CheckedContinuation<T?, Never>) {
        self.continuation = OSAllocatedUnfairLock(initialState: continuation)
    }

    /// Takes the continuation under the lock and resumes it after, so resuming never runs while the lock is held
    @discardableResult
    func finish(with value: T?) -> Bool {
        guard let continuation = continuation.withLock({ state in
            defer { state = nil }
            return state
        }) else {
            return false
        }

        continuation.resume(returning: value)
        return true
    }
}

import Foundation

/// `work`'s result, or nil once `limit` has passed. Cancelling only asks
/// the work to stop, and a speech or language model may take its time
/// about it, so this doesn't wait: a late result is dropped.
@MainActor
func withDeadline<Value>(_ limit: Duration, _ work: @escaping @MainActor () async -> Value?) async -> Value? {
    await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
        var resumed = false
        let finish: @MainActor (Value?) -> Void = { value in
            guard !resumed else { return }
            resumed = true
            continuation.resume(returning: value)
        }
        let job = Task { @MainActor in finish(await work()) }
        Task { @MainActor in
            try? await Task.sleep(for: limit)
            job.cancel()
            finish(nil)
        }
    }
}

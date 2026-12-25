import Foundation
import Synchronization

/// Holds a value and streams it to any number of subscribers.
/// Slow subscribers skip intermediate values and always receive the latest.
public final class Broadcaster<Value: Sendable>: Sendable {
    private struct State {
        var value: Value
        var subscribers: [UUID: AsyncStream<Value>.Continuation] = [:]
    }

    private let state: Mutex<State>

    public init(_ value: Value) {
        state = Mutex(State(value: value))
    }

    public var value: Value { state.withLock { $0.value } }

    public func send(_ value: Value) {
        state.withLock { state in
            state.value = value
            for subscriber in state.subscribers.values { subscriber.yield(value) }
        }
    }

    public func stream() -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { $0.subscribers[id] = nil }
        }
        state.withLock { state in
            state.subscribers[id] = continuation
            continuation.yield(state.value)
        }
        return stream
    }
}

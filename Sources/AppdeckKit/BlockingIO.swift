import Foundation

/// Keep synchronous process and socket operations off Swift's cooperative executor.
enum BlockingIO {
  static func run<Value: Sendable>(
    _ operation: @escaping @Sendable () -> Value
  ) async -> Value {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        continuation.resume(returning: operation())
      }
    }
  }

  static func run<Value: Sendable>(
    _ operation: @escaping @Sendable () throws -> Value
  ) async throws -> Value {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        continuation.resume(with: Result(catching: operation))
      }
    }
  }
}

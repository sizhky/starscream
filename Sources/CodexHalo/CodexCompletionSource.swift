import Foundation

protocol CodexCompletionSource: AnyObject {
    var onCompletion: (@MainActor @Sendable () -> Void)? { get set }
    func start() throws
    func stop()
}

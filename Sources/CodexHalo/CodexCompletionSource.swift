import Foundation

protocol CodexCompletionSource: AnyObject {
    var onCompletion: (@MainActor @Sendable (String?) -> Void)? { get set }
    func start() throws
    func stop()
}

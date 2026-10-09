import CodexHaloCore
import Foundation

protocol CodexCompletionSource: AnyObject {
    var onEvent: (@MainActor @Sendable (HaloEvent) -> Void)? { get set }
    func start() throws
    func stop()
}

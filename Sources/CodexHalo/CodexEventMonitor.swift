import CodexHaloCore
import Foundation

@MainActor
final class CodexEventMonitor {
    var onEvent: (@MainActor @Sendable (HaloEvent) -> Void)?
    var onError: ((Error) -> Void)?

    private let sources: [CodexCompletionSource]

    init(sources: [CodexCompletionSource]) {
        self.sources = sources
        for source in sources {
            source.onEvent = { [weak self] event in
                self?.onEvent?(event)
            }
        }
    }

    func start() {
        for source in sources {
            do {
                try source.start()
            } catch {
                onError?(error)
            }
        }
    }

    func stop() {
        sources.forEach { $0.stop() }
    }
}

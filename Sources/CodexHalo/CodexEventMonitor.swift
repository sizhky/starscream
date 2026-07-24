import Foundation

@MainActor
final class CodexEventMonitor {
    var onCodexCompletion: (@MainActor @Sendable (String?) -> Void)?
    var onError: ((Error) -> Void)?

    private let sources: [CodexCompletionSource]

    init(sources: [CodexCompletionSource]) {
        self.sources = sources
        for source in sources {
            source.onCompletion = { [weak self] bundleIdentifier in
                self?.onCodexCompletion?(bundleIdentifier)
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

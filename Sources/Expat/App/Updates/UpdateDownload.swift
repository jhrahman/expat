import Foundation

/// One download of a release, reporting how far it has got. Progress reaches `onProgress` on the main thread, at
/// most ten times a second; the result reaches `onFinish` once, also on the main thread.
final class UpdateDownload: NSObject, URLSessionDownloadDelegate {
    enum Failure: LocalizedError {
        case status(Int)
        var errorDescription: String? {
            if case .status(let code) = self { return "The download failed (HTTP \(code)). Try again." }
            return nil
        }
    }

    var onProgress: (Int64, Int64) -> Void = { _, _ in }
    var onFinish: (Result<URL, Error>) -> Void = { _ in }

    private let url: URL
    private let size: Int64
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var lastReport: TimeInterval = 0
    private var finished = false
    private(set) var cancelled = false

    init(url: URL, size: Int) {
        self.url = url
        self.size = Int64(size)
    }

    func start() {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: queue)
        self.session = session
        task = session.downloadTask(with: url)
        task?.resume()
    }

    func cancel() {
        cancelled = true
        task?.cancel()
        session?.invalidateAndCancel()
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        session?.finishTasksAndInvalidate()
        DispatchQueue.main.async { self.onFinish(result) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let now = ProcessInfo.processInfo.systemUptime
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : size
        // The last write always gets through, so the bar can reach its end.
        guard now - lastReport >= 0.1 || totalBytesWritten >= total else { return }
        lastReport = now
        DispatchQueue.main.async { if !self.cancelled { self.onProgress(totalBytesWritten, total) } }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
            finish(.failure(Failure.status(http.statusCode)))
            return
        }
        // The system removes the file when this returns, so it is moved somewhere that stays.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("expat-download-\(UUID().uuidString).dmg")
        do {
            try FileManager.default.moveItem(at: location, to: kept)
            finish(.success(kept))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }
}

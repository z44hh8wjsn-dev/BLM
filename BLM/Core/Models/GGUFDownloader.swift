import Foundation

enum GGUFDownloadError: LocalizedError {
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .badStatus(let code):
            return "The server returned status \(code) for this file."
        }
    }
}

/// Downloads one GGUF file with progress. Cancelling keeps resume data on disk so the next attempt can continue.
///
/// Concurrency: the continuation and task are guarded by one lock. Cancellation before the task starts resumes
/// the continuation with CancellationError, so it cannot hang. The file is staged beside its destination and
/// then moved into place, so the destination is only replaced by a complete download.
final class GGUFDownloader: NSObject, URLSessionDownloadDelegate {
    private let destination: URL
    private let resumeURL: URL
    private let progress: @Sendable (Double) -> Void

    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var task: URLSessionDownloadTask?
    private var session: URLSession?
    private var wasCancelled = false

    init(destination: URL, resumeURL: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.resumeURL = resumeURL
        self.progress = progress
    }

    /// Downloads to `destination` and returns that URL. Throws CancellationError when cancelled.
    func download(from url: URL) async throws -> URL {
        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        let resumeData = try? Data(contentsOf: resumeURL)
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForResource = 60 * 60 * 6
        let urlSession = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                lock.lock()
                if wasCancelled {
                    lock.unlock()
                    urlSession.invalidateAndCancel()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                self.session = urlSession
                let newTask = resumeData.map { urlSession.downloadTask(withResumeData: $0) }
                    ?? urlSession.downloadTask(with: url)
                self.task = newTask
                lock.unlock()
                newTask.resume()
            }
        } onCancel: {
            self.lock.lock()
            self.wasCancelled = true
            let running = self.task
            self.lock.unlock()
            // If no task exists yet, the continuation branch above sees wasCancelled and throws.
            running?.cancel(byProducingResumeData: { data in
                if let data {
                    try? data.write(to: self.resumeURL, options: .atomic)
                }
            })
        }
    }

    func urlSession(_ urlSession: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ urlSession: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            finish(.failure(GGUFDownloadError.badStatus(status)))
            return
        }
        // Stage in the same folder, so the final step is a rename on one volume.
        let staged = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).partial")
        do {
            try? FileManager.default.removeItem(at: staged)
            try FileManager.default.moveItem(at: location, to: staged)
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: staged)
            } else {
                try FileManager.default.moveItem(at: staged, to: destination)
            }
            try? FileManager.default.removeItem(at: resumeURL)
            finish(.success(destination))
        } catch {
            try? FileManager.default.removeItem(at: staged)
            finish(.failure(error))
        }
    }

    func urlSession(_ urlSession: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled {
            finish(.failure(CancellationError()))
        } else {
            finish(.failure(error))
        }
    }

    /// Resumes the continuation exactly once, and releases the session.
    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        let finishing = session
        session = nil
        lock.unlock()
        finishing?.finishTasksAndInvalidate()
        pending?.resume(with: result)
    }
}

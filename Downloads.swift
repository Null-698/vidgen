import UIKit
import Combine

final class TransferDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Downloads.shared.finished = completionHandler
        Downloads.shared.connect()
    }
}

final class Downloads: NSObject, ObservableObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = Downloads()
    @Published var ready = weights.allSatisfy { $0.installed }
    @Published var running = false
    @Published var message: String?
    @Published var fraction = 0.0
    var finished: (() -> Void)?
    private var received = [String:Int64]()
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "app.vidgen.models.v1")
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.allowsCellularAccess = false
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    func connect(start: Bool = false) {
        if start { message = nil; running = true }
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                let active = tasks.filter { $0.state == .running || $0.state == .suspended }
                var busy = false
                for w in weights where !w.installed {
                    if let t = active.first(where: { $0.taskDescription == w.label }) {
                        self.received[w.label] = t.countOfBytesReceived
                        if t.state == .suspended { t.resume() }
                        busy = true
                    } else if start {
                        let t = self.session.downloadTask(with: w.remote)
                        t.taskDescription = w.label
                        self.received[w.label] = 0
                        t.resume()
                        busy = true
                    }
                }
                self.running = busy
                self.refresh()
            }
        }
    }
    private func refresh() {
        ready = weights.allSatisfy { $0.installed }
        let bytes = weights.map { $0.installed ? $0.bytes : received[$0.label, default: 0] }
        fraction = min(1, Double(bytes.reduce(0,+)) / Double(weights.map(\.bytes).reduce(0,+)))
        if ready { running = false; message = nil }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        received[downloadTask.taskDescription ?? ""] = totalBytesWritten
        refresh()
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let w = weights.first(where: { $0.label == downloadTask.taskDescription }) else { return }
        do { try w.install(location, downloadTask.response) }
        catch { message = error.localizedDescription }
        refresh()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        received[task.taskDescription ?? ""] = nil
        if let error { message = error.localizedDescription }
        connect()
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let handler = finished
        finished = nil
        handler?()
    }
}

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
    @Published var lipsReady = lipsWeight.installed
    @Published var voiceReady = pocketWeights.allSatisfy { $0.installed }
    private let catalog = weights + [lipsWeight] + pocketWeights
    private var requested: [Weight] = []
    @Published var running = false
    @Published var message: String?
    @Published var fraction = 0.0
    var finished: (() -> Void)?
    private var lastUpdate = Date.distantPast
    private var received = [String:Int64]()
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "app.vidgen.models.v1")
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.allowsCellularAccess = false
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    func connect(files: [Weight] = []) {
        if !files.isEmpty {
            guard !running else { return }
            message = nil
            requested = files.filter { !$0.installed }
            running = !requested.isEmpty
            for w in requested {
                let t = session.downloadTask(with: w.remote)
                t.taskDescription = w.label
                received[w.label] = 0
                t.resume()
            }
            refresh()
            return
        }
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                for task in tasks where task.state == .running || task.state == .suspended {
                    guard let w = self.catalog.first(where: { $0.label == task.taskDescription }), !w.installed else { continue }
                    if !self.requested.contains(where: { $0.label == w.label }) { self.requested.append(w) }
                    self.received[w.label] = task.countOfBytesReceived
                    if task.state == .suspended { task.resume() }
                }
                self.refresh()
            }
        }
    }
    private func refresh() {
        ready = weights.allSatisfy { $0.installed }
        lipsReady = lipsWeight.installed
        voiceReady = pocketWeights.allSatisfy { $0.installed }
        running = !received.isEmpty
        let bytes = requested.map { $0.installed ? $0.bytes : received[$0.label, default: 0] }
        fraction = min(1, Double(bytes.reduce(0,+)) / max(1,Double(requested.map(\.bytes).reduce(0,+))))
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        received[downloadTask.taskDescription ?? ""] = totalBytesWritten
        if Date().timeIntervalSince(lastUpdate) > 0.35 {
            lastUpdate = Date()
            refresh()
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let w = catalog.first(where: { $0.label == downloadTask.taskDescription }) else { return }
        do { try w.install(location, downloadTask.response) }
        catch { message = error.localizedDescription }
        refresh()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        received[task.taskDescription ?? ""] = nil
        if let error { message = error.localizedDescription }
        refresh()
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let handler = finished
        finished = nil
        handler?()
    }
}

import Foundation

/// A speed test against Cloudflare's public test servers: round trips, then download, then upload. It runs only
/// when the user starts it. All state lives on one queue; the callbacks come back on the main thread.
final class SpeedTester: NSObject, URLSessionDataDelegate {
    struct Plan: Equatable {
        /// The most to move each way. In automatic mode the test grows toward it; fixed moves exactly this much.
        var maxBytes: Int
        /// The longest each direction may take.
        var seconds: Double
        var streams: Int
        var automatic: Bool
    }

    enum Phase: String { case connecting, latency, download, upload }

    struct Progress: Equatable {
        var phase: Phase
        /// Over the last second.
        var bitsPerSecond: Double
        /// Moved so far in this direction.
        var bytes: UInt64
        /// 0 to 1 of the way through this direction, by whichever of time and size is further along.
        var fraction: Double
        var server: NetworkRules.SpeedServer?
    }

    private struct Worker {
        let size: Int
        let started: TimeInterval
        var reported = 0
    }

    static let defaultBase = URL(string: "https://speed.cloudflare.com")!
    static let uploadLimit = 16_000_000
    private static let pings = 8

    private let base: URL
    private let configuration: URLSessionConfiguration
    private let queue = DispatchQueue(label: "expat.speedtest", qos: .userInitiated)
    private var session: URLSession?
    private var plan = Plan(maxBytes: 50_000_000, seconds: 10, streams: 4, automatic: true)
    private var onProgress: ((Progress) -> Void)?
    private var onFinish: ((Result<NetworkRules.SpeedResult, Error>) -> Void)?
    private var finished = true

    private var server = NetworkRules.SpeedServer()
    private var latency: [Double] = []
    private var down = 0.0, up = 0.0
    private var movedDown: UInt64 = 0, movedUp: UInt64 = 0

    private var phase = Phase.connecting
    private var workers: [Int: Worker] = [:]
    private var moved: UInt64 = 0
    private var budget = 0
    private var started = 0.0
    private var firstByte: Double?
    private var samples: [(time: Double, bytes: UInt64)] = []
    private var last: (size: Int, seconds: Double)?
    private var failures = 0
    private var timer: DispatchSourceTimer?
    private var zeros = Data()

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// `configuration` lets tests answer the requests themselves.
    init(base: URL = SpeedTester.defaultBase, configuration: URLSessionConfiguration = .ephemeral) {
        self.base = base
        self.configuration = configuration
    }

    func start(_ plan: Plan, progress: @escaping (Progress) -> Void, finish: @escaping (Result<NetworkRules.SpeedResult, Error>) -> Void) {
        queue.async {
            guard self.finished else { return }
            self.finished = false
            self.plan = plan
            self.onProgress = progress
            self.onFinish = finish
            self.server = NetworkRules.SpeedServer()
            self.latency = []
            (self.down, self.up, self.movedDown, self.movedUp) = (0, 0, 0, 0)
            let configuration = self.configuration
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            configuration.timeoutIntervalForRequest = 15
            configuration.httpMaximumConnectionsPerHost = max(plan.streams, 4)
            let delegateQueue = OperationQueue()
            delegateQueue.underlyingQueue = self.queue
            self.session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
            self.zeros = Data(count: Self.uploadLimit)
            self.report(.connecting, 0, 0, 0)
            self.fetchMeta()
        }
    }

    func cancel() {
        queue.async {
            guard !self.finished else { return }
            self.finished = true
            self.stopTimer()
            self.session?.invalidateAndCancel()
            self.session = nil
            self.workers = [:]
            self.onProgress = nil
            self.onFinish = nil
        }
    }

    // MARK: - Steps

    private func url(_ path: String, _ query: [String: String] = [:]) -> URL {
        var parts = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return parts.url!
    }

    private func fetchMeta() {
        session?.dataTask(with: url("meta")) { [weak self] data, _, _ in
            guard let self, !self.finished else { return }
            if let data, let found = NetworkRules.server(fromMeta: data) { self.server = found }
            self.ping(0)
        }.resume()
    }

    private func ping(_ count: Int) {
        guard !finished else { return }
        if count == Self.pings {
            // The first one pays for the connection, so it is left out.
            let rest = Array(latency.dropFirst())
            if rest.isEmpty { return fail("Could not reach the test server. Check the connection.") }
            return startLoad(.download)
        }
        report(.latency, 0, 0, Double(count) / Double(Self.pings))
        let began = now()
        session?.dataTask(with: url("__down", ["bytes": "0", "r": "\(count)"])) { [weak self] _, response, error in
            guard let self, !self.finished else { return }
            if error == nil, (response as? HTTPURLResponse)?.statusCode == 200 { self.latency.append((self.now() - began) * 1000) }
            else if count == 0 { self.failures += 1 }
            self.ping(count + 1)
        }.resume()
    }

    private func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func startLoad(_ kind: Phase) {
        guard !finished else { return }
        phase = kind
        moved = 0
        budget = plan.maxBytes
        started = now()
        firstByte = nil
        samples = [(started, 0)]
        last = nil
        failures = 0
        report(kind, 0, 0, 0)
        for _ in 0..<max(plan.streams, 1) { launchWorker() }
        let new = DispatchSource.makeTimerSource(queue: queue)
        new.schedule(deadline: .now() + 0.2, repeating: 0.2)
        new.setEventHandler { [weak self] in self?.tick() }
        new.resume()
        timer = new
    }

    private func nextSize() -> Int {
        var size: Int
        if plan.automatic {
            size = NetworkRules.nextRequest(last: last?.size, seconds: last?.seconds, left: budget)
        } else {
            // Even pieces, one for each stream to start with.
            size = min(budget, max(1_000_000, min(NetworkRules.chunkLimit, plan.maxBytes / max(plan.streams, 1))))
        }
        if phase == .upload { size = min(size, Self.uploadLimit) }
        return max(min(size, budget), 0)
    }

    private func launchWorker() {
        guard !finished, phase == .download || phase == .upload, now() - started < plan.seconds, budget > 0 else { return endIfIdle() }
        let size = nextSize()
        guard size > 0, let session else { return endIfIdle() }
        budget -= size
        let task: URLSessionTask
        if phase == .download {
            task = session.dataTask(with: url("__down", ["bytes": "\(size)", "r": "\(workers.count)-\(Int(now() * 1000))"]))
        } else {
            var request = URLRequest(url: url("__up"))
            request.httpMethod = "POST"
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            task = session.uploadTask(with: request, from: zeros.prefix(size))
        }
        workers[task.taskIdentifier] = Worker(size: size, started: now())
        task.resume()
    }

    private func endIfIdle() {
        guard workers.isEmpty, phase == .download || phase == .upload else { return }
        endLoad()
    }

    private func tick() {
        guard !finished else { return }
        let time = now()
        samples.append((time, moved))
        // About the last second: five readings.
        if samples.count > 6 { samples.removeFirst(samples.count - 6) }
        let from = samples[0]
        let rate = NetworkRules.bitsPerSecond(bytes: moved - from.bytes, seconds: time - from.time)
        let byTime = (time - started) / plan.seconds
        let bySize = Double(moved) / Double(max(plan.maxBytes, 1))
        report(phase, rate, moved, min(max(byTime, bySize), 1))
        if time - started >= plan.seconds || (budget <= 0 && workers.isEmpty) { endLoad() }
    }

    private func endLoad() {
        guard phase == .download || phase == .upload, timer != nil else { return }
        stopTimer()
        let ended = now()
        workers = [:]
        session?.getAllTasks { $0.forEach { $0.cancel() } }
        // From the first byte, so the time to start does not count against the speed.
        let seconds = max(ended - (firstByte ?? started), 0.001)
        let speed = NetworkRules.bitsPerSecond(bytes: moved, seconds: seconds)
        guard moved > 0 else { return fail("The test server sent nothing. Check the connection and try again.") }
        if phase == .download {
            down = speed
            movedDown = moved
            startLoad(.upload)
        } else {
            up = speed
            movedUp = moved
            complete()
        }
    }

    private func complete() {
        let result = NetworkRules.SpeedResult(
            down: down, up: up, latency: NetworkRules.median(Array(latency.dropFirst())), responsiveness: 0,
            jitter: NetworkRules.jitter(Array(latency.dropFirst())), server: server.label, provider: server.provider,
            bytesDown: movedDown, bytesUp: movedUp, date: Date(), engine: "Cloudflare")
        finish(.success(result))
    }

    private func fail(_ message: String) {
        finish(.failure(Failure(message: message)))
    }

    private func finish(_ result: Result<NetworkRules.SpeedResult, Error>) {
        guard !finished else { return }
        finished = true
        stopTimer()
        let done = onFinish
        session?.invalidateAndCancel()
        session = nil
        onProgress = nil
        onFinish = nil
        DispatchQueue.main.async { done?(result) }
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func report(_ phase: Phase, _ rate: Double, _ bytes: UInt64, _ fraction: Double) {
        let progress = Progress(phase: phase, bitsPerSecond: rate, bytes: bytes, fraction: fraction, server: server)
        let call = onProgress
        DispatchQueue.main.async { call?(progress) }
    }

    // MARK: - Transfers

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !finished, phase == .download, workers[dataTask.taskIdentifier] != nil else { return }
        if firstByte == nil { firstByte = now() }
        moved += UInt64(data.count)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
                    totalBytesExpectedToSend: Int64) {
        guard !finished, phase == .upload, var worker = workers[task.taskIdentifier] else { return }
        if firstByte == nil { firstByte = now() }
        moved += UInt64(bytesSent)
        worker.reported += Int(bytesSent)
        workers[task.taskIdentifier] = worker
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !finished, let worker = workers.removeValue(forKey: task.taskIdentifier) else { return }
        if let error {
            // Ours, at the end of the time.
            if (error as NSError).code == NSURLErrorCancelled { return endIfIdle() }
            failures += 1
            budget += worker.size - worker.reported
            if failures >= 4 && moved == 0 { return fail("The test failed: \(error.localizedDescription)") }
            if failures >= 8 { return endLoad() }
        } else {
            if phase == .upload && worker.reported < worker.size {
                // A transport that gave no progress: counted when it was done.
                if firstByte == nil { firstByte = now() }
                moved += UInt64(worker.size - worker.reported)
            }
            last = (worker.size, max(now() - worker.started, 0.001))
        }
        launchWorker()
    }
}

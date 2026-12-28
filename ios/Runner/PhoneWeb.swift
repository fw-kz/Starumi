import Flutter
import Foundation

/// Asks sites the way every app on the phone does, with URLSession. Many sites
/// turn away what speaks HTTP in any other way, and some only answer in Brotli.
/// Cookies and where a site leads are left to `ModuleSite`, which checks each
/// address first.
final class PhoneWeb: NSObject, URLSessionDataDelegate {
    private final class Ask {
        let result: FlutterResult
        let reads: Bool
        let most: Int
        var response: HTTPURLResponse?
        var body = Data()
        var remote: String?
        var failure: String?

        init(result: @escaping FlutterResult, reads: Bool, most: Int) {
            self.result = result
            self.reads = reads
            self.most = most
        }
    }

    private var asks: [Int: Ask] = [:]
    /// What is known about an ask is only touched here.
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    private lazy var session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: settings, delegate: self, delegateQueue: queue)
    }()

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "ask",
              let words = call.arguments as? [String: Any],
              let address = words["address"] as? String, let url = URL(string: address) else {
            return result(FlutterError(code: "address", message: nil, details: nil))
        }
        var request = URLRequest(url: url, timeoutInterval: words["timeout"] as? Double ?? 15)
        request.httpMethod = words["method"] as? String ?? "GET"
        for (name, value) in words["headers"] as? [String: String] ?? [:] {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.httpBody = (words["body"] as? FlutterStandardTypedData)?.data
        let ask = Ask(result: { answer in DispatchQueue.main.async { result(answer) } },
                      reads: words["reads"] as? Bool ?? true, most: words["most"] as? Int ?? .max)
        queue.addOperation {
            let task = self.session.dataTask(with: request)
            self.asks[task.taskIdentifier] = ask
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let ask = asks[dataTask.taskIdentifier]
        ask?.response = response as? HTTPURLResponse
        completionHandler(ask?.reads == true ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let ask = asks[dataTask.taskIdentifier] else { return }
        ask.body.append(data)
        if ask.body.count > ask.most {
            ask.failure = "long"
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        asks[task.taskIdentifier]?.remote = metrics.transactionMetrics.last?.remoteAddress
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let ask = asks.removeValue(forKey: task.taskIdentifier) else { return }
        if let failure = ask.failure { return ask.result(FlutterError(code: failure, message: nil, details: nil)) }
        if let error, ask.reads || ask.response == nil {
            return ask.result(FlutterError(code: Self.name(of: error), message: nil, details: nil))
        }
        guard let response = ask.response, let url = response.url else {
            return ask.result(FlutterError(code: "lost", message: nil, details: nil))
        }
        var headers: [String: String] = [:]
        for (name, value) in response.allHeaderFields {
            if let name = name as? String, let value = value as? String { headers[name] = value }
        }
        ask.result([
            "status": response.statusCode,
            "headers": headers,
            "cookies": HTTPCookie.cookies(withResponseHeaderFields: headers, for: url).map(Self.words),
            "body": FlutterStandardTypedData(bytes: ask.body),
            "remote": ask.remote as Any? ?? NSNull(),
        ])
    }

    private static func name(of error: Error) -> String {
        switch (error as? URLError)?.code {
        case .timedOut: "timeout"
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .secureConnectionFailed, .clientCertificateRejected: "certificate"
        case .networkConnectionLost: "lost"
        default: "silent"
        }
    }

    /// As a server writes it. iOS puts several of them into one line.
    private static func words(_ cookie: HTTPCookie) -> String {
        var parts = ["\(cookie.name)=\(cookie.value)", "Path=\(cookie.path)"]
        // With a dot in front, it is for the names below this one as well.
        if cookie.domain.hasPrefix(".") { parts.append("Domain=\(cookie.domain.dropFirst())") }
        if let end = cookie.expiresDate {
            parts.append("Max-Age=\(Int(min(max(0, end.timeIntervalSinceNow), 31_536_000)))")
        }
        if cookie.isSecure { parts.append("Secure") }
        return parts.joined(separator: "; ")
    }
}

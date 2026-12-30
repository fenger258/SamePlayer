import Foundation

enum PXNetwork {
    struct Response {
        var data: Data
        var status: Int
        var headers: [String: String]
        var body: String { String(data: data, encoding: .utf8) ?? "" }
    }

    static func request(_ url: URL,
                        method: String = "GET",
                        headers: [String: String] = [:],
                        body: Data? = nil,
                        timeout: TimeInterval = 20,
                        completion: @escaping (Result<Response, Error>) -> Void) {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = method.uppercased()
        req.httpBody = body
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.httpAdditionalHeaders = ["User-Agent": "SamePlayer/\(PXConfig.version) (iPhone; iOS)"]
        let session = URLSession(configuration: config)
        session.dataTask(with: req) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            let http = response as? HTTPURLResponse
            var headerMap: [String: String] = [:]
            http?.allHeaderFields.forEach { key, value in
                if let k = key as? String { headerMap[k] = String(describing: value) }
            }
            completion(.success(Response(data: data ?? Data(),
                                         status: http?.statusCode ?? -1,
                                         headers: headerMap)))
        }.resume()
    }

    static func fetchString(_ urlString: String,
                            headers: [String: String] = [:],
                            timeout: TimeInterval = 20) async throws -> String {
        guard let url = URL(string: urlString.trimmed) else {
            throw PXError.message("链接无效")
        }
        return try await withCheckedThrowingContinuation { cont in
            request(url, headers: headers, timeout: timeout) { result in
                switch result {
                case .success(let response):
                    if response.status >= 400 {
                        cont.resume(throwing: PXError.message("HTTP \(response.status)"))
                    } else {
                        cont.resume(returning: response.body)
                    }
                case .failure(let error):
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// 轻量探测：只取响应头，判断流地址是否可用。
    static func probe(_ urlString: String, timeout: TimeInterval = 6) async -> Bool {
        guard let url = URL(string: urlString.trimmed) else { return false }
        if url.isFileURL { return FileManager.default.fileExists(atPath: url.path) }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "HEAD"
        req.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        let session = URLSession(configuration: config)
        do {
            let (_, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { return false }
            return (200..<400).contains(http.statusCode)
        } catch {
            return false
        }
    }
}

enum PXError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

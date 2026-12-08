import Foundation

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
}

enum APIConfiguration {
    /// Set API_BASE_URL in the app's Info.plist to the backend's reachable base URL.
    /// The localhost value is only a development default; a physical iPhone needs
    /// the backend's LAN address or a deployed HTTPS URL.
    static var baseURL: URL {
        let configuredValue = Bundle.main.object(forInfoDictionaryKey: "API_BASE_URL") as? String
        let value = configuredValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        return URL(string: (value?.isEmpty == false ? value! : "http://127.0.0.1:8000"))!
    }
}

final class APIHTTPClient {
    let baseURL: URL
    private let session: URLSession

    init(baseURL: URL = APIConfiguration.baseURL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    @discardableResult
    func send(
        path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: Data? = nil,
        completion: @escaping (Result<Data, APIError>) -> Void
    ) -> URLSessionDataTask? {
        let request: URLRequest
        do {
            request = try makeRequest(
                path: path,
                method: method,
                queryItems: queryItems,
                headers: headers,
                body: body
            )
        } catch let error as APIError {
            completion(.failure(error))
            return nil
        } catch {
            completion(.failure(.requestEncodingFailed(error)))
            return nil
        }

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            self.finish(data: data, response: response, error: error, completion: completion)
        }
        task.resume()
        return task
    }

    @discardableResult
    func download(
        from url: URL,
        completion: @escaping (Result<Data, APIError>) -> Void
    ) -> URLSessionDataTask {
        let task = session.dataTask(with: url) { [weak self] data, response, error in
            guard let self else { return }
            self.finish(data: data, response: response, error: error, completion: completion)
        }
        task.resume()
        return task
    }

    func decode<Response: Decodable>(
        _ type: Response.Type,
        from data: Data
    ) -> Result<Response, APIError> {
        do {
            return .success(try JSONDecoder().decode(type, from: data))
        } catch {
            return .failure(.responseDecodingFailed(error))
        }
    }

    private func makeRequest(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem],
        headers: [String: String],
        body: Data?
    ) throws -> URLRequest {
        let trimmedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let url = baseURL.appendingPathComponent(trimmedPath)
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidURL(path)
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let finalURL = components.url else {
            throw APIError.invalidURL(path)
        }

        var request = URLRequest(url: finalURL)
        request.httpMethod = method.rawValue
        request.timeoutInterval = 60
        request.httpBody = body

        if body != nil && headers["Content-Type"] == nil {
            request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        }
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        return request
    }

    private func finish(
        data: Data?,
        response: URLResponse?,
        error: Error?,
        completion: @escaping (Result<Data, APIError>) -> Void
    ) {
        let result: Result<Data, APIError>

        if let error = error as NSError? {
            if error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled {
                result = .failure(.transportFailed(error))
            } else {
                result = .failure(.transportFailed(error))
            }
        } else if let response = response as? HTTPURLResponse {
            let responseData = data ?? Data()
            if (200...299).contains(response.statusCode) {
                result = .success(responseData)
            } else {
                result = .failure(.httpError(
                    statusCode: response.statusCode,
                    message: Self.errorMessage(from: responseData)
                ))
            }
        } else {
            result = .failure(.invalidResponse)
        }

        DispatchQueue.main.async {
            completion(result)
        }
    }

    private static func errorMessage(from data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8)
        }
        return (object["detail"] as? String)
            ?? (object["message"] as? String)
            ?? (object["error"] as? String)
    }
}

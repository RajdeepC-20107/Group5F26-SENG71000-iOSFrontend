import Foundation

final class GetTrackURLMethod {
    private let client: APIHTTPClient

    init(client: APIHTTPClient) {
        self.client = client
    }

    @discardableResult
    func execute(
        userID: Int,
        trackID: Int,
        expiresIn: Int = 3600,
        completion: @escaping (Result<URL, APIError>) -> Void
    ) -> URLSessionDataTask? {
        let path = "/users/\(userID)/drives/\(trackID)/url"
        return client.send(
            path: path,
            method: .get,
            queryItems: [URLQueryItem(name: "expires_in", value: String(expiresIn))]
        ) { result in
            switch result {
            case .success(let data):
                do {
                    guard let url = try Self.extractURL(from: data) else {
                        completion(.failure(.malformedTrackURL))
                        return
                    }
                    completion(.success(url))
                } catch {
                    completion(.failure(.responseDecodingFailed(error)))
                }
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    /// The OpenAPI document does not define this response schema. Accept the
    /// typical {"url": "..."}, {"download_url": "..."}, and nested data forms.
    private static func extractURL(from data: Data) throws -> URL? {
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if let string = object as? String { return URL(string: string) }
        guard let dictionary = object as? [String: Any] else { return nil }

        for key in ["url", "download_url", "track_url", "signed_url"] {
            if let string = dictionary[key] as? String, let url = URL(string: string) {
                return url
            }
        }
        for key in ["data", "result"] {
            if let nested = dictionary[key] as? [String: Any] {
                for nestedKey in ["url", "download_url", "track_url", "signed_url"] {
                    if let string = nested[nestedKey] as? String, let url = URL(string: string) {
                        return url
                    }
                }
            }
        }
        return nil
    }
}

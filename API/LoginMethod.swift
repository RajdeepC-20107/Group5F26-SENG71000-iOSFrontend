import Foundation

struct LoginResponse {
    let userID: Int
    let fullName: String?
    let profileScore: Int?
}

final class LoginMethod {
    private let client: APIHTTPClient

    init(client: APIHTTPClient) {
        self.client = client
    }

    @discardableResult
    func execute(
        identifier: String,
        password: String,
        completion: @escaping (Result<LoginResponse, APIError>) -> Void
    ) -> URLSessionDataTask? {
        let request = LoginRequest(identifier: identifier, password: password)
        let body: Data
        do {
            body = try JSONEncoder().encode(request)
        } catch {
            completion(.failure(.requestEncodingFailed(error)))
            return nil
        }

        return client.send(
            path: "/login",
            method: .post,
            headers: ["Content-Type": "application/json; charset=UTF-8"],
            body: body
        ) { result in
            switch result {
            case .success(let data):
                do {
                    guard let response = try Self.parseResponse(from: data) else {
                        completion(.failure(.missingUserID))
                        return
                    }
                    completion(.success(response))
                } catch {
                    completion(.failure(.responseDecodingFailed(error)))
                }
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    private struct LoginRequest: Encodable {
        let identifier: String
        let password: String
    }

    /// The current backend returns user_id, full_name and profile_score. The
    /// OpenAPI schema omits that response shape, so fields are read defensively.
    private static func parseResponse(from data: Data) throws -> LoginResponse? {
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        guard let dictionary = findUserDictionary(in: object),
              let userID = integer(dictionary["user_id"] ?? dictionary["userId"] ?? dictionary["id"]) else {
            return nil
        }

        return LoginResponse(
            userID: userID,
            fullName: dictionary["full_name"] as? String ?? dictionary["fullName"] as? String,
            profileScore: integer(dictionary["profile_score"] ?? dictionary["profileScore"])
        )
    }

    private static func findUserDictionary(in value: Any) -> [String: Any]? {
        guard let dictionary = value as? [String: Any] else { return nil }
        if dictionary["user_id"] != nil || dictionary["userId"] != nil || dictionary["id"] != nil {
            return dictionary
        }
        for key in ["user", "data", "result", "account"] {
            if let nested = dictionary[key], let result = findUserDictionary(in: nested) {
                return result
            }
        }
        return nil
    }

    private static func integer(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }
}

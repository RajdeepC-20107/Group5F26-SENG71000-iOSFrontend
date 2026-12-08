import Foundation

struct UploadedDriveResponse: Decodable {
    let scoreID: Int?
    let trackID: Int?
    let score: Int?
    let profileScore: Int?

    enum CodingKeys: String, CodingKey {
        case scoreID = "score_id"
        case trackID = "track_id"
        case score
        case profileScore = "profile_score"
    }
}

final class UploadDriveMethod {
    private let client: APIHTTPClient

    init(client: APIHTTPClient) {
        self.client = client
    }

    @discardableResult
    func execute(
        userID: Int,
        gpxFileURL: URL,
        completion: @escaping (Result<UploadedDriveResponse?, APIError>) -> Void
    ) -> URLSessionDataTask? {
        let fileData: Data
        do {
            fileData = try Data(contentsOf: gpxFileURL)
        } catch {
            completion(.failure(.fileReadFailed(error)))
            return nil
        }

        let boundary = "DriverKarma-\(UUID().uuidString)"
        var body = Data()
        let filename = gpxFileURL.lastPathComponent.replacingOccurrences(of: "\"", with: "")
        body.appendUTF8("--\(boundary)\r\n")
        body.appendUTF8("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n")
        body.appendUTF8("Content-Type: application/gpx+xml\r\n\r\n")
        body.append(fileData)
        body.appendUTF8("\r\n--\(boundary)--\r\n")

        return client.send(
            path: "/users/\(userID)/drives",
            method: .post,
            headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"],
            body: body
        ) { result in
            switch result {
            case .success(let data):
                // An HTTP 201 means the drive was saved. A malformed or empty body
                // must not trigger a second upload of an already-saved drive.
                let response = data.isEmpty
                    ? nil
                    : try? JSONDecoder().decode(UploadedDriveResponse.self, from: data)
                completion(.success(response))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }
}

private extension Data {
    mutating func appendUTF8(_ string: String) {
        append(Data(string.utf8))
    }
}

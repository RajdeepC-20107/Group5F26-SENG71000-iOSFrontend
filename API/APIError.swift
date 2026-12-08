import Foundation

enum APIError: LocalizedError {
    case invalidURL(String)
    case requestEncodingFailed(Error)
    case transportFailed(Error)
    case invalidResponse
    case httpError(statusCode: Int, message: String?)
    case responseDecodingFailed(Error)
    case missingUserID
    case malformedTrackURL
    case fileReadFailed(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let path):
            return "The API URL is invalid: \(path)"
        case .requestEncodingFailed(let error):
            return "Unable to encode the request: \(error.localizedDescription)"
        case .transportFailed(let error):
            return "Network request failed: \(error.localizedDescription)"
        case .invalidResponse:
            return "The server returned an invalid response."
        case .httpError(let statusCode, let message):
            return message ?? "The server returned HTTP \(statusCode)."
        case .responseDecodingFailed(let error):
            return "Unable to read the server response: \(error.localizedDescription)"
        case .missingUserID:
            return "Login succeeded, but the response did not contain a user ID."
        case .malformedTrackURL:
            return "The server did not return a valid track download URL."
        case .fileReadFailed(let error):
            return "Unable to read the GPX file: \(error.localizedDescription)"
        }
    }
}

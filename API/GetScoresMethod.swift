import Foundation

final class GetScoresMethod {
    private let client: APIHTTPClient

    init(client: APIHTTPClient) {
        self.client = client
    }

    @discardableResult
    func execute(
        userID: Int,
        completion: @escaping (Result<[ScoreDTO], APIError>) -> Void
    ) -> URLSessionDataTask? {
        client.send(path: "/users/\(userID)/scores", method: .get) { result in
            switch result {
            case .success(let data):
                completion(self.client.decode([ScoreDTO].self, from: data))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }
}

struct ScoreDTO: Decodable {
    let scoreID: Int
    let score: Int
    let scoringNotes: String?
    let trackID: Int?
    let tracks: TrackDTO
    let penalties: [PenaltyDTO]

    enum CodingKeys: String, CodingKey {
        case scoreID = "score_id"
        case score
        case scoringNotes = "scoring_notes"
        case trackID = "track_id"
        case tracks = "Tracks"
        case penalties = "Penalties"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scoreID = try container.decode(Int.self, forKey: .scoreID)
        score = try container.decode(Int.self, forKey: .score)
        scoringNotes = try container.decodeIfPresent(String.self, forKey: .scoringNotes)
        trackID = try container.decodeIfPresent(Int.self, forKey: .trackID)
        tracks = try container.decode(TrackDTO.self, forKey: .tracks)
        penalties = try container.decodeIfPresent([PenaltyDTO].self, forKey: .penalties) ?? []
    }
}

struct TrackDTO: Decodable {
    let endTime: String
    let distanceMeters: Double?
    let startTime: String
    let trackObject: String?

    enum CodingKeys: String, CodingKey {
        case endTime = "end_time"
        case distanceMeters = "distance_m"
        case startTime = "start_time"
        case trackObject = "track_object"
    }
}

struct PenaltyDTO: Decodable {
    let occurredAt: String
    let penaltyType: String

    enum CodingKeys: String, CodingKey {
        case occurredAt = "occurred_at"
        case penaltyType = "penalty_type"
    }
}

enum BackendDateParser {
    static func date(from value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) { return date }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: value)
    }
}

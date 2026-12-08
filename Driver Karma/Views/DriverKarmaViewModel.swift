import Foundation
import CoreLocation
import Combine

struct UploadFailurePrompt: Identifiable {
    let id = UUID()
    let upload: PendingDriveUpload
    let message: String
}

final class DriverKarmaViewModel: ObservableObject {
    @Published private(set) var isAuthenticated: Bool
    @Published private(set) var isLoggingIn = false
    @Published var loginError: String?

    @Published private(set) var isLoadingScores = false
    @Published private(set) var overallScore = 0
    @Published private(set) var sessions: [DriveSession] = []
    @Published private(set) var lastSession: DriveSession?
    @Published private(set) var fullName = "Driver"
    @Published var scoresError: String?

    @Published private(set) var isSubmittingDrive = false
    @Published private(set) var uploadFailure: UploadFailurePrompt?
    @Published var driveQueueError: String?

    @Published private(set) var isLoadingTrackIDs: Set<Int> = []
    @Published private(set) var loadedTracks: [Int: [CLLocationCoordinate2D]] = [:]

    private let defaults: UserDefaults
    private let client: APIHTTPClient
    private let loginMethod: LoginMethod
    private let getScoresMethod: GetScoresMethod
    private let uploadDriveMethod: UploadDriveMethod
    private let getTrackURLMethod: GetTrackURLMethod
    private let pendingStore: PendingDriveUploadStore

    private var userID: Int?
    private var didBootstrap = false
    private var queuedUploads: [PendingDriveUpload] = []
    private var activeUpload: PendingDriveUpload?
    private var uploadedTrackIDsByScoreID: [String: Int] = [:]

    private let userIDDefaultsKey = "DriverKarma.authenticatedUserID"
    private let fullNameDefaultsKey = "DriverKarma.fullName"
    private let profileScoreDefaultsKey = "DriverKarma.profileScore"
    private let trackIDsDefaultsKey = "DriverKarma.trackIDsByScoreID"

    init(
        defaults: UserDefaults = .standard,
        client: APIHTTPClient = APIHTTPClient(),
        pendingStore: PendingDriveUploadStore = PendingDriveUploadStore()
    ) {
        self.defaults = defaults
        self.client = client
        self.pendingStore = pendingStore
        loginMethod = LoginMethod(client: client)
        getScoresMethod = GetScoresMethod(client: client)
        uploadDriveMethod = UploadDriveMethod(client: client)
        getTrackURLMethod = GetTrackURLMethod(client: client)

        let savedUserID = defaults.object(forKey: userIDDefaultsKey) as? Int
        userID = savedUserID
        isAuthenticated = savedUserID != nil
        isLoadingScores = savedUserID != nil
        fullName = defaults.string(forKey: fullNameDefaultsKey) ?? "Driver"
        overallScore = defaults.object(forKey: profileScoreDefaultsKey) as? Int ?? 0
        uploadedTrackIDsByScoreID = defaults.dictionary(forKey: trackIDsDefaultsKey) as? [String: Int] ?? [:]
    }

    func bootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true

        if let userID {
            loadScores(userID: userID)
        }
        retryPendingDrivesAtStartup()
    }

    func login(identifier: String, password: String) {
        let cleanIdentifier = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanIdentifier.isEmpty, !password.isEmpty else {
            loginError = "Enter your username or driver's licence number and password."
            return
        }

        isLoggingIn = true
        loginError = nil
        loginMethod.execute(identifier: cleanIdentifier, password: password) { [weak self] result in
            guard let self else { return }
            self.isLoggingIn = false
            // No sensitive info is stored, therefore saving auth into UserDefaults is acceptable here
            switch result {
            case .success(let loginResponse):
                self.userID = loginResponse.userID
                self.defaults.set(loginResponse.userID, forKey: self.userIDDefaultsKey)
                if let fullName = loginResponse.fullName {
                    self.fullName = fullName
                    self.defaults.set(fullName, forKey: self.fullNameDefaultsKey)
                }
                if let profileScore = loginResponse.profileScore {
                    self.overallScore = profileScore
                    self.defaults.set(profileScore, forKey: self.profileScoreDefaultsKey)
                }
                self.isAuthenticated = true
                self.loadScores(userID: loginResponse.userID)
                if self.activeUpload == nil && self.uploadFailure == nil {
                    self.retryPendingDrivesAtStartup()
                }
            case .failure(let error):
                self.loginError = error.localizedDescription
            }
        }
    }
    
    func logout() {
        self.defaults.removeObject(forKey: self.fullNameDefaultsKey)
        self.defaults.removeObject(forKey: self.profileScoreDefaultsKey)
        self.defaults.removeObject(forKey: self.userIDDefaultsKey)
        isAuthenticated = false
    }

    func loadScores() {
        guard let userID else {
            scoresError = "Please log in to load your driving data."
            return
        }
        loadScores(userID: userID)
    }

    private func loadScores(userID: Int) {
        isLoadingScores = true
        scoresError = nil

        getScoresMethod.execute(userID: userID) { [weak self] result in
            guard let self else { return }
            self.isLoadingScores = false
            switch result {
            case .success(let scoreDTOs):
                let sessions = scoreDTOs.compactMap { self.makeSession(from: $0) }.sorted {
                    $0.date > $1.date
                }
                self.sessions = sessions
                self.lastSession = sessions.first
                if scoreDTOs.isEmpty {
                    self.overallScore = 0
                } else {
                    let total = scoreDTOs.reduce(0) { $0 + $1.score }
                    self.overallScore = Int((Double(total) / Double(scoreDTOs.count)).rounded(.toNearestOrEven))
                }
                self.defaults.set(self.overallScore, forKey: self.profileScoreDefaultsKey)
                if sessions.isEmpty {
                    self.loadedTracks = [:]
                }
            case .failure(let error):
                self.scoresError = error.localizedDescription
            }
        }
    }

    func submitDrive(fileURL: URL?) {
        guard let fileURL else {
            driveQueueError = "The completed GPX track could not be found on this device."
            return
        }
        guard let userID else {
            driveQueueError = "Log in before submitting a drive. The GPX file has been kept on this device."
            return
        }

        do {
            let pending = try pendingStore.enqueue(fileAt: fileURL, userID: userID)
            try? FileManager.default.removeItem(at: fileURL)
            queuedUploads.append(pending)
            processNextUpload()
        } catch {
            driveQueueError = "The drive could not be queued for upload: \(error.localizedDescription)"
        }
    }

    func retryFailedUpload() {
        guard let failure = uploadFailure else { return }
        uploadFailure = nil
        activeUpload = failure.upload
        isSubmittingDrive = true
        performUpload(failure.upload)
    }

    /// Cancel dismisses the prompt but deliberately keeps the failed GPX and its
    /// metadata in Application Support so startup can retry it on the next launch.
    func cancelFailedUpload() {
        uploadFailure = nil
        activeUpload = nil
        queuedUploads.removeAll()
        isSubmittingDrive = false
    }

    func loadTrack(for session: DriveSession) {
        guard loadedTracks[session.id] == nil,
              !isLoadingTrackIDs.contains(session.id),
              let userID,
              let trackID = session.trackID else { return }

        isLoadingTrackIDs.insert(session.id)
        getTrackURLMethod.execute(userID: userID, trackID: trackID) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let url):
                self.client.download(from: url) { [weak self] downloadResult in
                    guard let self else { return }
                    self.isLoadingTrackIDs.remove(session.id)
                    switch downloadResult {
                    case .success(let data):
                        self.loadedTracks[session.id] = GPXCoordinateParser.parse(data)
                    case .failure:
                        self.loadedTracks[session.id] = []
                    }
                }
            case .failure:
                self.isLoadingTrackIDs.remove(session.id)
                self.loadedTracks[session.id] = []
            }
        }
    }

    func track(for sessionID: Int) -> [CLLocationCoordinate2D] {
        loadedTracks[sessionID] ?? []
    }

    func isLoadingTrack(_ sessionID: Int) -> Bool {
        isLoadingTrackIDs.contains(sessionID)
    }

    private func retryPendingDrivesAtStartup() {
        do {
            let pending = try pendingStore.allPending()
            let knownIDs = Set(queuedUploads.map(\.id)).union(activeUpload.map { [$0.id] } ?? [])
            queuedUploads.append(contentsOf: pending.filter { !knownIDs.contains($0.id) })
            processNextUpload()
        } catch {
            driveQueueError = "Unable to check for previously failed uploads: \(error.localizedDescription)"
        }
    }

    private func processNextUpload() {
        guard activeUpload == nil, uploadFailure == nil else { return }
        guard !queuedUploads.isEmpty else {
            isSubmittingDrive = false
            return
        }

        let next = queuedUploads.removeFirst()
        activeUpload = next
        isSubmittingDrive = true
        performUpload(next)
    }

    private func performUpload(_ upload: PendingDriveUpload) {
        let fileURL = pendingStore.fileURL(for: upload)
        uploadDriveMethod.execute(userID: upload.userID, gpxFileURL: fileURL) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let uploadResponse):
                self.pendingStore.remove(upload)
                if let scoreID = uploadResponse?.scoreID, let trackID = uploadResponse?.trackID {
                    self.uploadedTrackIDsByScoreID[String(scoreID)] = trackID
                    self.defaults.set(self.uploadedTrackIDsByScoreID, forKey: self.trackIDsDefaultsKey)
                }
                if let profileScore = uploadResponse?.profileScore {
                    self.overallScore = profileScore
                    self.defaults.set(profileScore, forKey: self.profileScoreDefaultsKey)
                }
                self.activeUpload = nil
                if self.userID == upload.userID {
                    self.loadScores(userID: upload.userID)
                }
                self.processNextUpload()
            case .failure(let error):
                self.isSubmittingDrive = false
                self.uploadFailure = UploadFailurePrompt(
                    upload: upload,
                    message: "Driver Karma couldn't upload this drive. \(error.localizedDescription)"
                )
            }
        }
    }

    private func makeSession(from dto: ScoreDTO) -> DriveSession? {
        guard let start = BackendDateParser.date(from: dto.tracks.startTime),
              let end = BackendDateParser.date(from: dto.tracks.endTime) else { return nil }

        func count(_ type: String) -> Int {
            dto.penalties.filter { $0.penaltyType == type }.count
        }

        let events = [
            DrivingEvent(kind: .hardBraking, count: count("hard_brake")),
            DrivingEvent(kind: .hardAcceleration, count: count("hard_acceleration")),
            DrivingEvent(kind: .speeding, count: count("speeding"))
        ]

        return DriveSession(
            id: dto.scoreID,
            trackID: dto.trackID ?? uploadedTrackIDsByScoreID[String(dto.scoreID)],
            date: end,
            duration: max(0, end.timeIntervalSince(start)),
            distanceKm: (dto.tracks.distanceMeters ?? 0) / 1_000,
            score: dto.score,
            track: [],
            events: events,
            scoringNotes: dto.scoringNotes,
            trackObject: dto.tracks.trackObject
        )
    }
}

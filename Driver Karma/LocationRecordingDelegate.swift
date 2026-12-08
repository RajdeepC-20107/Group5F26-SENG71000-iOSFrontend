//
//  LocationRecordingDelegate.swift
//  Driver Karma
//
//  Created by Antony Rudkovsky on 2026-11-13.
//

import Foundation
import CoreLocation


enum LocationRecordingError: Error {
    case locationServicesDisabled
    case permissionNotGranted
    case permissionNotDetermined
    case reducedAccuracy
    case alreadyRecording

    case locationAcquisitionFailed(String)

    case storageUnavailable(String)
    case storageFull
    case writeFailed(String)

    case recordingInterrupted(String)
}

extension LocationRecordingError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .locationServicesDisabled:
            return "Location services are disabled."

        case .permissionNotGranted:
            return "Location permission was denied or revoked."

        case .permissionNotDetermined:
            return "Location permission has not yet been determined."

        case .reducedAccuracy:
            return "Precise Location is turned off, so the GPS track would be inaccurate."

        case .alreadyRecording:
            return "The recorder is already active."

        case .locationAcquisitionFailed(let reason):
            return "Unable to acquire location: \(reason)"

        case .storageUnavailable(let reason):
            return "Recording storage is unavailable: \(reason)"

        case .storageFull:
            return "Recording stopped because the device storage is full."

        case .writeFailed(let reason):
            return "Unable to save the GPS track: \(reason)"

        case .recordingInterrupted(let reason):
            return "GPS recording was interrupted: \(reason)"
        }
    }
}

enum LocationRecordingState {
    case idle
    case recording
    /// Still recording, but no usable fixes are arriving right now.
    case degraded(LocationRecordingError)
    /// The session died. The file is closed and valid up to the last recorded point.
    /// Calling `stop()` acknowledges the failure and returns to `.idle`.
    case failed(LocationRecordingError)
}

extension LocationRecordingState {
    var isActive: Bool {
        switch self {
        case .recording, .degraded: return true
        case .idle, .failed:        return false
        }
    }
}

final class LocationRecordingDelegate: NSObject, CLLocationManagerDelegate, ObservableObject {

    // MARK: - Tunables

    /// Fixes less accurate than this (metres) are dropped. Also drops the blurred
    /// fixes you get under "Precise Location: Off".
    private static let maxAcceptableAccuracy: CLLocationAccuracy = 50

    /// Stop cleanly when free space drops below this. One point is ~200 bytes, so
    /// 10 MB is hours of headroom even after the check trips.
    private static let minimumFreeBytes: Int64 = 10 * 1_024 * 1_024

    /// write() already survives an app crash (the data is in the kernel's buffers).
    /// fsync only protects against power loss / kernel panic, so don't do it per point.
    private static let syncInterval: TimeInterval = 15
    private static let storageCheckInterval: TimeInterval = 30

    // MARK: - Shared formatting

    private static let timeFormatter = ISO8601DateFormatter()

    private static let footer = Data("  </trkseg>\n </trk>\n</gpx>\n".utf8)

    // MARK: - State

    private let manager = CLLocationManager()
    private var fileHandle: FileHandle?

    /// Byte offset where the footer currently starts, i.e. the end of the last good point.
    private var committedOffset: UInt64 = 0
    private var startedAt = Date.distantPast
    private var lastSync = Date.distantPast
    private var lastStorageCheck = Date.distantPast

    private(set) var recordingURL: URL?

    @Published private(set) var state: LocationRecordingState = .idle
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined

    /// Called after a batch has been written to disk, with the newest recorded fix.
    /// Assign a closure that captures `[weak ...]`; this object usually outlives the UI.
    var didSuccessfullyUpdateLocations: (CLLocation) -> Void = { _ in }

    // MARK: - Lifecycle

    override init() {
        super.init()

        assert(Thread.isMainThread, "Create LocationRecordingDelegate on the main thread.")

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false

        // Setting allowsBackgroundLocationUpdates without the "Location updates"
        // background mode is an uncatchable crash, so check the Info.plist first.
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        if modes.contains("location") {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        } else {
            assertionFailure("Enable Signing & Capabilities > Background Modes > Location updates.")
        }

        authorizationStatus = manager.authorizationStatus
    }

    deinit {
        manager.stopUpdatingLocation()
        try? fileHandle?.close()
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    // MARK: - Start / stop

    func start(trackName: String? = nil) -> Result<Void, LocationRecordingError> {
        if state.isActive {
            return .failure(.alreadyRecording)
        }

        // Not calling CLLocationManager.locationServicesEnabled(): Xcode flags it as
        // main-thread-blocking, and system-wide "off" is reported as .denied anyway.
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            break
        case .notDetermined:
            return .failure(.permissionNotDetermined)
        default:
            return .failure(.permissionNotGranted)
        }

        guard manager.accuracyAuthorization == .fullAccuracy else {
            return .failure(.reducedAccuracy)
        }

        if let free = Self.availableBytes(), free < Self.minimumFreeBytes {
            return .failure(.storageFull)
        }

        let name = trackName ?? Self.timeFormatter.string(from: Date())

        do {
            try createGPXFile(trackName: name)
        } catch {
            // Never started, so don't enter .failed; just report to the caller.
            return .failure(makeStorageError(error))
        }

        let now = Date()
        startedAt = now
        lastSync = now
        lastStorageCheck = now

        state = .recording
        manager.startUpdatingLocation()

        return .success(())
    }

    func stop() {
        switch state {
        case .idle:
            return
        case .failed:
            // fail() already closed the file; this just acknowledges the failure.
            state = .idle
            return
        case .recording, .degraded:
            break
        }

        manager.stopUpdatingLocation()

        guard let handle = fileHandle else {
            state = .failed(.recordingInterrupted("The GPX file handle is unavailable."))
            return
        }

        // The footer is already in place, so there is nothing left to write.
        // We only need to flush and close, and to NOT swallow errors doing it:
        // the legacy synchronizeFile()/closeFile() swallow them.
        do {
            try handle.synchronize()
            try handle.close()
            fileHandle = nil
            state = .idle
        } catch {
            try? handle.close()
            fileHandle = nil
            state = .failed(makeStorageError(error))
        }
    }

    // MARK: - File handling

    private func createGPXFile(trackName: String) throws {
        guard let documentsDirectory = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first else {
            throw LocationRecordingError.storageUnavailable("Documents directory is unavailable.")
        }

        let url = documentsDirectory.appendingPathComponent("Track-\(UUID().uuidString).gpx")

        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw LocationRecordingError.storageUnavailable("Unable to create the GPX file.")
        }

        let handle: FileHandle
        do {
            handle = try FileHandle(forWritingTo: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }

        let header = Data(Self.header(named: trackName).utf8)

        do {
            // Header + footer in one write: from this moment the file is valid GPX.
            try handle.write(contentsOf: header + Self.footer)
            try handle.synchronize()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: url)
            throw error
        }

        fileHandle = handle
        committedOffset = UInt64(header.count)
        recordingURL = url
    }

    private static func header(named name: String) -> String {
        [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<gpx version="1.1" creator="Driver Karma" xmlns="http://www.topografix.com/GPX/1/1">"#,
            " <trk>",
            "  <name>\(name.xmlEscaped)</name>",
            "  <trkseg>",
            ""
        ].joined(separator: "\n")
    }

    private static func trackPoint(_ location: CLLocation) -> String {
        var point = String(
            format: "   <trkpt lat=\"%.7f\" lon=\"%.7f\">\n",
            location.coordinate.latitude,
            location.coordinate.longitude
        )

        // verticalAccuracy < 0 means the altitude is invalid; omit it rather than lie.
        if location.verticalAccuracy >= 0 {
            point += String(format: "    <ele>%.1f</ele>\n", location.altitude)
        }

        point += "    <time>\(timeFormatter.string(from: location.timestamp))</time>\n"
        point += "   </trkpt>\n"
        return point
    }

    // MARK: - Recording

    private func record(_ locations: [CLLocation]) {
        guard let handle = fileHandle else {
            fail(.recordingInterrupted("The GPX file handle is unavailable."))
            return
        }

        // Drop invalid (<0), imprecise, and stale/cached fixes (older than start()).
        let usable = locations.filter {
            $0.horizontalAccuracy >= 0
                && $0.horizontalAccuracy <= Self.maxAcceptableAccuracy
                && $0.timestamp >= startedAt
        }

        guard let latest = usable.last else { return }

        let points = Data(usable.map { Self.trackPoint($0) }.joined().utf8)

        do {
            // Overwrite the old footer with new points + a fresh footer. The payload is
            // always longer than the footer it replaces, so no truncation is needed.
            try handle.seek(toOffset: committedOffset)
            try handle.write(contentsOf: points + Self.footer)
            committedOffset += UInt64(points.count)
        } catch {
            failRollingBack(makeStorageError(error))
            return
        }

        if case .degraded = state {
            state = .recording
        }

        didSuccessfullyUpdateLocations(latest)

        let now = Date()

        if now.timeIntervalSince(lastSync) >= Self.syncInterval {
            do {
                try handle.synchronize()
                lastSync = now
            } catch {
                fail(makeStorageError(error))
                return
            }
        }

        if now.timeIntervalSince(lastStorageCheck) >= Self.storageCheckInterval {
            lastStorageCheck = now

            if let free = Self.availableBytes(), free < Self.minimumFreeBytes {
                // Stop while there is still room: the file is valid as it stands.
                fail(.storageFull)
            }
        }
    }

    // MARK: - Failure handling

    /// A write can fail halfway and leave garbage after `committedOffset`, possibly
    /// clobbering the footer. Restore it in place. These bytes already exist on disk,
    /// so this typically needs no new space, and truncating frees any partial extension.
    /// Best effort: if even this fails, the uploader still has to tolerate a bad file.
    private func failRollingBack(_ error: LocationRecordingError) {
        if let handle = fileHandle {
            try? handle.seek(toOffset: committedOffset)
            try? handle.write(contentsOf: Self.footer)
            try? handle.truncate(atOffset: committedOffset + UInt64(Self.footer.count))
        }

        fail(error)
    }

    private func fail(_ error: LocationRecordingError) {
        manager.stopUpdatingLocation()

        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil

        state = .failed(error)
    }

    private func makeStorageError(_ error: Error) -> LocationRecordingError {
        if let recordingError = error as? LocationRecordingError {
            return recordingError
        }

        if Self.isOutOfSpace(error as NSError) {
            return .storageFull
        }

        return .writeFailed(error.localizedDescription)
    }

    /// FileHandle may surface "disk full" as a Cocoa error or as a POSIX errno,
    /// possibly wrapped, so check both domains and the underlying error.
    private static func isOutOfSpace(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError {
            return true
        }

        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) || error.code == Int(EDQUOT) {
            return true
        }

        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isOutOfSpace(underlying)
        }

        return false
    }

    /// "Important usage" capacity includes space iOS will purge on demand, so a low
    /// value here really does mean the disk is nearly full.
    private static func availableBytes() -> Int64? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    // MARK: - CLLocationManagerDelegate

    func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        // Also swallows stragglers delivered after stop() or a failure.
        guard state.isActive else { return }

        record(locations)
    }

    func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        // A late error must not resurrect a stopped or failed recorder.
        guard state.isActive else { return }

        if let clError = error as? CLError, clError.code == .denied {
            fail(.permissionNotGranted)
            return
        }

        // .locationUnknown and friends are transient; CoreLocation keeps trying.
        state = .degraded(.locationAcquisitionFailed(error.localizedDescription))
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus

        guard state.isActive else { return }

        switch manager.authorizationStatus {
        case .denied, .restricted:
            fail(.permissionNotGranted)

        default:
            // Blurred fixes are filtered out by maxAcceptableAccuracy, so say so.
            if manager.accuracyAuthorization != .fullAccuracy {
                state = .degraded(.reducedAccuracy)
            }
        }
    }
}

private extension String {
    var xmlEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

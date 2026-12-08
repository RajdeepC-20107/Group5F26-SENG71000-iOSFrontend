import SwiftUI
import MapKit

private struct RecordingAlert {
    enum Kind {
        case couldNotStart
        case recordingStopped
    }

    let kind: Kind
    let title: String
    let message: String
}

struct RecordingView: View {
    @ObservedObject var live: LiveDriveState
    var onStop: () -> Void

    @EnvironmentObject private var recorder: LocationRecordingDelegate
    @Environment(\.dismiss) private var dismiss

    @State private var region: MKCoordinateRegion
    @State private var tracking: MapUserTrackingMode = .follow
    @State private var activeAlert: RecordingAlert?
    @State private var awaitingPermission = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(live: LiveDriveState, onStop: @escaping () -> Void) {
        self.live = live
        self.onStop = onStop
        _region = State(initialValue: MKCoordinateRegion(
            center: live.coordinate ?? CLLocationCoordinate2D(latitude: 0, longitude: 0),
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        ))
    }

    var body: some View {
        ZStack {
            Map(coordinateRegion: $region,
                showsUserLocation: true,
                userTrackingMode: $tracking)
                .ignoresSafeArea()

            VStack {
                speedPanel
                Spacer()
                controlPanel
            }
            .padding()
        }
        .onAppear {
            // onAppear can fire more than once; both calls are safe to repeat.
            attachLiveUpdates()
            startRecording()
        }
        .onDisappear {
            recorder.didSuccessfullyUpdateLocations = { _ in }
        }
        // Replaces the DispatchWorkItem + Thread.sleep loop: that one pinned a
        // userInteractive thread, mutated @State off the main thread, and drifted.
        .onReceive(ticker) { _ in
            if recorder.state.isActive {
                live.elapsed += 1
            }
        }
        // Mid-drive failures (disk full, permission revoked) must not be silent.
        .onReceive(recorder.$state) { newState in
            if case .failed(let error) = newState {
                activeAlert = RecordingAlert(
                    kind: .recordingStopped,
                    title: "Recording Stopped",
                    message: message(for: error) + "\n\nYour drive up to this point has been kept."
                )
            }
        }
        // First-launch flow: the permission prompt is asynchronous, so retry once answered.
        .onChange(of: recorder.authorizationStatus) { _ in
            guard awaitingPermission, recorder.authorizationStatus != .notDetermined else { return }
            awaitingPermission = false
            startRecording()
        }
        .alert(
            activeAlert?.title ?? "",
            isPresented: Binding(
                get: { activeAlert != nil },
                set: { if !$0 { activeAlert = nil } }
            ),
            presenting: activeAlert
        ) { info in
            Button("OK", role: .cancel) {
                switch info.kind {
                case .couldNotStart:
                    dismiss()
                case .recordingStopped:
                    finishDrive()
                }
            }
        } message: { info in
            Text(info.message)
        }
    }

    // MARK: - Recording control

    private func attachLiveUpdates() {
        // [weak live]: the recorder outlives this view and must not keep it alive.
        recorder.didSuccessfullyUpdateLocations = { [weak live] location in
            live?.coordinate = location.coordinate
            // CLLocation.speed is m/s and negative when invalid.
            live?.speedKmh = max(0, Int((location.speed * 3.6).rounded()))
        }
    }

    private func startRecording() {
        switch recorder.start() {
        case .success:
            awaitingPermission = false

        case .failure(let error):
            switch error {
            case .alreadyRecording:
                // View re-appeared mid-drive. Not an error.
                break

            case .permissionNotDetermined:
                awaitingPermission = true
                recorder.requestPermission()

            default:
                activeAlert = RecordingAlert(
                    kind: .couldNotStart,
                    title: "Unable to Start Recording",
                    message: message(for: error)
                )
            }
        }
    }

    private func finishDrive() {
        recorder.stop()
        onStop()
    }

    private func message(for error: LocationRecordingError) -> String {
        switch error {
        case .locationServicesDisabled, .permissionNotGranted:
            return "Location permission is required to record your drive. Please enable it in Settings."
        case .reducedAccuracy:
            return "Driver Karma needs Precise Location to record your drive. Please turn it on in Settings."
        case .storageFull:
            return "Recording your drive requires free storage on your device, and yours is full."
        default:
            return error.localizedDescription
        }
    }

    // MARK: - Status

    private var statusText: String {
        if awaitingPermission { return "Waiting for permission…" }

        switch recorder.state {
        case .idle:      return "Starting…"
        case .recording: return "Recording"
        case .degraded:  return "Searching for GPS…"
        case .failed:    return "Recording stopped"
        }
    }

    private var statusColor: Color {
        switch recorder.state {
        case .recording: return .red
        case .degraded:  return .orange
        case .idle, .failed: return .gray
        }
    }

    // MARK: - Panels

    private var speedPanel: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(live.speedKmh)")
                    .font(.system(size: 72, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("km/h")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let limit = live.speedLimitKmh {
                Text("\(limit)")
                    .font(.title2.bold())
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(.white))
                    .overlay(Circle().stroke(.red, lineWidth: 5))
                    .foregroundStyle(.black)
                    .accessibilityLabel("Speed limit \(limit)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private var controlPanel: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Circle().fill(statusColor).frame(width: 10, height: 10)
                Text(statusText)
                    .font(.subheadline.weight(.semibold))
            }
            Text(live.elapsed.clock)
                .font(.system(size: 48, weight: .semibold, design: .rounded))
                .monospacedDigit()

            Button(role: .destructive) {
                finishDrive()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}


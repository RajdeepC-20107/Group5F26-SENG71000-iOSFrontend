import SwiftUI

private enum Route: Hashable {
    case profile
    case history
    case session(Int)   // DriveSession.id
}

struct RootView: View {
    @ObservedObject var live: LiveDriveState
    @EnvironmentObject private var recorder: LocationRecordingDelegate
    @StateObject private var viewModel = DriverKarmaViewModel()

    @State private var path: [Route] = []
    @State private var showRecording = false
    
    @ObservedObject private var launch = DriveLaunchCoordinator.shared
    @Environment(\.scenePhase) private var scenePhase

    private func consumeLaunchRequest() {
        guard let t = launch.requestedAt else { return }
        guard viewModel.isAuthenticated, !viewModel.isSubmittingDrive else { return }
        launch.requestedAt = nil
        if !showRecording && !recorder.state.isActive { showRecording = true }
    }

    private var profile: DriverProfile {
        DriverProfile(fullName: viewModel.fullName, address: "", email: "")
    }

    var body: some View {
        Group {
            if viewModel.isAuthenticated {
                authenticatedContent
            } else {
                LoginView(
                    isLoading: viewModel.isLoggingIn,
                    errorMessage: viewModel.loginError,
                    onLogin: { identifier, password in
                        viewModel.login(identifier: identifier, password: password)
                    }
                )
            }
        }
        .task {
            viewModel.bootstrap()
        }
        .sheet(isPresented: Binding(
            get: { viewModel.isSubmittingDrive },
            set: { _ in }
        )) {
            UploadProgressView()
                .presentationDetents([.height(170)])
                .presentationDragIndicator(.hidden)
                .interactiveDismissDisabled()
        }
        .alert(
            viewModel.uploadFailure == nil ? "Drive Not Queued" : "Couldn't Upload Drive",
            isPresented: Binding(
                get: { viewModel.uploadFailure != nil || viewModel.driveQueueError != nil },
                set: { isPresented in
                    if !isPresented {
                        if viewModel.uploadFailure != nil {
                            viewModel.cancelFailedUpload()
                        } else {
                            viewModel.driveQueueError = nil
                        }
                    }
                }
            )
        ) {
            if viewModel.uploadFailure != nil {
                Button("Retry") { viewModel.retryFailedUpload() }
                Button("Cancel", role: .cancel) { viewModel.cancelFailedUpload() }
            } else {
                Button("OK", role: .cancel) { viewModel.driveQueueError = nil }
            }
        } message: {
            if let failure = viewModel.uploadFailure {
                Text(failure.message + "\n\nThe GPX track will be kept on this device and retried the next time the app starts.")
            } else {
                Text(viewModel.driveQueueError ?? "")
            }
        }
        .onChange(of: launch.requestedAt) { _ in consumeLaunchRequest() }
        .onChange(of: viewModel.isAuthenticated) { _ in consumeLaunchRequest() }
        .onChange(of: viewModel.isSubmittingDrive) { _ in consumeLaunchRequest() }
        .onChange(of: scenePhase) { _ in consumeLaunchRequest() }
    }

    private var authenticatedContent: some View {
        NavigationStack(path: $path) {
            HomeView(
                score: viewModel.overallScore,
                lastSession: viewModel.lastSession,
                isLoading: viewModel.isLoadingScores,
                errorMessage: viewModel.scoresError,
                onRetry: { viewModel.loadScores() },
                onStartRecording: { showRecording = true },
                onOpenSession: {
                    if let id = viewModel.lastSession?.id {
                        path.append(.session(id))
                    }
                },
                onOpenProfile: { path.append(.profile) },
                onOpenHistory: { path.append(.history) }
            )
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .profile:
                    ProfileView(
                        profile: profile,
                        onSave: { _ in path.removeAll() },
                        onResetPassword: {},
                        onLogout: {
                            path.removeAll()
                            viewModel.logout()
                        }
                    )
                case .history:
                    DriveHistoryView(
                        sessions: viewModel.sessions,
                        viewModel: viewModel,
                        onSelectSession: { session in
                            path.append(.session(session.id))
                        }
                    )
                case .session(let id):
                    if let session = viewModel.sessions.first(where: { $0.id == id }) {
                        SessionDetailView(
                            session: session,
                            viewModel: viewModel,
                            onSubmitAppeal: { _ in }
                        )
                    } else {
                        Text("This drive is no longer available.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showRecording) {
            RecordingView(live: live, onStop: {
                viewModel.submitDrive(fileURL: recorder.recordingURL)
                showRecording = false
                live.coordinate = nil
                live.speedLimitKmh = nil
                live.elapsed = 0
                live.speedKmh = 0
            })
        }
    }
}

private struct UploadProgressView: View {
    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text("Submitting your drive…")
                .font(.headline)
            Text("Your GPX track is being uploaded and scored.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

import SwiftUI

struct HomeView: View {
    let score: Int
    let lastSession: DriveSession?
    let isLoading: Bool
    let errorMessage: String?
    var onRetry: () -> Void
    var onStartRecording: () -> Void
    var onOpenSession: () -> Void
    var onOpenProfile: () -> Void
    var onOpenHistory: () -> Void

    var body: some View {
        Group {
            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("Loading your driving data…")
                        .foregroundStyle(.secondary)
                    Button("Begin recording", action: onStartRecording)
                        .buttonStyle(.bordered)
                        .padding(.top, 8)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Couldn't Load Drives")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry", action: onRetry)
                        .buttonStyle(.borderedProminent)
                    Button("Begin recording", action: onStartRecording)
                        .buttonStyle(.bordered)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                homeContent
            }
        }
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: onOpenProfile) {
                    Image(systemName: "person.crop.circle")
                        .font(.title2)
                }
                .accessibilityLabel("Profile")
            }
        }
    }

    private var homeContent: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)

            VStack(spacing: 8) {
                Text("Your driving score")
                    .font(.title)
                    .bold()
                    .foregroundStyle(.secondary)
                    .padding(30)
                ScoreRing(score: score)
                    .frame(width: 240, height: 240)
            }

            if let lastSession {
                List {
                    Button(action: onOpenSession) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Last drive")
                                    .font(.body.weight(.semibold))
                                Text(lastSession.date, style: .relative)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(lastSession.score)")
                                .font(.title3.bold())
                                .foregroundStyle(lastSession.score.scoreColor)
                            Image(systemName: "chevron.right")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color(.secondarySystemBackground))
                    Button("Drive History", action: onOpenHistory)
                        .listRowBackground(Color(.secondarySystemBackground))
                }
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "car.side")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No drives yet")
                        .font(.headline)
                    Text("Your driving score will appear here after your first drive.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxHeight: 150)
            }

            Spacer(minLength: 0)

            Button(action: onStartRecording) {
                Label("Begin recording", systemImage: "record.circle")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
        }
    }
}

import SwiftUI

struct DriveHistoryView: View {
    let sessions: [DriveSession]
    @ObservedObject var viewModel: DriverKarmaViewModel
    var onSelectSession: (DriveSession) -> Void

    var body: some View {
        Group {
            if sessions.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "car.side")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary)
                    Text("No drives yet")
                        .font(.title3.weight(.semibold))
                    Text("Completed drives will appear here after they have been uploaded.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(sessions) { session in
                    Button {
                        onSelectSession(session)
                    } label: {
                        DriveHistoryRow(session: session)
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Drive History")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DriveHistoryRow: View {
    let session: DriveSession

    private var eventCount: Int {
        session.events.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.body.weight(.semibold))

                Text("\(session.distanceKm > 0 ? String(format: "%.1f km", session.distanceKm) : "— km") · \(session.duration.clock)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Text(eventCount == 0
                     ? "No recorded events"
                     : "\(eventCount) driving event\(eventCount == 1 ? "" : "s")")
                    .font(.subheadline)
                    .foregroundStyle(eventCount == 0 ? .green : .secondary)
            }
            Spacer()
            Text("\(session.score)")
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(session.score.scoreColor)
            Image(systemName: "chevron.right")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
        .contentShape(Rectangle())
    }
}

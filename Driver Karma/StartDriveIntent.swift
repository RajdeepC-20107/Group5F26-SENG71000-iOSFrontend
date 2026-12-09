//
//  StartDriveIntent.swift
//  Driver Karma
//
//  Created by Antony Rudkovsky on 2026-12-09.
//

import Foundation
import AppIntents

@MainActor
final class DriveLaunchCoordinator: ObservableObject {
    static let shared = DriveLaunchCoordinator()
    @Published var requestedAt: Date?
}

struct StartDriveIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Drive"
    static var description = IntentDescription("Starts recording a drive.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        DriveLaunchCoordinator.shared.requestedAt = .now
        return .result(dialog: "Starting your drive.")
    }
}

struct DriverKarmaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartDriveIntent(),
            phrases: [
                "Start a drive in \(.applicationName)",
                "Start recording in \(.applicationName)",
                "Begin a drive with \(.applicationName)"
            ],
            shortTitle: "Start Drive",
            systemImageName: "record.circle"
        )
    }
}

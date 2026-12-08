//
//  Driver_KarmaApp.swift
//  Driver Karma
//
//  Created by Antony Rudkovsky on 2026-10-03.
//

import SwiftUI

@main
struct Driver_KarmaApp: App {
    @StateObject private var recorder = LocationRecordingDelegate()
    @StateObject private var live = LiveDriveState()

    var body: some Scene {
        WindowGroup {
            RootView(live: live)
                .environmentObject(recorder)
        }
    }
}

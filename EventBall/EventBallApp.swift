//
//  EventBallApp.swift
//  EventBall
//
//  Created by Giorgis Tsoukaris on 9/10/26.
//

import SwiftUI
import SwiftData

@main
struct EventBallApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        // Saved matches live on the phone (SwiftData).
        .modelContainer(for: Match.self)
    }
}

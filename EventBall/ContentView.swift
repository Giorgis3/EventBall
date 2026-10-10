//
//  ContentView.swift
//  EventBall
//
//  Created by Giorgis Tsoukaris on 9/10/26.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    var body: some View {
        MatchesListView()
    }
}

#Preview {
    ContentView()
        .modelContainer(for: Match.self, inMemory: true)
}

//
//  CoughlyApp.swift
//  Coughly
//
//  Created by Dimas Putra on 18/08/26.
//

import SwiftUI

@main
struct CoughlyApp: App {
    @StateObject private var coughStore = CoughStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(coughStore)
        }
    }
}

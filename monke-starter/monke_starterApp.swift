//
//  monke_starterApp.swift
//  monke-starter
//
//  Created by hater__ on 2026-06-11.
//

import SwiftUI
import MonkeToast

@main
struct monke_starterApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .toastStack()
                .environment(Toaster.shared)
        }
    }
}

import SwiftUI
import WatchKit

// MARK: - نهج on Apple Watch
//
// A companion of the iPhone app, read-only: how many requests wait for the person who decides (kind and age only), whether
// the emergency stop is on, and for an employee the stage of their own request. No sign-in and no network: the iPhone hands
// over a ready reading (`NahjWatchLink` there, the kit's `WatchReceiver` here). No approval, rejection, stop or resume from
// the wrist: «افتح على الآيفون». See apple/watch/README.md.

@main
struct NahjWatchApp: App {
    init() {
        WatchKitConfig.relevanceKinds = [NahjWristKinds.face, NahjWristKinds.stack]
        #if DEBUG
        // `-NahjWristSample decider|emergency|employee|approved|viewer|waiting|stale|signedout`: a demo reading for a simulator.
        WatchKitConfig.debugSeed = {
            guard let name = UserDefaults.standard.string(forKey: "NahjWristSample") else { return nil }
            return NahjWristSample.snapshot(name, at: Date())
        }
        #endif
        WatchReceiver.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            NahjRootView()
        }
        // The system wakes the app for a complication transfer from the iPhone: the two calls of 6.9 can tap then.
        .backgroundTask(.watchConnectivity) {
            await WatchReceiver.shared.drain()
            await MainActor.run { NahjWristHaptics.shared.check() }
        }
    }
}

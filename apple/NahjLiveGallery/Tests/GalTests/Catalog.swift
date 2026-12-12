// The NAHJ Live Activity gallery: every moment and every state of NAHJ's one card on every surface, light and dark, Arabic and
// English, plus the large-text sizes. Run: cd apple/NahjLiveGallery && LIVE_GALLERY_DIR=<scratch dir> ~/.appstoreconnect/rel/heavy.sh swift test
// It writes PNGs and an index.html into that folder and nowhere else (never commit the output); without the variable it skips.
// The sources are symlinks to the files that ship; Palette.swift stands in for NahjPalette (apple/ios/App/Shared/NahjShared.swift).
import SwiftUI
import XCTest
@testable import Gal

private let T = liveGalleryNow
private func ago(_ s: TimeInterval) -> Date { T.addingTimeInterval(-s) }

/// What the widget puts under the card: the real buttons look like these (the real ones are Link and Button(intent:)).
private struct GalButtons: View {
    let face: NahjLiveFace
    var body: some View {
        let review = face.destination == "review"
        HStack(spacing: 8) {
            Label(review ? NahjLiveWords.review(arabic: face.arabic) : NahjLiveFace.Words.open(face.arabic), systemImage: review ? "faceid" : "arrow.up.forward.app")
                .frame(maxWidth: .infinity).padding(.vertical, 5)
                .background(Capsule().fill(NahjPalette.tint)).foregroundStyle(NahjPalette.deep)
            if !face.isFinal {
                Label(NahjLiveFace.Words.hide(face.arabic), systemImage: "eye.slash").frame(maxWidth: .infinity).padding(.vertical, 5)
                    .background(Capsule().stroke(Color.white.opacity(0.6))).foregroundStyle(.white)
            }
        }
        .font(.caption.weight(.semibold)).labelStyle(.titleAndIcon)
    }
}

struct Spec {
    var name: String
    var state: (Bool) -> NahjLiveState
    var stale = false
    /// When the system says the card is stale (a reading older than this is drawn as old).
    var staleDate: Date? = nil
    var now: Date = T
    /// Phase 10: the system's look (full colour, or tinted/clear as `accented`).
    var style: LiveRenderStyle = .fullColor
}

/// A day inside Ramadan 1447 (19 Feb 2026) for the season entries.
private let ramadanDay = Date(timeIntervalSince1970: 1_771_500_000)

private func s(_ m: NahjMoment?, n: Int? = nil, pending: Int = 3, since: TimeInterval? = nil, risk: Int = 0, kind: String? = nil, others: Int? = nil, stage: String? = nil) -> (Bool) -> NahjLiveState {
    { ar in NahjLiveState(pending: pending, since: since.map(ago), risk: risk, arabic: ar, kind: kind, top: "x", moment: m?.rawValue, n: n, others: others, stage: stage) }
}

let specs: [Spec] = [
    // 1. Approvals waiting (the first release's card)
    Spec(name: "approvals-medium", state: s(nil, pending: 1, since: 1500, risk: 1, kind: "other")),
    Spec(name: "approvals-high-3", state: s(nil, pending: 3, since: 2700, risk: 2, kind: "money")),
    Spec(name: "approvals-critical-refund", state: s(nil, pending: 2, since: 7200, risk: 3, kind: "refund")),
    Spec(name: "approvals-critical-plus-2", state: s(nil, pending: 2, since: 900, risk: 3, kind: "external", others: 2)),
    Spec(name: "approvals-low-no-time", state: s(nil, pending: 4, since: nil, risk: 0, kind: "records")),
    Spec(name: "approvals-old-reading", state: s(nil, pending: 3, since: 2700, risk: 2, kind: "money"), stale: true),
    Spec(name: "approvals-much-older-no-number", state: s(nil, pending: 3, since: 2700, risk: 2, kind: "money"), staleDate: ago(3 * 3600 + 7200)),
    // 2. Emergency stop
    Spec(name: "emergency-on-3-skills", state: s(.emergency, n: 3, since: 600)),
    Spec(name: "emergency-on-1-skill", state: s(.emergency, n: 1, since: 120)),
    Spec(name: "emergency-on-12-skills-plus-1", state: s(.emergency, n: 12, since: 3900, others: 1)),
    Spec(name: "emergency-resumed-final", state: s(.emergency, n: 3, stage: "resumed")),
    Spec(name: "emergency-old-reading", state: s(.emergency, n: 3, since: 600), stale: true),
    // 3. Escalated tasks
    Spec(name: "escalated-2", state: s(.escalated, n: 2)),
    Spec(name: "escalated-5-plus-2", state: s(.escalated, n: 5, others: 2)),
    Spec(name: "escalated-old-reading", state: s(.escalated, n: 2), stale: true),
    // 4. Connector
    Spec(name: "connector", state: s(.connector, n: 1)),
    Spec(name: "connector-plus-1", state: s(.connector, n: 1, others: 1)),
    // 5. Skills ready to promote
    Spec(name: "training-1", state: s(.training, n: 1)),
    Spec(name: "training-4-plus-1", state: s(.training, n: 4, others: 1)),
    // 6. My request
    Spec(name: "request-waiting-1", state: s(.request, n: 1, since: 1500)),
    Spec(name: "request-waiting-3", state: s(.request, n: 3, since: 5400)),
    Spec(name: "request-approved-final", state: s(.request, n: 1, stage: "approved")),
    Spec(name: "request-rejected-final", state: s(.request, n: 1, stage: "rejected")),
    // 7. Teaching session
    Spec(name: "teaching-recording", state: s(.teaching, n: 0, since: 1260)),
    Spec(name: "teaching-just-started", state: s(.teaching, n: 0, since: -90)),
    Spec(name: "teaching-old-reading", state: s(.teaching, n: 0, since: 1260), stale: true),
    // Phase 10: seasons (a moon on calm cards only) and the tinted/clear look (best effort)
    Spec(name: "season-ramadan-training", state: s(.training, n: 1), now: ramadanDay),
    Spec(name: "season-ramadan-request-approved", state: s(.request, n: 1, stage: "approved"), now: ramadanDay),
    Spec(name: "season-ramadan-approvals-no-moon", state: s(nil, pending: 3, since: nil, risk: 2, kind: "money"), now: ramadanDay),
    Spec(name: "season-ramadan-emergency-no-moon", state: s(.emergency, n: 3, since: nil), now: ramadanDay),
    Spec(name: "tinted-approvals-critical-refund", state: s(nil, pending: 2, since: 7200, risk: 3, kind: "refund"), style: .accented),
    Spec(name: "tinted-emergency-on", state: s(.emergency, n: 3, since: 600), style: .accented),
    Spec(name: "tinted-training", state: s(.training, n: 4, others: 1), style: .accented),
]

@MainActor
func make(_ spec: Spec, _ surface: LiveSurface, _ english: Bool) -> AnyView {
    AnyView(makeCard(spec, surface, english).environment(\.liveRenderStyle, spec.style))
}

@MainActor
private func makeCard(_ spec: Spec, _ surface: LiveSurface, _ english: Bool) -> AnyView {
    let face = NahjLiveFace.make(state: spec.state(!english), now: spec.now, staleDate: spec.staleDate, stale: spec.stale)
    let deep = NahjPalette.deep
    switch surface {
    case .compact:
        return AnyView(HStack { NahjLiveCompactLeading(face: face); Spacer(); NahjLiveCompactTrailing(face: face) }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.layoutDirection, english ? .leftToRight : .rightToLeft))
    case .minimal:
        return AnyView(NahjLiveMinimalView(face: face).frame(maxWidth: .infinity, maxHeight: .infinity))
    case .small:
        return AnyView(NahjLiveFaceView(face: face, surface: .small, now: spec.now).frame(maxWidth: .infinity, maxHeight: .infinity).background(deep))
    case .alwaysOn:
        return AnyView(NahjLiveFaceView(face: face, surface: .alwaysOn, now: spec.now) { GalButtons(face: face) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black))
    case .stand:
        return AnyView(NahjLiveFaceView(face: face, surface: .stand, now: spec.now) { GalButtons(face: face).padding(.horizontal, 60) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(deep))
    case .expanded:
        return AnyView(NahjLiveFaceView(face: face, surface: .expanded, now: spec.now) { GalButtons(face: face) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black))
    case .lockScreen:
        return AnyView(NahjLiveFaceView(face: face, surface: .lockScreen, now: spec.now) { GalButtons(face: face) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(NahjPalette.field))
    }
}

final class GalleryTests: XCTestCase {
    @MainActor
    func testWrite() throws {
        guard let path = ProcessInfo.processInfo.environment["LIVE_GALLERY_DIR"], !path.isEmpty else { throw XCTSkip("LIVE_GALLERY_DIR") }
        let entries = specs.map { spec in LiveGalleryEntry(pattern: "nahj", state: spec.name) { surface, english in make(spec, surface, english) } }
        let n = try LiveGalleryRenderer.writeAll(entries, to: URL(fileURLWithPath: path, isDirectory: true))
        print("GALLERY PNGs: \(n)")
        XCTAssertGreaterThan(n, 0)
    }
}

import UIKit
import WidgetKit
import Combine
@preconcurrency import CoreSpotlight
import UserNotifications
import LocalAuthentication

/// Everything that lives outside the app's own screens: the widget's reading, Spotlight entries for what the person
/// has, Handoff of the section they are on, notification action buttons, and `nahj://open/<screen>` links.
/// No audio, no speech: only what the person sees on screen. Home Screen quick actions and the destinations'
/// Spotlight entries stay with the shell (ShellModel).
@MainActor
final class NahjCompanion {
    static let shared = NahjCompanion()
    static let spotlightDomain = "nahj.data"
    private var lastBriefing: NahjBriefing?
    private var activity: NSUserActivity?
    private var bag = Set<AnyCancellable>()
    private var started = false

    /// Once, when the scene connects: categories for notification buttons, and Handoff follows the section on screen.
    func start() {
        guard !started else { return }
        started = true
        NahjNotify.install()
        ShellModel.shared.$active.removeDuplicates()
            .sink { [weak self] id in self?.advertise(id) }
            .store(in: &bag)
    }

    // MARK: Live Activity (approvals waiting for this person)

    /// A new list from the Today screen: starts, refreshes or ends the Live Activity to match it.
    func updateLive(_ state: NahjLiveState?, newest: Date? = nil) {
        guard ShellModel.shared.signedIn else { NahjLive.stop(); return }
        // A Focus whose filter hides approvals (Settings ▸ Focus ▸ نهج) keeps the Lock Screen clear until it ends.
        guard NahjShared.readFocus().showApprovals else { NahjLive.stop(); return }
        NahjLive.sync(state, newest: newest)
    }

    // MARK: A new reading

    /// nil means «nothing to say from this screen» (another role's screen, no person): the reading already there is left alone.
    /// Signing out or changing account is `forget()`.
    func update(_ b: NahjBriefing?) {
        guard let b else { return }
        // A different person than the one the widget shows must never see it: replace it whole.
        var previous = lastBriefing
        previous?.updatedAt = b.updatedAt
        guard previous != b else { return }
        let approvalsChanged = lastBriefing?.approvals != b.approvals
        lastBriefing = b
        NahjShared.writeBriefing(b)
        WidgetCenter.shared.reloadAllTimelines()
        // Shortcuts and Siri learn the waiting requests as values of «راجع طلب اعتماد».
        if approvalsChanged { NahjIntentsSupport.refreshShortcutParameters() }
    }

    /// Signed out (or another account): nothing of the last person remains outside the app.
    func forget() {
        lastBriefing = nil
        NahjLive.stop()
        NahjLive.forget()
        NahjShared.clear()
        NahjWidgetLink.shared.signedOut()
        WidgetCenter.shared.reloadAllTimelines()
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.spotlightDomain]) { _ in }
        activity?.invalidate(); activity = nil
        NahjIntentsSupport.refreshShortcutParameters()
        NahjWatchLink.shared.signedOut()
    }

    // MARK: Spotlight (what the person's own screens already hold; the previous list goes first)

    func index(_ items: [NahjSpotItem]) {
        let mapped = items.prefix(60).map { i -> CSSearchableItem in
            let a = CSSearchableItemAttributeSet(contentType: .content)
            a.title = i.title; a.contentDescription = i.detail; a.keywords = i.keywords
            let it = CSSearchableItem(uniqueIdentifier: i.uid, domainIdentifier: Self.spotlightDomain, attributeSet: a)
            it.expirationDate = Date().addingTimeInterval(14 * 24 * 3600)
            return it
        }
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.spotlightDomain]) { _ in
            if !mapped.isEmpty { CSSearchableIndex.default().indexSearchableItems(mapped) { _ in } }
        }
    }

    // MARK: Handoff (the section only: never a record, so nothing private rides along)

    static var activityType: String { NahjHandoff.activityType }

    private func advertise(_ id: String?) {
        let shell = ShellModel.shared
        guard let id, shell.signedIn, let item = shell.destinations.first(where: { $0.id == id }) else {
            activity?.invalidate(); activity = nil
            return
        }
        let a = NSUserActivity(activityType: Self.activityType)
        a.title = item.label
        a.userInfo = ["id": id]
        a.requiredUserInfoKeys = ["id"]
        a.isEligibleForHandoff = true
        a.isEligibleForSearch = false
        a.isEligibleForPublicIndexing = false
        a.webpageURL = NahjHandoff.webURL(for: id, base: NahjConfig.baseURL)
        a.becomeCurrent()
        activity?.invalidate()
        activity = a
    }

    // MARK: Entering from outside

    /// `nahj://open/<id>` (widgets): opens a destination once the person is signed in. Unknown ids are ignored.
    func handle(url: URL) -> Bool {
        guard url.scheme == NahjLink.scheme else { return false }
        if NahjLink.isReview(url) { reviewAfterOwnerCheck(NahjLink.reviewTarget(url)); return true }
        guard let id = NahjLink.destination(from: url) else { return true }
        // «افتح» on the approvals widget: the request's own sheet (never a decision from outside the app).
        if let approval = NahjApprovalLink.approvalID(fromDestination: id) { review(approval: approval) } else { open(id) }
        return true
    }

    /// «راجِع الآن» on the Live Activity: Face ID, Touch ID or the passcode first, then the request's sheet. A device with
    /// no passcode has nothing to ask, so it opens; a cancelled check opens nothing. Nothing is decided here.
    private func reviewAfterOwnerCheck(_ id: String?) {
        let target = id ?? NahjIntentsSupport.briefing()?.approvals.first?.id
        let proceed: @MainActor () -> Void = { [weak self] in
            if let target { self?.review(approval: target) } else { self?.open(section: .today) }
        }
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { proceed(); return }
        let reason = ShellLang.english ? "Confirm it is you to review the request." : "أكّد هويتك لمراجعة الطلب."
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            guard ok else { return }
            Task { @MainActor in proceed() }
        }
    }

    /// Siri, Shortcuts and the approvals widget: the approval sheet of one request, on «اليوم». Deciding happens there.
    func review(approval id: String) {
        guard let target = NahjSpot.target(forUID: NahjSpot.prefix + "approval:" + id) else { open(NahjSection.today.rawValue); return }
        go(target)
    }

    /// Siri and Shortcuts: a section, if the signed-in person's dock has it (else «اليوم»).
    func open(section: NahjSection) {
        let shell = ShellModel.shared
        shell.whenSignedIn { if let id = section.resolved(among: shell.destinations.map(\.id)) { shell.open(id) } }
    }

    /// A Handoff continuation or a Spotlight result of this file's own. Anything else is left to the shell.
    func handle(activity: NSUserActivity) -> Bool {
        if activity.activityType == Self.activityType {
            if let id = activity.userInfo?["id"] as? String { open(id) }
            return true
        }
        // A Universal Link (https://nahj-os.web.app/app…, /#approval=<id>): the same doors as the widget and Siri.
        if activity.activityType == NSUserActivityTypeBrowsingWeb {
            guard let target = NahjWebLink.target(for: activity.webpageURL) else { return false }
            switch target {
            case .approval(let id): review(approval: id)
            case .section(let section): open(section: section)
            case .workspace: break   // the app is open on the signed-in workspace already
            }
            return true
        }
        if activity.activityType == CSSearchableItemActionType,
           let uid = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String, let target = NahjSpot.target(forUID: uid) {
            go(target)
            return true
        }
        return false
    }

    private func open(_ id: String) {
        let shell = ShellModel.shared
        shell.whenSignedIn { if let ok = NahjLink.allowed(id, among: shell.destinations.map(\.id)) { shell.open(ok) } }
    }

    private func go(_ target: NahjSpotTarget) {
        let shell = ShellModel.shared
        shell.whenSignedIn {
            guard let ok = NahjLink.allowed(target.destination, among: shell.destinations.map(\.id)) else { return }
            shell.open(ok)
            NahjCompanion.afterOpen(target)
        }
    }
}

// MARK: Notification buttons

extension NahjNotify {
    /// Registers the categories once. A button only shows when the server's push names its category; older pushes are unchanged.
    @MainActor static func install() {
        let arabic = Locale.preferredLanguages.first?.hasPrefix("ar") ?? true
        let set = Set(categories(arabic: arabic).map { c in
            // No `.hiddenPreviewsShowTitle`: while locked, iOS shows only the app name and this generic line.
            UNNotificationCategory(identifier: c.id,
                                   actions: c.actions.map { UNNotificationAction(identifier: $0.id, title: $0.title, options: [.foreground]) },
                                   intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: c.lockedPlaceholder, options: [])
        })
        UNUserNotificationCenter.current().setNotificationCategories(set)
    }
}

// MARK: What a Spotlight result opens beyond the destination

extension NahjCompanion {
    /// An approval request is presented by the Today screen, as if the page had opened it.
    static func afterOpen(_ target: NahjSpotTarget) {
        if let id = target.approval { NahjNative.shared.requestApproval(id) }
    }
}

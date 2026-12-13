# NAHJ on Apple Watch (phase 8, level ب)

Faces, a Smart Stack card and one simple screen. The watch decides nothing: approving, rejecting, stopping and resuming
all open on the iPhone. No sign-in on the watch and no network: it only shows the last reading the iPhone sent.

## What each role sees

| Role (server) | On the wrist |
|---|---|
| admin, owner, manager | «بانتظارك: N» (requests they may decide, never ones they raised), the emergency stop when on (with how many skills it stopped), «مهام مصعّدة: N», and up to 8 rows of kind + risk colour + age («و N غيرها على الآيفون» beyond that) |
| operator | «مهمتي: 60%» (the case behind their own latest request) and that request's stage: بانتظار القرار / اعتُمد / لم يُعتمد |
| viewer, partner, anything else, demo mode | nothing («لا شيء ينتظرك») |

States: first run (open NAHJ on the iPhone), signed out, old reading (after 3 hours: «قراءة قديمة» with the last update time,
never the old count), nothing for you, and the role's own reading.

## Data flow

`NahjTodayScreen` (a fresh server answer only) and `NahjLiveController.fetchMoments` feed `ios/App/App/NahjWatchLink.swift`,
which keeps a reduced reading (kind from the closed list, risk level, time asked, status, mine, may-decide; progress only for
the person's own cases; the moment counts) and builds a `WatchSnapshot` through `Shared/NahjWrist.swift`. The shared kit
(`apple/WatchKit`, byte-identical with schedule-kw) carries it by application context and spends a complication transfer
only when the face would change. Sign-out sends «signed out», and the watch forgets the reading.

## Haptics

Two calls («نداء»), deciders only, from a reading at most 15 minutes old, through the kit's one function:

- the emergency stop goes on: once per stop (named by its start time);
- escalated tasks rise within the same day: once per new count.

At most one tap per reading. Quiet hours: the kit's 22:00 to 07:00 (`NahjWristHaptics.quietHours`, waits on the owner, §9.6).
Employees get no tap.

## Never on the wrist

Amounts, names, who asked, the action's wording, case titles, contacts, addresses, phone numbers, grades or ranks, message
text. `NativeTests` scans every watch file, the kit and the sender for this.

## Not done here

- Subscription reminders for the owner (trial ending, grace period): the phone app holds no billing data.
- A silent push to refresh the watch: it updates when the iPhone app reads «اليوم» or the live moments.
- Not built: no Xcode/Swift where this was written. It needs an Xcode build and a run on an Apple Watch.

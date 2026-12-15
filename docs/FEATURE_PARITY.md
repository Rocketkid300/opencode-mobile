# Feature Parity Matrix — iOS 15 Backport

Status: findings verified (source-level). Column "iOS 15 result" states what a
user on iOS 15.0 gets once the corresponding audit item is implemented.

Legend: full = behavior preserved; degraded = visible simplification; gated =
feature off below an OS version, app otherwise unchanged; blocked = needs
manual port work before parity.

| Feature (subsystem) | Depends on | iOS 15 result | Evidence |
|---|---|---|---|
| Sessions, prompts, transcript streaming (Session/Server) | URLSession, Clock/Duration | blocked → full after Clock shim | NetworkRetry/SessionFeature clock usage |
| Event stream, retries, watchdog | `any Clock<Duration>` | blocked → full | OpenCodeClient+Events:439, SessionFeature+Refresh:131 |
| Connection doctor / network path | NWPathMonitor, NWConnection | full (iOS 12+/13+ APIs) | ConnectionDoctor.swift, NetworkPath.swift |
| Markdown transcript rendering | SwiftUI text, SwiftMath | full (SwiftMath floor iOS 11) | MathRendering.swift:1 |
| Mermaid diagrams (RuneKit) | RuneKit (local vendor) | full pending RuneKit's own floor check | NativeMermaidCard.swift |
| Voice calls (WebRTC live) | WebRTC 154.0.0 | full (WebRTC floor iOS 10) | LiveRTC.swift:6 |
| Dictation / speech | SFSpeechRecognizer | full (iOS 10+) | Composer dictation clients |
| Haptics | CoreHaptics | full (iOS 13+) | VoiceHapticEngine.swift:37 |
| Notifications + Notification Service (encrypted) | Keychain, App Groups | full (iOS 13+/15+) | OpenCodeNotifications target |
| Share extension | App Group, UIKit | full (keyboards/materials) | OpenCodeShare target |
| Widgets | WidgetKit | full (iOS 14+) | OpenCodeWidgets target |
| Live Activities (voice) | ActivityKit | gated (iOS 16.1+) — hidden on iOS 15 | VoiceLiveActivityClient.swift |
| Liquid Glass UI | iOS 26 APIs | degraded → Materials | CompatGlass shim; 25 files |
| Custom motion/animation flourishes (TextRenderer effects, keyframe transitions) | iOS 16/17 | degraded until per-file rewrites; otherwise plain rendering | 4 renderers + 3 animator sites |
| Sheets with detents | 16 (UIKit detents 15) | full via shim | CompatPresentation |
| Push navigation | NavigationStack 16 | full via shim (NavigationView bridge) | CompatNavigation |
| Photo/video attach | PhotosPicker/Transferable 16 | degraded → PHPicker bridge | Composer image import |
| Share out | ShareLink 16 | degraded → UIActivityViewController bridge | 6 sites |
| Siri/App Intents/Spotlight (System/) | App Intents iOS 16 | gated on iOS 15 (SiriKit legacy not ported); Spotlight links preserved | OpenCode/System/Intents |
| Diagnostics & tuning panels | Observation/Synchronization | blocked → full after Observation/concurrency shims | Tuning/Diagnostics subsystems |
| Browser experiment | WKWebView isInspectable 16 | full, inspectability debug-gated | BrowserWebViews.swift:160 |

## Extensions policy

No extension is dropped. All four targets (app, share, notifications,
widgets) keep building for iOS 15; each newer capability inside them is
availability-gated at its call site, per the audit's C rows.

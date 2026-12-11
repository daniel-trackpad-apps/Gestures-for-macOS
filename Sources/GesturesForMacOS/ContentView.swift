import SwiftUI

/// The main window: apps in a sidebar, and the selected app's gestures beside it.
struct ContentView: View {
    let model: AppModel
    @State private var selected: String = globalAppID
    @State private var showAddApp = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            AppsSidebar(model: model, selected: $selected, add: { showAddApp = true })
                .frame(width: 220)
            Divider().ignoresSafeArea()
            VStack(spacing: 0) {
                Color.clear.frame(height: 30)   // title bar area, also used to drag the window

                if let notice = model.notice {
                    NoticeBanner(text: notice, link: model.noticeLink, close: { model.hideNotice() })
                        .padding(.horizontal, 28)
                        .padding(.bottom, 12)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }

                if let issue = model.store.loadIssue {
                    LoadIssueBanner(issue: issue, close: { model.store.dismissLoadIssue() })
                        .padding(.horizontal, 28)
                        .padding(.bottom, 12)
                }
                if let issue = model.customStore.loadIssue {
                    LoadIssueBanner(issue: issue, close: { model.customStore.dismissLoadIssue() })
                        .padding(.horizontal, 28)
                        .padding(.bottom, 12)
                }

                if !model.accessibilityOK || !model.inputMonitoringOK {
                    PermissionsBanner(model: model)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 12)
                } else if model.shouldOfferOpenAtLogin {
                    OpenAtLoginOffer(model: model)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 12)
                        .transition(.opacity)
                }

                if model.store.app(selected) != nil {
                    AppDetailView(model: model, bundleID: selected, removed: { selected = globalAppID })
                        .id(selected)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.current.windowBg)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.notice)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.shouldOfferOpenAtLogin)
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, Lang.direction)
        .themed()
        .frame(minWidth: 720, minHeight: 600)
        .onChange(of: model.addAppRequest) { _, _ in showAddApp = true }
        .sheet(isPresented: $showAddApp) {
            AddAppSheet(model: model) { selected = $0 }
                .environment(\.layoutDirection, Lang.direction)
                .themed()
        }
    }
}

/// Bottom of the sidebar: is the app listening, with a switch to pause it, and what the last gesture did.
struct ListeningRow: View {
    let model: AppModel

    private enum Fix { case none, restart, inputMonitoring }

    private var state: (text: String, color: Color, note: String?, fix: Fix) {
        if model.paused { return (L("Paused", "המחוות מושהות"), .secondary, nil, .none) }
        switch (model.listening, model.trackpadOK) {
        case (true, true):
            return (L("Gestures on", "המחוות פעילות"), Theme.current.success, nil, .none)
        case (false, true):
            // The trackpad works: only two-finger gestures are missing
            return (L("Gestures on", "המחוות פעילות"), Theme.current.success,
                    model.inputMonitoringOK
                        ? L("Two-finger swipes start working after a restart.", "החלקות בשתי אצבעות יתחילו לפעול אחרי הפעלה מחדש.")
                        : L("Two-finger gestures need Input Monitoring.", "מחוות של שתי אצבעות דורשות ניטור קלט."),
                    model.inputMonitoringOK ? .restart : .inputMonitoring)
        case (true, false):
            return (L("Gestures on", "המחוות פעילות"), Theme.current.accent,
                    L("Trackpad not found. Three- and four-finger gestures won't work.",
                      "משטח המגע לא נמצא. מחוות של שלוש וארבע אצבעות לא יעבדו."), .none)
        case (false, false):
            return (L("Gestures aren't working", "המחוות לא פועלות"), Theme.current.accent, nil, .restart)
        }
    }

    var body: some View {
        let s = state
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if s.color != .clear {
                    Circle().fill(s.color).frame(width: 8, height: 8)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.text).font(.callout.weight(.medium))
                    if let note = s.note {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    switch s.fix {
                    case .none: EmptyView()
                    case .restart:
                        Button(L("Restart the app", "הפעל מחדש")) { model.relaunch() }
                            .buttonStyle(.link)
                            .font(.caption)
                    case .inputMonitoring:
                        Button(L("Open Input Monitoring", "פתיחת ניטור קלט")) { model.openSettings(.input) }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
                Spacer(minLength: 4)
                Toggle(L("Gestures on", "המחוות פעילות"), isOn: Binding(get: { !model.paused }, set: { model.setPaused(!$0) }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }

            // What the last gesture did (or why it did nothing), visible without hovering
            if !model.paused {
                Label {
                    Text(model.lastGesture)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "hand.point.up.left")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L("Last gesture: \(model.lastGesture)", "מחווה אחרונה: \(model.lastGesture)"))
            }
        }
        // Not combined: the switch and the fix buttons must stay separate for VoiceOver
        .accessibilityElement(children: .contain)
    }
}

/// A short message at the top of the window that goes away by itself (e.g. "Updated to version 2.5")
struct NoticeBanner: View {
    let text: String
    let link: AppModel.NoticeLink?
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.current.accent)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let link {
                Button(link.title) { NSWorkspace.shared.open(link.url) }
                    .buttonStyle(.warm)
            }
            CloseBannerButton(action: close)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Saved gestures that could not be read: says so, and shows where a copy was kept
struct LoadIssueBanner: View {
    let issue: SettingsLoadIssue
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.current.accent)
            Text(issue.message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let backup = issue.backup {
                Button(L("Show in Finder", "הצג ב-Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([backup])
                }
                .buttonStyle(.warm)
            }
            CloseBannerButton(action: close)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Asked once: open the app at login, so gestures keep working after the Mac restarts
struct OpenAtLoginOffer: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "power")
                .foregroundStyle(Theme.current.accent)
            Text(L("Open Gestures automatically when you log in?", "לפתוח את מחוות macOS אוטומטית בכל כניסה למחשב?"))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(L("Not Now", "לא עכשיו")) { model.answerOpenAtLoginOffer(false) }
                .buttonStyle(.warm)
            Button(L("Turn On", "הפעל")) { model.answerOpenAtLoginOffer(true) }
                .buttonStyle(.warmProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct CloseBannerButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Close", "סגור"))
        .accessibilityLabel(L("Close", "סגור"))
    }
}

struct PermissionsBanner: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L("Permissions needed", "צריך להפעיל הרשאות"), systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(Theme.current.accent)
            Text(L("To detect gestures and run actions, the app needs to be approved in System Settings. After approving, come back here and everything updates by itself.", "כדי שהמחוות יזוהו והפעולות יבוצעו צריך לאשר את האפליקציה בהגדרות המערכת. אחרי האישור חוזרים לכאן והכול מתעדכן לבד."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if !model.inputMonitoringOK {
                    Button(L("Open Input Monitoring", "פתיחת ניטור קלט")) { model.openSettings(.input) }.buttonStyle(.warm)
                }
                if !model.accessibilityOK {
                    Button(L("Open Accessibility", "פתיחת נגישות")) { model.openSettings(.accessibility) }.buttonStyle(.warm)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

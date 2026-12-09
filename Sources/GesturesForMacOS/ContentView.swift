import SwiftUI

/// The main window: apps in a sidebar, and the selected app's gestures beside it.
struct ContentView: View {
    let model: AppModel
    @State private var selected: String = globalAppID
    @State private var showAddApp = false

    var body: some View {
        HStack(spacing: 0) {
            AppsSidebar(model: model, selected: $selected, add: { showAddApp = true })
                .frame(width: 220)
            Divider().ignoresSafeArea()
            VStack(spacing: 0) {
                Color.clear.frame(height: 30)   // title bar area, also used to drag the window

                if !model.accessibilityOK || !model.inputMonitoringOK {
                    PermissionsBanner(model: model)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 12)
                }

                if model.store.app(selected) != nil {
                    AppDetailView(model: model, bundleID: selected, removed: { selected = globalAppID })
                        .id(selected)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.current.windowBg)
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

/// Bottom of the sidebar: is the app listening, with a switch to pause it.
struct ListeningRow: View {
    let model: AppModel

    private var state: (text: String, color: Color) {
        if model.paused { return (L("Paused", "המחוות מושהות"), .secondary) }
        if model.listening { return (L("Gestures on", "המחוות פעילות"), .clear) }
        return (L("Gestures aren't working", "המחוות לא פועלות"), Theme.current.accent)
    }

    var body: some View {
        HStack(spacing: 8) {
            if state.color != .clear {
                Circle().fill(state.color).frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(state.text).font(.callout.weight(.medium))
                if !model.listening && !model.paused {
                    Button(L("Restart the app", "הפעל מחדש")) { model.relaunch() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
            Spacer(minLength: 4)
            Toggle(L("Gestures on", "המחוות פעילות"), isOn: Binding(get: { !model.paused }, set: { model.setPaused(!$0) }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .help(model.lastGesture)
        .accessibilityElement(children: .combine)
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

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
                HStack {
                    Spacer()
                    ListeningPill(model: model)
                }
                .padding(.horizontal, 18)
                .frame(height: 38)

                if !model.accessibilityOK || !model.inputMonitoringOK {
                    PermissionsBanner(model: model)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 12)
                }

                if model.store.app(selected) != nil {
                    AppDetailView(model: model, bundleID: selected, removed: { selected = globalAppID })
                        .id(selected)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, Lang.direction)
        .frame(minWidth: 720, minHeight: 560)
        .onChange(of: model.addAppRequest) { _, _ in showAddApp = true }
        .sheet(isPresented: $showAddApp) {
            AddAppSheet(model: model) { selected = $0 }
                .environment(\.layoutDirection, Lang.direction)
        }
    }
}

/// A small capsule at the top of the window: is the app listening? Clicking it pauses or resumes.
struct ListeningPill: View {
    let model: AppModel
    @State private var hovering = false

    private var state: (text: String, color: Color) {
        if model.paused { return (L("Paused", "מושהה"), .secondary) }
        if model.listening { return (L("Listening", "מאזין"), .green) }
        return (L("Not listening", "לא מאזין"), .orange)
    }

    private var help: String {
        if model.paused { return L("Gestures are paused. Click to resume.", "המחוות מושהות. לחץ כדי להפעיל.") }
        if model.listening {
            return L("Gestures detected since launch: \(model.detectedCount). Click to pause.",
                     "זוהו \(model.detectedCount) מחוות מאז ההפעלה. לחץ כדי להשהות.")
        }
        return L("Input Monitoring permission may be missing, or the app needs a restart. Click to restart.",
                 "כנראה חסר אישור ניטור קלט, או שצריך להפעיל מחדש. לחץ כדי להפעיל מחדש.")
    }

    var body: some View {
        Button {
            if !model.listening && !model.paused { model.relaunch() } else { model.setPaused(!model.paused) }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(state.color).frame(width: 7, height: 7)
                Text(state.text).font(.callout.weight(.medium))
                if !model.listening && !model.paused {
                    Image(systemName: "arrow.clockwise").font(.caption.weight(.semibold))
                }
            }
            .foregroundStyle(model.paused ? AnyShapeStyle(.secondary) : AnyShapeStyle(state.color))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(state.color.opacity(hovering ? 0.22 : 0.13), in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(state.text)
        .accessibilityHint(help)
    }
}

struct PermissionsBanner: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L("Permissions needed", "צריך להפעיל הרשאות"), systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(L("To detect gestures and run actions, the app needs to be approved in System Settings. After approving, come back here and everything updates by itself.", "כדי שהמחוות יזוהו והפעולות יבוצעו צריך לאשר את האפליקציה בהגדרות המערכת. אחרי האישור חוזרים לכאן והכול מתעדכן לבד."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if !model.inputMonitoringOK {
                    Button(L("Open Input Monitoring", "פתיחת ניטור קלט")) { model.openSettings(.input) }
                }
                if !model.accessibilityOK {
                    Button(L("Open Accessibility", "פתיחת נגישות")) { model.openSettings(.accessibility) }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 14)
    }
}

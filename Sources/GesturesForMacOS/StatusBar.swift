import SwiftUI

/// A line showing whether the app is really listening for gestures.
struct StatusBar: View {
    let model: AppModel

    private var title: String {
        if model.paused { return L("Listening is paused", "ההאזנה מושהית") }
        return model.listening ? L("Listening is active", "האזנה פעילה") : L("Listening is not active", "ההאזנה לא פעילה")
    }

    private var detail: String {
        if model.paused { return L("Turn on the switch below to start", "הדלק את המתג למטה כדי להפעיל") }
        if model.listening { return L("Gestures detected since launch: \(model.detectedCount)", "זוהו \(model.detectedCount) מחוות מאז ההפעלה") }
        return L("Input Monitoring permission may be missing, or the app needs a restart after granting it", "כנראה חסר אישור ניטור קלט, או שצריך להפעיל מחדש אחרי מתן האישור")
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.listening ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(model.listening ? Color.green : Color.orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !model.listening && !model.paused {
                Button(L("Restart", "הפעל מחדש")) { model.relaunch() }
            }
        }
        .padding(12)
        .glassCard(radius: 14)
    }
}

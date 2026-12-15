import LifeWheelCore
import SwiftUI

/// Data › Automatic backups: the backups on this iPhone, newest first. Each can be restored
/// (after asking) or shared, which hands its file to another app.
struct BackupsView: View {
    @Environment(AppModel.self) private var model
    @State private var pending: BackupEntry? = nil
    @State private var showConfirm = false
    @State private var busy = false
    /// Called once a backup has been restored (the Data screen closes).
    var onRestored: () -> Void = {}

    var body: some View {
        List {
            Section {
                if model.backups.isEmpty {
                    Text("No backups yet. The first one is saved a few seconds after you change something.")
                        .font(Typo.body)
                        .foregroundStyle(Palette.mut)
                }
                ForEach(model.backups) { entry in
                    BackupRow(entry: entry) {
                        pending = entry
                        showConfirm = true
                    }
                    .disabled(busy)
                }
            } footer: {
                Text("A backup is saved on this iPhone as you use the app: one for each day, kept for the last \(BackupFiles.keepDays) days you used it. An extra copy is kept before an import or a restore, and if your data changed while the app was closed.\n\nThey are also in the Files app, under On My iPhone › Life Wheel › Backups. They are on this iPhone only: to keep a copy somewhere else, share one or use Export data.")
            }
        }
        .navigationTitle("Automatic backups")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if busy { ProgressView() } }
        .alert("Restore this backup?", isPresented: $showConfirm, presenting: pending) { entry in
            Button("Restore", role: .destructive) { restore(entry) }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: { entry in
            Text(confirmText(entry))
        }
        .task { await model.refreshBackups() }
    }

    private func confirmText(_ entry: BackupEntry) -> String {
        var text = "Replace everything on this iPhone with \(entry.contents ?? "this backup") from \(entry.title)? What you have now is kept as a backup of its own first."
        if entry.fromNewerApp {
            text += "\n\nThis backup was saved by a newer version of the app. Restoring it here leaves out what this version doesn't know about."
        }
        return text
    }

    private func restore(_ entry: BackupEntry) {
        busy = true
        pending = nil
        Task {
            let ok = await model.restoreBackup(entry)
            busy = false
            if ok { onRestored() }
        }
    }
}

private struct BackupRow: View {
    let entry: BackupEntry
    let onRestore: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(Typo.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            if entry.isReadable {
                Button("Restore", action: onRestore)
                    .font(Typo.body.weight(.medium))
                    .buttonStyle(.borderless)
                    .frame(minHeight: Metrics.minTouch)
                    .accessibilityLabel("Restore the backup from \(entry.title)")
                    .accessibilityHint("Asks first")
            }
            ShareLink(item: entry.url) {
                Image(systemName: "square.and.arrow.up")
                    .frame(minWidth: Metrics.minTouch, minHeight: Metrics.minTouch)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Share the backup from \(entry.title)")
        }
    }

    /// "16 areas and 5 check-ins · Before an import"
    private var detail: String {
        var parts: [String] = []
        if let contents = entry.contents {
            parts.append(contents)
        } else {
            parts.append("This version of the app can't read it")
        }
        if let moment = entry.name.moment { parts.append(moment.title) }
        if entry.isReadable && entry.fromNewerApp { parts.append("Saved by a newer version of the app") }
        return parts.joined(separator: " · ")
    }
}

#Preview {
    NavigationStack { BackupsView() }.environment(AppModel.preview())
}

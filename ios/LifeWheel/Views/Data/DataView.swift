import CloudKit
import LifeWheelCore
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

/// Data (spec section 4, "Data"): where the data lives, iCloud sync, export, import, erase, version.
struct DataView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppConfig.iCloudPreferenceKey) private var iCloudSync = true

    @State private var exportDocument: ExportDocument? = nil
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: ExportFile? = nil
    @State private var showImportConfirm = false
    @State private var importError: String? = nil
    @State private var showImportError = false
    @State private var eraseConfirmation = ""
    @State private var busy = false
    /// Whether an iCloud account is signed in (nil until checked; only checked in iCloud builds).
    @State private var iCloudAccount: Bool? = nil

    var body: some View {
        NavigationStack {
            Form {
                ColoursSection()

                Section {
                    Text(storageSentence)
                        .font(Typo.body)
                        .foregroundStyle(Palette.ink)
                }

                // Only builds made with iCloud (Config: ICLOUD_SYNC = YES) offer the switch; a switch that
                // can't be turned on is not shown at all.
                if AppConfig.iCloudBuild {
                    Section {
                        Toggle("iCloud sync", isOn: iCloudBinding)
                    } footer: {
                        Text(iCloudFooter)
                    }
                }

                if model.backend.storage != .demo {
                    Section {
                        NavigationLink {
                            BackupsView(onRestored: { dismiss() })
                        } label: {
                            LabeledContent("Automatic backups", value: model.backups.first?.title ?? "None yet")
                        }
                    } footer: {
                        Text("Saved on this iPhone as you use the app, and kept for the last \(BackupFiles.keepDays) days you used it.")
                    }
                }

                Section {
                    Button("Export data") { startExport() }
                        .disabled(busy)
                    Button("Import data") { showImporter = true }
                        .disabled(busy)
                } header: {
                    Text("Export and import")
                } footer: {
                    Text(lastExportText + " Import replaces everything on this device with the file's contents.")
                }

                Section {
                    TextField("Type ERASE to confirm", text: $eraseConfirmation)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button("Erase all data", role: .destructive) { erase() }
                        .disabled(eraseConfirmation != "ERASE" || busy)
                } header: {
                    Text("Erase")
                } footer: {
                    Text(eraseFooter)
                }

                Section {
                    LabeledContent("Version", value: AppConfig.appVersion)
                }
            }
            .navigationTitle("Data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(
                isPresented: $showExporter,
                document: exportDocument,
                contentType: .json,
                defaultFilename: exportFileBaseName
            ) { result in
                switch result {
                case .success:
                    model.exportFinished()
                case let .failure(error):
                    if !isCancellation(error) { model.showToast("Could not export. Try again.") }
                }
                exportDocument = nil
            }
            .alert("Import data", isPresented: $showImportConfirm, presenting: pendingImport) { file in
                Button("Replace", role: .destructive) { runImport(file) }
                Button("Cancel", role: .cancel) { pendingImport = nil }
            } message: { file in
                Text(confirmText(file))
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            readImport(result)
        }
        .alert("Can't import this file", isPresented: $showImportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .task { await model.refreshBackups() }
        .task {
            guard AppConfig.iCloudBuild else { return }
            let status = try? await CKContainer(identifier: LocalStore.cloudKitContainerId).accountStatus()
            iCloudAccount = status == .available
        }
    }

    // MARK: Texts

    private var storageSentence: String {
        switch model.backend.storage {
        case .demo:
            return "Demo mode: sample data kept in memory only. Nothing is saved, and it resets when the app restarts."
        case .device:
            return "Stored on this iPhone only. Export a file now and then to keep a copy somewhere else."
        case .iCloud:
            if iCloudAccount == false {
                return "Stored on this iPhone. It will sync with iCloud once you sign in to iCloud."
            }
            return "Stored on this iPhone and synced with iCloud."
        }
    }

    private var eraseFooter: String {
        let place = model.backend.storage == .iCloud ? "this device and from iCloud" : "this device"
        let backups = model.backend.storage == .demo ? "" : ", and the automatic backups of them"
        return "Deletes all your areas and check-ins from " + place + backups + ". This cannot be undone."
    }

    private var iCloudBinding: Binding<Bool> {
        Binding(
            get: { AppConfig.iCloudBuild && iCloudSync },
            set: { iCloudSync = $0 }
        )
    }

    private var iCloudFooter: String {
        guard AppConfig.iCloudBuild else {
            return "iCloud sync is not set up in this build of the app."
        }
        let activeNow = model.backend.storage == .iCloud
        if model.backend.storage != .demo && iCloudSync != activeNow {
            return "Takes effect the next time you open the app."
        }
        if iCloudSync && iCloudAccount == false {
            return "Sign in to iCloud in Settings to sync."
        }
        return "Keeps your data in sync between your own Apple devices, through your private iCloud. Takes effect on next launch."
    }

    private var lastExportText: String {
        guard let date = model.lastExportAt else { return "Not exported yet." }
        return "Last export: " + date.formatted(date: .abbreviated, time: .shortened) + "."
    }

    /// "life-wheel-YYYY-MM-DD" (the system adds ".json" from the content type).
    private var exportFileBaseName: String {
        let name = ExportCodec.fileName()
        return name.hasSuffix(".json") ? String(name.dropLast(5)) : name
    }

    /// "Replace everything on this device with N areas and M check-ins from <exportedAt>?"
    private func confirmText(_ file: ExportFile) -> String {
        let areas = file.areas.count == 1 ? "1 area" : "\(file.areas.count) areas"
        let checkIns = file.checkIns.count == 1 ? "1 check-in" : "\(file.checkIns.count) check-ins"
        let when = ExportCodec.date(fromTimestamp: file.exportedAt)?.formatted(date: .abbreviated, time: .shortened)
            ?? file.exportedAt
        let kept = model.keepsBackups ? " What you have now is kept as a backup first." : ""
        return "Replace everything on this device with \(areas) and \(checkIns) from \(when)?" + kept
    }

    // MARK: Actions

    private func startExport() {
        busy = true
        Task {
            if let data = await model.exportData() {
                exportDocument = ExportDocument(data: data)
                showExporter = true
            }
            busy = false
        }
    }

    private func readImport(_ result: Result<URL, Error>) {
        let url: URL
        switch result {
        case let .success(u):
            url = u
        case let .failure(error):
            if !isCancellation(error) { showError("Could not open that file.") }
            return
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            showError("Could not open that file.")
            return
        }
        do {
            pendingImport = try ExportCodec.decode(data)
            showImportConfirm = true
        } catch let error as ImportError {
            showError(error.message)
        } catch {
            showError(ImportError.notExport.message)
        }
    }

    private func runImport(_ file: ExportFile) {
        busy = true
        pendingImport = nil
        Task {
            let ok = await model.importData(file)
            busy = false
            if ok { dismiss() }
        }
    }

    private func erase() {
        guard eraseConfirmation == "ERASE" else { return }
        busy = true
        Task {
            let ok = await model.eraseAll()
            busy = false
            if ok {
                eraseConfirmation = ""
                dismiss()
            }
        }
    }

    private func showError(_ message: String) {
        importError = message
        showImportError = true
    }

    private func isCancellation(_ error: Error) -> Bool {
        if let cocoa = error as? CocoaError, cocoa.code == .userCancelled { return true }
        return error is CancellationError
    }
}

/// The export file for `fileExporter`.
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Data › Colours: a row that shows the four colours and opens `ColoursView`.
private struct ColoursSection: View {
    var body: some View {
        Section {
            NavigationLink {
                ColoursView()
            } label: {
                HStack(spacing: 12) {
                    Text("Colours")
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach([Palette.acc, Palette.accSoft, Palette.fine, Palette.pet].indices, id: \.self) { i in
                            Circle()
                                .fill([Palette.acc, Palette.accSoft, Palette.fine, Palette.pet][i])
                                .frame(width: 14, height: 14)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
        }
    }
}

#Preview {
    DataView().environment(AppModel.preview())
}

import SwiftUI

/// Account (spec section 4): email and provider, change password (email accounts),
/// sign out, delete account (confirm by typing DELETE).
struct AccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var passwordMessage: String?
    @State private var changingPassword = false
    @State private var deleteConfirmation = ""
    @State private var deleting = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Signed in") {
                    LabeledContent("Email", value: model.currentUser?.email ?? "–")
                    LabeledContent("Signed in with", value: providerName)
                }

                if model.backend.isDemo {
                    Section {
                        Text("Demo mode: sample data on this device only. Nothing is saved, and it resets when the app restarts.")
                            .font(Typo.small)
                            .foregroundStyle(Palette.mut)
                    }
                }

                if model.currentUser?.provider == "email" {
                    Section {
                        SecureField("New password", text: $newPassword)
                            .textContentType(.newPassword)
                        SecureField("Repeat new password", text: $confirmPassword)
                            .textContentType(.newPassword)
                        Button("Change password") { changePassword() }
                            .disabled(newPassword.count < 6 || newPassword != confirmPassword || changingPassword)
                        if let passwordMessage {
                            Text(passwordMessage).font(Typo.small).foregroundStyle(Palette.acc)
                        }
                    } header: {
                        Text("Change password")
                    } footer: {
                        Text("At least 6 characters.")
                    }
                }

                Section {
                    Button("Sign out") {
                        Task {
                            await model.signOut()
                        }
                    }
                }

                Section {
                    TextField("Type DELETE to confirm", text: $deleteConfirmation)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button("Delete account", role: .destructive) {
                        deleting = true
                        Task {
                            _ = await model.deleteAccount()
                            deleting = false
                        }
                    }
                    .disabled(deleteConfirmation != "DELETE" || deleting)
                } header: {
                    Text("Delete account")
                } footer: {
                    Text("Permanently deletes your account and all your areas and check-ins. This cannot be undone.")
                }
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var providerName: String {
        switch model.currentUser?.provider {
        case "apple"?: return "Apple"
        case "google"?: return "Google"
        case "email"?: return "Email"
        case "demo"?: return "Demo"
        case let other?: return other.capitalized
        case nil: return "–"
        }
    }

    private func changePassword() {
        changingPassword = true
        passwordMessage = nil
        Task {
            passwordMessage = await model.changePassword(newPassword)
            if passwordMessage == nil {
                newPassword = ""
                confirmPassword = ""
            }
            changingPassword = false
        }
    }
}

/// Shown after a password-reset link signs the person in: set a new password.
struct NewPasswordSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("New password", text: $password)
                        .textContentType(.newPassword)
                    if let message {
                        Text(message).font(Typo.small).foregroundStyle(Palette.acc)
                    }
                } footer: {
                    Text("At least 6 characters.")
                }
                Button("Save new password") {
                    busy = true
                    Task {
                        message = await model.changePassword(password)
                        busy = false
                        if message == nil { dismiss() }
                    }
                }
                .disabled(password.count < 6 || busy)
            }
            .navigationTitle("Set a new password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") { dismiss() }
                }
            }
        }
    }
}

#Preview {
    AccountSheet().environment(AppModel.preview())
}

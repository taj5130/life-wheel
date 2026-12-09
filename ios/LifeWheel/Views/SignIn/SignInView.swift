import AuthenticationServices
import SwiftUI

/// Sign in (spec section 4): Apple, Google, or email with a one-time code or a password.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    private enum Step { case start, code, password }

    @State private var step: Step = .start
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var errorText: String?
    @State private var infoText: String?
    @State private var busy = false
    @State private var resendAvailableAt = Date.distantPast
    @State private var appleNonce = ""

    private var emailLooksValid: Bool {
        let e = email.trimmingCharacters(in: .whitespaces)
        guard let at = e.firstIndex(of: "@") else { return false }
        return e[e.index(after: at)...].contains(".") && at != e.startIndex
    }

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Life Wheel")
                        .font(Typo.title)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Rate the areas of your life and see where to focus.")
                        .font(Typo.body)
                        .foregroundStyle(Palette.mut)
                }
                .padding(.top, 32)

                switch step {
                case .start: startStep
                case .code: codeStep
                case .password: passwordStep
                }

                if let errorText {
                    Text(errorText)
                        .font(Typo.small)
                        .foregroundStyle(Palette.acc)
                        .accessibilityLabel("Error: \(errorText)")
                }
                if let infoText {
                    Text(infoText)
                        .font(Typo.small)
                        .foregroundStyle(Palette.mut)
                }
                if busy {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding(20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg)
        .disabled(busy)
    }

    // MARK: Steps

    private var startStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            SignInWithAppleButton(.continue) { request in
                let nonce = AppleNonce.random()
                appleNonce = nonce
                request.requestedScopes = [.email]
                request.nonce = AppleNonce.sha256(nonce)
            } onCompletion: { result in
                handleApple(result)
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 50)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))

            Button {
                run(fallback: "Google sign-in didn't work. Try again.") {
                    try await model.backend.signInWithGoogle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "g.circle.fill").imageScale(.large)
                    Text("Continue with Google")
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .frame(minHeight: 50)

            HStack {
                Rectangle().fill(Palette.line).frame(height: 1)
                Text("or use email").font(Typo.small).foregroundStyle(Palette.mut).fixedSize()
                Rectangle().fill(Palette.line).frame(height: 1)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)

            emailField

            Button("Email me a code") {
                run(fallback: "Could not send the code. Try again.") {
                    try await model.backend.sendEmailCode(email: trimmedEmail)
                    code = ""
                    resendAvailableAt = Date().addingTimeInterval(60)
                    step = .code
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!emailLooksValid)

            Button("Use a password") {
                errorText = nil
                infoText = nil
                step = .password
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(!emailLooksValid)

            if model.backend.isDemo {
                Button("Continue in demo mode") {
                    run(fallback: "Could not start the demo.") {
                        try await model.backend.signIn(email: "demo@example.com", password: "demo")
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                Text("Demo mode: sample data on this device only, nothing is saved.")
                    .font(Typo.small)
                    .foregroundStyle(Palette.mut)
            }
        }
    }

    private var emailField: some View {
        TextField("Email", text: $email)
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.next)
            .fieldStyle()
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("We sent a 6-digit code to \(trimmedEmail). Enter it here.")
                .font(Typo.body)
                .foregroundStyle(Palette.ink)

            TextField("6-digit code", text: $code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .font(.title2.monospacedDigit())
                .fieldStyle()
                .onChange(of: code) { _, newValue in
                    let digits = String(newValue.filter(\.isNumber).prefix(6))
                    if digits != newValue { code = digits }
                }
                .accessibilityLabel("Six digit code")

            Button("Verify") {
                run(fallback: "That code is wrong or has expired.") {
                    try await model.backend.verifyEmailCode(email: trimmedEmail, code: code)
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(code.count != 6)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = Int(ceil(resendAvailableAt.timeIntervalSince(context.date)))
                Button(remaining > 0 ? "Resend code (\(remaining) s)" : "Resend code") {
                    run(fallback: "Could not send the code. Try again.") {
                        try await model.backend.sendEmailCode(email: trimmedEmail)
                        resendAvailableAt = Date().addingTimeInterval(60)
                        infoText = "We sent a new code."
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(remaining > 0)
            }

            Button("Use a different email") {
                step = .start
                code = ""
                errorText = nil
                infoText = nil
            }
            .frame(minHeight: Metrics.minTouch)
        }
    }

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            emailField
            SecureField("Password", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(signInWithPassword)
                .fieldStyle()

            Button("Sign in", action: signInWithPassword)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!emailLooksValid || password.isEmpty)

            Button("Create account") {
                run(fallback: "Could not create the account. Try again.") {
                    let result = try await model.backend.signUp(email: trimmedEmail, password: password)
                    if case .confirmEmail = result {
                        infoText = "Check your email to confirm your account, then sign in."
                    }
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(!emailLooksValid || password.count < 6)

            HStack {
                Button("Forgot password?") {
                    run(fallback: "Could not send the reset email. Try again.") {
                        model.noteResetRequested()
                        try await model.backend.sendPasswordReset(email: trimmedEmail)
                        infoText = "Check your email for a link to set a new password. Open it on this iPhone."
                    }
                }
                .disabled(!emailLooksValid)
                Spacer()
                Button("Back") {
                    step = .start
                    password = ""
                    errorText = nil
                    infoText = nil
                }
            }
            .frame(minHeight: Metrics.minTouch)
        }
    }

    // MARK: Actions

    private func signInWithPassword() {
        guard emailLooksValid, !password.isEmpty else { return }
        run(fallback: "Could not sign in. Try again.") {
            try await model.backend.signIn(email: trimmedEmail, password: password)
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case let .success(authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                errorText = "Sign in with Apple didn't return an identity. Try again."
                return
            }
            let nonce = appleNonce
            run(fallback: "Sign in with Apple didn't work. Try again.") {
                try await model.backend.signInWithApple(idToken: idToken, rawNonce: nonce)
            }
        case let .failure(error):
            if !FriendlyError.isCancellation(error) {
                errorText = "Sign in with Apple didn't work. Try again."
            }
        }
    }

    private func run(fallback: String, _ operation: @escaping @MainActor () async throws -> Void) {
        errorText = nil
        infoText = nil
        busy = true
        Task { @MainActor in
            do {
                try await operation()
            } catch {
                if !FriendlyError.isCancellation(error) {
                    errorText = FriendlyError.message(error, fallback: fallback)
                }
            }
            busy = false
        }
    }
}

extension View {
    /// A text field on the pane colour with the card radius.
    func fieldStyle() -> some View {
        padding(.horizontal, 14)
            .frame(minHeight: Metrics.minTouch + 6)
            .background(Palette.pane, in: RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.buttonRadius, style: .continuous).stroke(Palette.line))
    }
}

#Preview {
    SignInView().environment(AppModel(backend: DemoBackend()))
}

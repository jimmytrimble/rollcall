import SwiftUI

/// The ROLL.CALL wordmark (white in dark mode, ink in light mode, gold dot in
/// both — the asset catalog swaps variants automatically).
struct RollCallTitle: View {
    var height: CGFloat = 40

    var body: some View {
        Image("RollCallWordmark")
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("ROLL.CALL")
    }
}

struct AuthView: View {
    @Environment(AuthStore.self) private var auth

    @State private var isRegistering = false
    @State private var loginIdentifier = ""
    @State private var email = ""
    @State private var displayName = ""
    @State private var name = ""
    @State private var selectedInterests: Set<String> = []
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var inviteCode = ""
    @State private var showingResetSheet = false
    @State private var showPassword = false

    private var passwordTooShort: Bool { !password.isEmpty && password.count < 8 }
    private var passwordMismatch: Bool {
        isRegistering && !confirmPassword.isEmpty && confirmPassword != password
    }
    private var canSubmit: Bool {
        guard password.count >= 8 else { return false }
        if isRegistering {
            guard !email.isEmpty, !trimmedDisplayName.isEmpty,
                  confirmPassword == password else { return false }
        } else {
            guard !loginIdentifier.isEmpty else { return false }
        }
        return true
    }

    private var trimmedDisplayName: String {
        displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedInviteCode: String {
        inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()
            cornerGlows
            heroBackground

            ScrollView {
                VStack(spacing: 22) {
                    hero
                        .padding(.top, 176)
                    fields
                    if let error = auth.errorMessage {
                        Label(error, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(Theme.textPrimary)
                            .padding(10)
                            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10))
                            .multilineTextAlignment(.leading)
                    }
                    primaryButton
                    secondaryLinks
                    guestSection
                    legalFooter
                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 24)
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
        }
        .sheet(isPresented: $showingResetSheet) {
            PasswordResetSheet()
                .environment(auth)
        }
    }

    // MARK: - Hero

    /// The branded theater hero (screen, R mark, wordmark, tagline, gold arc)
    /// pinned to the top edge, blending into the dark background below.
    private var heroBackground: some View {
        VStack(spacing: 0) {
            Image("RollCallAuthHero")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .overlay(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: 0.55),
                            .init(color: Theme.background.opacity(0.6), location: 0.85),
                            .init(color: Theme.background, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                )
            Spacer()
        }
        .accessibilityLabel("ROLL.CALL — your people, your picks")
    }

    /// Soft gold/violet light spills in the bottom corners, echoing the brand art.
    private var cornerGlows: some View {
        ZStack {
            RadialGradient(colors: [Theme.violet.opacity(0.30), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 340)
            RadialGradient(colors: [Theme.gold.opacity(0.22), .clear],
                           center: .bottomLeading, startRadius: 0, endRadius: 340)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var hero: some View {
        VStack(spacing: 8) {
            Text(isRegistering ? "JOIN THE SHOW" : "WELCOME BACK")
                .font(.footnote.weight(.heavy))
                .tracking(5)
                .foregroundStyle(Theme.gold)
            Text(isRegistering ? "Create your account" : "Sign in to continue")
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Fields

    private var fields: some View {
        VStack(spacing: 12) {
            if isRegistering {
                inputRow(icon: "envelope.fill") {
                    TextField("", text: $email, prompt: fieldPrompt("Email"))
                        .textContentType(.emailAddress)
                        #if os(iOS)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                }
                inputRow(icon: "at") {
                    TextField("", text: $displayName, prompt: fieldPrompt("Display name"))
                        .textContentType(.username)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                }
                inputRow(icon: "person.fill") {
                    TextField("", text: $name, prompt: fieldPrompt("Name (optional)"))
                        .textContentType(.name)
                        #if os(iOS)
                        .textInputAutocapitalization(.words)
                        #endif
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("What do you like to watch?")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text("Pick a few — we'll suggest communities to join.")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                    SelectableChips(options: InterestOptions.all, selected: $selectedInterests)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                inputRow(icon: "person.fill") {
                    TextField("", text: $loginIdentifier,
                              prompt: fieldPrompt("Email or display name"))
                        .textContentType(.username)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                }
            }

            inputRow(icon: "lock.fill", error: passwordTooShort) {
                Group {
                    if showPassword {
                        TextField("", text: $password, prompt: fieldPrompt("Password"))
                            .textContentType(isRegistering ? .newPassword : .password)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                            .autocorrectionDisabled()
                    } else {
                        SecureField("", text: $password, prompt: fieldPrompt("Password"))
                            .textContentType(isRegistering ? .newPassword : .password)
                    }
                }
                Button { showPassword.toggle() } label: {
                    Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showPassword ? "Hide password" : "Show password")
            }
            if passwordTooShort {
                hint("Password must be at least 8 characters.")
            }

            if isRegistering {
                inputRow(icon: "lock.fill", error: passwordMismatch) {
                    SecureField("", text: $confirmPassword, prompt: fieldPrompt("Confirm password"))
                        .textContentType(.newPassword)
                }
                if passwordMismatch {
                    hint("Passwords do not match.")
                }
                inputRow(icon: "gift.fill") {
                    TextField("", text: $inviteCode, prompt: fieldPrompt("Invite code (optional)"))
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        #endif
                        .autocorrectionDisabled()
                        .onChange(of: inviteCode) { _, newValue in
                            // Codes are 6 characters — trim anything extra as they type.
                            let cleaned = String(newValue.prefix(6))
                            if cleaned != newValue { inviteCode = cleaned }
                        }
                }
                if !trimmedInviteCode.isEmpty {
                    hint("You and your friend each get a week of Premium. 🍿")
                }
            }
        }
    }

    // MARK: - Buttons

    private var primaryButton: some View {
        Button {
            Task { await submit() }
        } label: {
            HStack(spacing: 8) {
                if auth.isLoading { ProgressView().tint(.black) }
                Text(isRegistering ? "Create Account" : "Sign In")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
            .background(
                LinearGradient(colors: [Theme.gold, Theme.goldSoft],
                               startPoint: .leading, endPoint: .trailing),
                in: Capsule()
            )
            .foregroundStyle(Theme.onAccent)
            .shadow(color: Theme.gold.opacity(canSubmit ? 0.35 : 0), radius: 14, y: 5)
            .opacity(canSubmit ? 1 : 0.45)
        }
        .disabled(!canSubmit || auth.isLoading)
        .padding(.top, 4)
    }

    private var secondaryLinks: some View {
        VStack(spacing: 10) {
            Button {
                withAnimation { isRegistering.toggle(); confirmPassword = "" }
            } label: {
                Text(isRegistering
                     ? "Already have an account? Sign in"
                     : "New here? Create an account")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.gold)
            }
            if !isRegistering {
                Button("Forgot password?") { showingResetSheet = true }
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var guestSection: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Rectangle().fill(Theme.fill).frame(height: 1)
                Text("or").font(.caption).foregroundStyle(Theme.textTertiary)
                Rectangle().fill(Theme.fill).frame(height: 1)
            }

            Button {
                auth.continueAsGuest()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "person.2.fill")
                        .foregroundStyle(Theme.violet)
                    Text("Continue as Guest")
                }
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 17)
                .background(Theme.fill, in: Capsule())
                .overlay(
                    Capsule().stroke(Theme.divider, lineWidth: 1)
                )
            }
        }
        .padding(.top, 4)
    }

    private var legalFooter: some View {
        VStack(spacing: 2) {
            Text("By continuing you agree to our")
                .foregroundStyle(Theme.textTertiary)
            HStack(spacing: 4) {
                Link("Terms of Use", destination: Config.termsOfUseURL)
                Text("and").foregroundStyle(Theme.textTertiary)
                Link("Privacy Policy", destination: Config.privacyPolicyURL)
            }
            .foregroundStyle(Theme.gold)
        }
        .font(.caption2)
        .multilineTextAlignment(.center)
        .padding(.top, 10)
    }

    // MARK: - Field building blocks

    @ViewBuilder
    private func inputRow<Field: View>(
        icon: String,
        error: Bool = false,
        @ViewBuilder field: () -> Field
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(Theme.gold.opacity(0.85))
                .frame(width: 22)
            field()
                .foregroundStyle(Theme.textPrimary)
                .tint(Theme.gold)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 17)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(error ? Color.orange.opacity(0.6) : Theme.divider, lineWidth: 1)
        )
    }

    private func fieldPrompt(_ text: String) -> Text {
        Text(text).foregroundColor(Theme.textSecondary)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func submit() async {
        if isRegistering {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            await auth.register(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password,
                displayName: trimmedDisplayName,
                name: trimmedName.isEmpty ? nil : trimmedName,
                interests: selectedInterests.isEmpty ? nil : Array(selectedInterests),
                referralCode: trimmedInviteCode.isEmpty ? nil : trimmedInviteCode
            )
        } else {
            await auth.login(
                identifier: loginIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
        }
    }
}

#Preview("Sign in") {
    AuthView()
        .environment(AuthStore())
        .preferredColorScheme(.dark)
}

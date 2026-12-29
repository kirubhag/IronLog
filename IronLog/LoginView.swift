import AuthenticationServices
import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var theme: ThemeManager
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var toast: ToastCenter

    @State private var email = ""
    @State private var password = ""
    @State private var errorText: String?
    @State private var confirmingReset = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 28) {
                    brand.padding(.top, 36)
                    Spacer(minLength: 0)
                    form
                    Spacer(minLength: 0)
                    Button("Continue as Guest (Local SwiftData Only)") { auth.continueAsGuest() }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondary)
                        .frame(maxWidth: .infinity)
                        .card()
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
                .frame(minHeight: proxy.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(theme.bg.ignoresSafeArea())
        .confirmationDialog("Reset password?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset Password", role: .destructive) {
                auth.resetPassword(email: email)
                password = ""
                toast.show("Password cleared. Enter a new one to sign in.")
            }
        } message: {
            Text("Accounts are stored only on this iPhone. Your workouts are kept.")
        }
    }

    private var brand: some View {
        VStack(spacing: 6) {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(theme.onAccent)
                .frame(width: 68, height: 68)
                .background(theme.brandGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: theme.accent.opacity(0.3), radius: 16, y: 6)
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text("IronLog")
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(theme.text)
            Text("Personal Workout Logger · iOS Native")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.secondary)
        }
    }

    private var form: some View {
        VStack(spacing: 12) {
            if Self.isAppleSignInEnabled {
                appleSignIn
            }

            TextField("Email address", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .fieldStyle()
            SecureField("Password", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(signIn)
                .fieldStyle()

            if let errorText {
                Text(errorText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Button("Forgot password?") {
                    if email.contains("@") {
                        errorText = nil
                        confirmingReset = true
                    } else {
                        errorText = "Enter your email address first."
                    }
                }
                .foregroundStyle(theme.accent2)
                Spacer()
                Button {
                    Task {
                        do { try await auth.signInWithFaceID() }
                        catch let error as AuthManager.AuthError { errorText = error.localizedDescription }
                        catch { errorText = "Couldn't verify it's you. Try again." }
                    }
                } label: {
                    Label("Face ID", systemImage: "faceid")
                }
                .foregroundStyle(theme.accent)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.vertical, 2)

            Button("Sign In", action: signIn)
                .buttonStyle(PrimaryButtonStyle())

            Text("New email? We'll create an account on this iPhone.")
                .font(.system(size: 11))
                .foregroundStyle(theme.secondary)
        }
    }

    // Needs a paid Apple Developer team: add the Sign in with Apple capability, then set this to true.
    private static let isAppleSignInEnabled = false

    @ViewBuilder
    private var appleSignIn: some View {
        SignInWithAppleButton(.signIn) { request in
            request.requestedScopes = [.fullName, .email]
        } onCompletion: { result in
            attempt { try auth.handleApple(result) }
        }
        .signInWithAppleButtonStyle(theme.current.isDark ? .white : .black)
        .id(theme.current.isDark)
        .frame(height: 50)
        .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))

        HStack(spacing: 12) {
            Rectangle().fill(theme.border).frame(height: 1)
            Text("OR EMAIL")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.secondary)
                .fixedSize()
            Rectangle().fill(theme.border).frame(height: 1)
        }
    }

    private func signIn() {
        attempt { try auth.signIn(email: email, password: password) }
    }

    private func attempt(_ action: () throws -> Void) {
        do {
            errorText = nil
            try action()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

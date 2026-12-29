import AuthenticationServices
import Combine
import Foundation
import LocalAuthentication
import Security
import SwiftUI
import UIKit

/// Local sign-in gate. IronLog has no server: email accounts live in this
/// device's Keychain, and all workout data stays in SwiftData.
final class AuthManager: ObservableObject {
    enum AuthError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let text): text }
        }
    }

    @AppStorage("isSignedIn") var isSignedIn = false
    @AppStorage("displayName") private(set) var displayName = ""
    @AppStorage("accountDetail") private(set) var accountDetail = ""
    @Published private(set) var profileImage: UIImage?

    init() {
        profileImage = Self.loadAvatar()
    }

    var initials: String {
        let letters = displayName.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "IL" : String(letters).uppercased()
    }

    func continueAsGuest() { complete(name: "Guest Athlete", detail: "Guest on this iPhone") }

    /// Creates a local account the first time an email is used, then verifies it.
    func signIn(email rawEmail: String, password: String) throws {
        let email = Self.normalized(rawEmail)
        guard email.contains("@"), email.contains(".") else { throw AuthError.message("Enter a valid email address.") }
        guard password.count >= 6 else { throw AuthError.message("Password must be at least 6 characters.") }

        if let saved = Keychain.password(for: email) {
            guard saved == password else { throw AuthError.message("Incorrect password.") }
        } else if !Keychain.save(password, for: email) {
            throw AuthError.message("Couldn't save the account to the Keychain.")
        }
        let name = email.prefix { $0 != "@" }
            .split(whereSeparator: { ".-_+".contains($0) })
            .map(\.capitalized).joined(separator: " ")
        complete(name: name, detail: email)
    }

    func resetPassword(email: String) { Keychain.delete(Self.normalized(email)) }

    func updateDisplayName(_ name: String) throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw AuthError.message("Enter your name.") }
        displayName = trimmedName
    }

    func updateProfileImage(_ image: UIImage?) {
        if let image {
            let resized = Self.downscale(image, maxSide: 512)
            if let data = resized.jpegData(compressionQuality: 0.85), let url = Self.avatarURL {
                try? data.write(to: url, options: .atomic)
            }
            profileImage = resized
        } else {
            if let url = Self.avatarURL { try? FileManager.default.removeItem(at: url) }
            profileImage = nil
        }
    }

    private static var avatarURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("profile-avatar.jpg")
    }

    private static func loadAvatar() -> UIImage? {
        guard let url = avatarURL, let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    private static func downscale(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxSide, longest > 0 else { return image }
        let scale = maxSide / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: target).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    func signInWithFaceID() async throws {
        guard !displayName.isEmpty else { throw AuthError.message("Sign in once first, then Face ID can unlock IronLog.") }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw AuthError.message("Face ID or a passcode isn't set up on this device.")
        }
        if try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your workout log") {
            isSignedIn = true
        }
    }

    func handleApple(_ result: Result<ASAuthorization, Error>) throws {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else { return }
            // Apple only sends the name on the first authorization.
            let name = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0 }.joined(separator: " ")
            complete(name: name.isEmpty ? "Apple Athlete" : name, detail: credential.email ?? "Apple ID")
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            throw AuthError.message("Sign in with Apple isn't available. Add its capability in Xcode, or continue as guest.")
        }
    }

    func signOut() { isSignedIn = false }

    private func complete(name: String, detail: String) {
        displayName = name
        accountDetail = detail
        isSignedIn = true
    }

    private static func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

private enum Keychain {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "IronLog",
         kSecAttrAccount as String: account]
    }

    static func save(_ password: String, for account: String) -> Bool {
        delete(account)
        var item = query(account)
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func password(for account: String) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ account: String) { SecItemDelete(query(account) as CFDictionary) }
}

import SwiftUI
import Combine
import AuthenticationServices
import CryptoKit
import Security
import UniformTypeIdentifiers

// MARK: - Google Drive backup upload (2026-12-12)
//
// Manual upload of the BackUP_Data photo/video backup into a
// "WorkTweaks Backup" folder in the USER's own Google Drive.
// Local files are never deleted — the iOS 27 partial-restore
// lock counts files in BackUP_Data, so removing them after
// upload would re-lock those features.
//
// Auth: ASWebAuthenticationSession + PKCE (S256), scope
// drive.file only (the app can see just files it created),
// no client secret. Tokens live in the Keychain on-device.
// Upload: Drive resumable upload, 8 MB chunks, dedupe by
// name+size against the folder listing and a local record.

enum GoogleDriveConfig {
    // ============================================================
    // PLACEHOLDER — Adnan: paste the iOS OAuth client ID here.
    // Google Cloud Console > APIs & Services > Credentials >
    // Create credentials > OAuth client ID > iOS, bundle ID
    // cc.forcequit.worse-query. It looks like
    // "1234567890-abcdef.apps.googleusercontent.com".
    // Until this is replaced the feature shows "not configured"
    // and does nothing. The matching reversed-client-ID URL
    // scheme placeholders live in project.pbxproj (both
    // configs) and the "Inject worktweaks URL scheme" CI step
    // in .github/workflows/build-ipa.yml — swap all three.
    // ============================================================
    static let clientID = "928684216747-47eojdatloko1f2sdu5hphqsgn7ksepd.apps.googleusercontent.com"

    static var isConfigured: Bool {
        !clientID.contains("REPLACE")
    }

    /// Reversed client ID, the redirect URL scheme Google
    /// expects for iOS OAuth clients.
    static var redirectScheme: String {
        let suffix = ".apps.googleusercontent.com"
        guard isConfigured, clientID.hasSuffix(suffix) else {
            return "com.googleusercontent.apps.REPLACE_ME"
        }
        return "com.googleusercontent.apps." + String(clientID.dropLast(suffix.count))
    }

    static var redirectURI: String { "\(redirectScheme):/oauth2redirect" }
    static let scope = "https://www.googleapis.com/auth/drive.file"
    static let folderName = "WorkTweaks Backup"
}

// MARK: - Keychain (minimal wrapper; the app had none)

enum WTKeychain {
    private static let service = "cc.forcequit.worse-query.googledrive"

    static func set(_ value: String?, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Errors

enum GoogleDriveError: Error {
    case notConfigured
    case notSignedIn
    case authRevoked
    case signInCancelled
    case quotaFull
    case network(String)
    case server(Int, String)
    case cancelled

    var userMessage: String {
        switch self {
        case .notConfigured:
            return L("Google Drive is not configured yet.")
        case .notSignedIn:
            return L("Sign in to Google Drive first.")
        case .authRevoked:
            return L("Google sign-in expired or was revoked. Sign in again.")
        case .signInCancelled:
            return L("Google sign-in was cancelled.")
        case .quotaFull:
            return L("Your Google Drive is full. Free up space and try again.")
        case .network(let detail):
            return String(format: L("Network error: %@"), detail)
        case .server(let code, let detail):
            return "Google Drive error \(code): \(detail)"
        case .cancelled:
            return L("Upload cancelled.")
        }
    }
}

// MARK: - Store (auth + upload state)

@MainActor
final class GoogleDriveStore: ObservableObject {
    static let shared = GoogleDriveStore()

    @Published private(set) var isSignedIn: Bool
    @Published private(set) var isUploading = false
    @Published private(set) var uploadProgress: Double = 0
    @Published private(set) var uploadedCount = 0
    @Published private(set) var uploadTotal = 0
    @Published private(set) var statusMessage: String?

    private var authSession: ASWebAuthenticationSession?
    private var authPresenter: AuthPresentationProvider?
    private var uploadTask: Task<Void, Never>?

    private init() {
        isSignedIn = WTKeychain.get(account: "refreshToken") != nil
    }

    var isConfigured: Bool { GoogleDriveConfig.isConfigured }

    // MARK: Sign in / out

    func signIn() {
        guard isConfigured else {
            statusMessage = GoogleDriveError.notConfigured.userMessage
            return
        }
        Task {
            do {
                try await performSignIn()
                isSignedIn = true
                statusMessage = L("Signed in to Google Drive.")
            } catch let error as GoogleDriveError {
                statusMessage = error.userMessage
            } catch {
                statusMessage = GoogleDriveError.network(error.localizedDescription).userMessage
            }
        }
    }

    func signOut() {
        WTKeychain.set(nil, account: "refreshToken")
        WTKeychain.set(nil, account: "accessToken")
        WTKeychain.set(nil, account: "accessTokenExpiry")
        isSignedIn = false
        statusMessage = L("Signed out of Google Drive.")
    }

    private func performSignIn() async throws {
        let verifier = Self.randomURLSafeString(length: 64)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomURLSafeString(length: 32)

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: GoogleDriveConfig.clientID),
            URLQueryItem(name: "redirect_uri", value: GoogleDriveConfig.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: GoogleDriveConfig.scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        guard let authURL = components.url else {
            throw GoogleDriveError.network("bad auth URL")
        }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: GoogleDriveConfig.redirectScheme
            ) { [weak self] url, error in
                Task { @MainActor in
                    self?.authSession = nil
                    self?.authPresenter = nil
                }
                if let url {
                    continuation.resume(returning: url)
                } else if let error = error as? ASWebAuthenticationSessionError,
                          error.code == .canceledLogin {
                    continuation.resume(throwing: GoogleDriveError.signInCancelled)
                } else {
                    continuation.resume(throwing: GoogleDriveError.network(
                        error?.localizedDescription ?? "sign-in failed"))
                }
            }
            let presenter = AuthPresentationProvider()
            session.presentationContextProvider = presenter
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            authPresenter = presenter
            if !session.start() {
                authSession = nil
                authPresenter = nil
                continuation.resume(throwing: GoogleDriveError.network("could not start sign-in"))
            }
        }

        let query = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let params = Dictionary(uniqueKeysWithValues: query.compactMap { item in
            item.value.map { (item.name, $0) }
        })
        guard params["state"] == state else {
            throw GoogleDriveError.network("state mismatch")
        }
        if let error = params["error"] {
            throw error == "access_denied"
                ? GoogleDriveError.signInCancelled
                : GoogleDriveError.network(error)
        }
        guard let code = params["code"] else {
            throw GoogleDriveError.network("no authorization code")
        }

        let token = try await tokenRequest(body: [
            "code": code,
            "client_id": GoogleDriveConfig.clientID,
            "redirect_uri": GoogleDriveConfig.redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": verifier,
        ])
        storeTokens(token)
    }

    // MARK: Tokens

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
    }

    private func storeTokens(_ token: TokenResponse) {
        WTKeychain.set(token.access_token, account: "accessToken")
        let expiry = Date().addingTimeInterval(TimeInterval(token.expires_in))
        WTKeychain.set(String(expiry.timeIntervalSince1970), account: "accessTokenExpiry")
        if let refresh = token.refresh_token {
            WTKeychain.set(refresh, account: "refreshToken")
        }
    }

    private func tokenRequest(body: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
            .map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
            .data(using: .utf8)
        let (data, response) = try await Self.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleDriveError.network("no response")
        }
        if http.statusCode == 400 || http.statusCode == 401 {
            // invalid_grant: refresh token revoked/expired.
            throw GoogleDriveError.authRevoked
        }
        guard http.statusCode == 200 else {
            throw GoogleDriveError.server(http.statusCode, Self.errorDetail(data))
        }
        do {
            return try JSONDecoder().decode(TokenResponse.self, from: data)
        } catch {
            throw GoogleDriveError.network("bad token response")
        }
    }

    private func validAccessToken() async throws -> String {
        if let token = WTKeychain.get(account: "accessToken"),
           let expiryText = WTKeychain.get(account: "accessTokenExpiry"),
           let expiry = TimeInterval(expiryText),
           Date(timeIntervalSince1970: expiry) > Date().addingTimeInterval(60) {
            return token
        }
        guard let refresh = WTKeychain.get(account: "refreshToken") else {
            throw GoogleDriveError.notSignedIn
        }
        do {
            let token = try await tokenRequest(body: [
                "client_id": GoogleDriveConfig.clientID,
                "grant_type": "refresh_token",
                "refresh_token": refresh,
            ])
            storeTokens(token)
            return token.access_token
        } catch GoogleDriveError.authRevoked {
            signOut()
            throw GoogleDriveError.authRevoked
        }
    }

    // MARK: PKCE helpers

    private static func randomURLSafeString(length: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    fileprivate static func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(for: request)
        } catch is CancellationError {
            throw GoogleDriveError.cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw GoogleDriveError.cancelled
        } catch {
            throw GoogleDriveError.network(error.localizedDescription)
        }
    }

    fileprivate static func errorDetail(_ data: Data) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = object["error"] as? [String: Any],
               let message = error["message"] as? String {
                return message
            }
            if let description = object["error_description"] as? String {
                return description
            }
            if let error = object["error"] as? String {
                return error
            }
        }
        return String(data: data, encoding: .utf8)?.prefix(200).description ?? "unknown error"
    }

    fileprivate static func errorReason(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = object["error"] as? [String: Any],
              let errors = error["errors"] as? [[String: Any]] else { return nil }
        return errors.first?["reason"] as? String
    }
}

/// Anchors ASWebAuthenticationSession to the key window.
private final class AuthPresentationProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let window = scene.windows.first(where: { $0.isKeyWindow }) {
                return window
            }
        }
        return scenes.first?.windows.first ?? ASPresentationAnchor()
    }
}

// MARK: - Upload

extension GoogleDriveStore {
    func uploadBackup() {
        guard isConfigured else {
            statusMessage = GoogleDriveError.notConfigured.userMessage
            return
        }
        guard !isUploading else { return }
        uploadTask = Task {
            await performUpload()
        }
    }

    func cancelUpload() {
        uploadTask?.cancel()
    }

    private func performUpload() async {
        isUploading = true
        uploadProgress = 0
        uploadedCount = 0
        statusMessage = nil
        defer {
            isUploading = false
            uploadTask = nil
        }

        let files = PhotoBackupStore.backedUpFiles()
            .filter { PhotoBackupStore.isImageOrVideo($0) }
        uploadTotal = files.count
        guard !files.isEmpty else {
            statusMessage = L("No backed-up photos or videos yet. Use \"Backup Your Photos & Videos Here!\" first.")
            return
        }

        do {
            let token = try await validAccessToken()
            let folderID = try await findOrCreateFolder(token: token)
            let existing = try await listFolder(token: token, folderID: folderID)
            var record = UploadRecord.load()

            var uploaded = 0
            var skipped = 0
            var done = 0
            for file in files {
                if Task.isCancelled { throw GoogleDriveError.cancelled }
                let name = file.lastPathComponent
                let size = Self.fileSize(file)
                let key = "\(name)|\(size)"
                if existing.contains(key) || record.entries[key] != nil {
                    skipped += 1
                } else {
                    let fileID = try await uploadFile(
                        token: token, folderID: folderID, file: file, size: size)
                    record.entries[key] = fileID
                    record.save()
                    uploaded += 1
                }
                done += 1
                uploadedCount = done
                uploadProgress = Double(done) / Double(max(files.count, 1))
            }
            statusMessage = String(
                format: L("Uploaded %d file(s) to Google Drive, %d already there."),
                uploaded, skipped)
        } catch let error as GoogleDriveError {
            if case .authRevoked = error { isSignedIn = false }
            statusMessage = error.userMessage
        } catch {
            statusMessage = GoogleDriveError.network(error.localizedDescription).userMessage
        }
    }

    // MARK: Drive API

    private func authorizedRequest(
        _ url: URL, token: String, method: String = "GET"
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func driveJSON(
        _ request: URLRequest
    ) async throws -> [String: Any] {
        let (data, response) = try await Self.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleDriveError.network("no response")
        }
        if http.statusCode == 401 { throw GoogleDriveError.authRevoked }
        if http.statusCode == 403, Self.errorReason(data) == "storageQuotaExceeded" {
            throw GoogleDriveError.quotaFull
        }
        guard (200..<300).contains(http.statusCode) else {
            throw GoogleDriveError.server(http.statusCode, Self.errorDetail(data))
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func findOrCreateFolder(token: String) async throws -> String {
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        components.queryItems = [
            URLQueryItem(
                name: "q",
                value: "name = '\(GoogleDriveConfig.folderName)' and mimeType = 'application/vnd.google-apps.folder' and trashed = false"),
            URLQueryItem(name: "fields", value: "files(id,name)"),
            URLQueryItem(name: "spaces", value: "drive"),
        ]
        let list = try await driveJSON(authorizedRequest(components.url!, token: token))
        if let files = list["files"] as? [[String: Any]],
           let id = files.first?["id"] as? String {
            return id
        }
        var request = authorizedRequest(
            URL(string: "https://www.googleapis.com/drive/v3/files")!,
            token: token, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "name": GoogleDriveConfig.folderName,
            "mimeType": "application/vnd.google-apps.folder",
        ])
        let created = try await driveJSON(request)
        guard let id = created["id"] as? String else {
            throw GoogleDriveError.server(0, "folder create returned no id")
        }
        return id
    }

    /// "name|size" keys already in the Drive folder.
    private func listFolder(token: String, folderID: String) async throws -> Set<String> {
        var keys: Set<String> = []
        var pageToken: String?
        repeat {
            var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
            var items = [
                URLQueryItem(name: "q", value: "'\(folderID)' in parents and trashed = false"),
                URLQueryItem(name: "fields", value: "nextPageToken,files(id,name,size)"),
                URLQueryItem(name: "pageSize", value: "1000"),
                URLQueryItem(name: "spaces", value: "drive"),
            ]
            if let pageToken {
                items.append(URLQueryItem(name: "pageToken", value: pageToken))
            }
            components.queryItems = items
            let page = try await driveJSON(authorizedRequest(components.url!, token: token))
            for file in page["files"] as? [[String: Any]] ?? [] {
                if let name = file["name"] as? String {
                    let size = (file["size"] as? String).flatMap(Int64.init) ?? -1
                    keys.insert("\(name)|\(size)")
                }
            }
            pageToken = page["nextPageToken"] as? String
        } while pageToken != nil
        return keys
    }

    /// Resumable upload of one file; returns the Drive file ID.
    private func uploadFile(
        token: String, folderID: String, file: URL, size: Int64
    ) async throws -> String {
        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType
            ?? "application/octet-stream"

        var initiate = authorizedRequest(
            URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable")!,
            token: token, method: "POST")
        initiate.setValue("application/json", forHTTPHeaderField: "Content-Type")
        initiate.setValue(mime, forHTTPHeaderField: "X-Upload-Content-Type")
        initiate.setValue(String(size), forHTTPHeaderField: "X-Upload-Content-Length")
        initiate.httpBody = try? JSONSerialization.data(withJSONObject: [
            "name": file.lastPathComponent,
            "parents": [folderID],
        ])
        let (initData, initResponse) = try await Self.data(for: initiate)
        guard let initHTTP = initResponse as? HTTPURLResponse else {
            throw GoogleDriveError.network("no response")
        }
        if initHTTP.statusCode == 401 { throw GoogleDriveError.authRevoked }
        if initHTTP.statusCode == 403, Self.errorReason(initData) == "storageQuotaExceeded" {
            throw GoogleDriveError.quotaFull
        }
        guard (200..<300).contains(initHTTP.statusCode),
              let session = initHTTP.value(forHTTPHeaderField: "Location"),
              let sessionURL = URL(string: session) else {
            throw GoogleDriveError.server(initHTTP.statusCode, Self.errorDetail(initData))
        }

        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }

        // 8 MB chunks (multiple of Drive's 256 KB quantum).
        let chunkSize: Int64 = 8 * 1024 * 1024
        var offset: Int64 = 0
        while true {
            if Task.isCancelled { throw GoogleDriveError.cancelled }
            let remaining = size - offset
            let thisChunk = size == 0 ? Int64(0) : min(chunkSize, remaining)
            var request = URLRequest(url: sessionURL)
            request.httpMethod = "PUT"
            if size == 0 {
                request.setValue("0", forHTTPHeaderField: "Content-Length")
                request.httpBody = Data()
            } else {
                try handle.seek(toOffset: UInt64(offset))
                request.httpBody = handle.readData(ofLength: Int(thisChunk))
                request.setValue(
                    "bytes \(offset)-\(offset + thisChunk - 1)/\(size)",
                    forHTTPHeaderField: "Content-Range")
            }
            let (data, response) = try await Self.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw GoogleDriveError.network("no response")
            }
            switch http.statusCode {
            case 200, 201:
                let object = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
                return object["id"] as? String ?? ""
            case 308:
                // Resume Incomplete: advance by what we sent.
                offset += thisChunk
                if size > 0, offset >= size {
                    throw GoogleDriveError.server(308, "upload did not complete")
                }
            case 401:
                throw GoogleDriveError.authRevoked
            case 403 where Self.errorReason(data) == "storageQuotaExceeded":
                throw GoogleDriveError.quotaFull
            default:
                throw GoogleDriveError.server(http.statusCode, Self.errorDetail(data))
            }
            if size == 0 {
                throw GoogleDriveError.server(http.statusCode, "empty upload did not complete")
            }
        }
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }
}

/// Local record of what already reached Drive: "name|size" ->
/// Drive file ID. Lives in Documents (NOT BackUP_Data, so the
/// iOS 27 lock's file count is unaffected).
private struct UploadRecord: Codable {
    var entries: [String: String] = [:]

    private static var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("drive-upload-record.json")
    }

    static func load() -> UploadRecord {
        guard let data = try? Data(contentsOf: fileURL),
              let record = try? JSONDecoder().decode(UploadRecord.self, from: data)
        else { return UploadRecord() }
        return record
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }
}

// MARK: - UI card (shared by backup + restore pages)

/// "Upload to Google Drive" card. Honest states only: not
/// configured (placeholder client ID), signed out, uploading
/// with progress + cancel, done/error message. Local backup
/// files always stay on the phone.
struct GoogleDriveUploadCard: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject private var store = GoogleDriveStore.shared

    var body: some View {
        WTSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(wtLang.tr("Google Drive"))
                    .font(.subheadline.weight(.semibold))
                Text(wtLang.tr("Upload the backed-up photos and videos to the WorkTweaks Backup folder in your own Google Drive. The copies on this iPhone stay where they are."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !store.isConfigured {
                    Text(wtLang.tr("Google Drive is not configured yet."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if store.isUploading {
                    ProgressView(value: store.uploadProgress)
                    Text(wtLang.tr("Uploading %d of %d (%d%%)",
                                   store.uploadedCount, store.uploadTotal,
                                   Int(store.uploadProgress * 100)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(wtLang.tr("Cancel")) {
                        SoundEffects.playTap()
                        store.cancelUpload()
                    }
                    .buttonStyle(.bordered)
                } else if store.isSignedIn {
                    Button(wtLang.tr("Upload to Google Drive")) {
                        SoundEffects.playTap()
                        store.uploadBackup()
                    }
                    .buttonStyle(.borderedProminent)
                    Button(wtLang.tr("Sign out of Google Drive")) {
                        SoundEffects.playTap()
                        store.signOut()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button(wtLang.tr("Sign in to Google Drive")) {
                        SoundEffects.playTap()
                        store.signIn()
                    }
                    .buttonStyle(.borderedProminent)
                }

                if let statusMessage = store.statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}

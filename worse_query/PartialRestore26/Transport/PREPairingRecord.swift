// PREPairingRecord.swift — PartialRestoreEngine
//
// A lockdown pairing record: the credentials the phone accepted when it
// was paired with a host. The engine needs it to open a session —
// without a valid record, lockdownd refuses StartSession.
//
// Format (PEM strings, as stored in a pairing plist the user imports):
//   HostID, SystemBUID, HostCertificate, HostPrivateKey,
//   RootCertificate, RootPrivateKey, DeviceCertificate (optional).
//
// SECURITY: the private key never leaves this struct except into the
// Security framework for the TLS handshake. It is never logged, never
// written to disk by the engine, and never sent anywhere except to the
// phone's own lockdownd over the tunnel.

import Foundation
import Security

struct PREPairingRecord {
    var hostID: String
    var systemBUID: String
    var hostCertificatePEM: String
    var hostPrivateKeyPEM: String
    var rootCertificatePEM: String
    var rootPrivateKeyPEM: String
    var deviceCertificatePEM: String?

    // MARK: - Key material for the TLS handshake

    /// The client identity (host certificate + private key) presented to
    /// lockdownd during the mutual-TLS session handshake.
    ///
    /// There is no direct "identity from cert + key" constructor in the
    /// iOS SDK, so the documented keychain pattern is used: add the
    /// certificate and the private key to the app's keychain, then ask
    /// the keychain for the identity that pairs them. The items live in
    /// this app's keychain only (labelled by HostID) and are reused on
    /// later connects; the pairing private key is never written to a
    /// file by the engine.
    func clientIdentity() throws -> SecIdentity {
        let certData = try der(fromPEM: hostCertificatePEM, label: "HostCertificate")
        guard let certificate = SecCertificateCreateWithData(nil, certData as CFData) else {
            throw PREError.pairingMissing("HostCertificate is not a valid DER certificate")
        }
        let keyData = try der(fromPEM: hostPrivateKeyPEM, label: "HostPrivateKey")
        let keyAttributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
        ]
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateWithData(
            keyData as CFData, keyAttributes as CFDictionary, &error) else {
            throw PREError.pairingMissing("HostPrivateKey is not a valid RSA key: \(error?.takeRetainedValue() as Error? ?? PREError.pairingMissing("unknown"))")
        }
        let certLabel = "PRE-\(hostID)-cert"
        let keyTag = Data("PRE-\(hostID)-key".utf8)
        let certAdd: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: certificate,
            kSecAttrLabel as String: certLabel,
        ]
        let certStatus = SecItemAdd(certAdd as CFDictionary, nil)
        guard certStatus == errSecSuccess || certStatus == errSecDuplicateItem else {
            throw PREError.pairingMissing("cannot store host certificate in keychain (\(certStatus))")
        }
        let keyAdd: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecValueRef as String: privateKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrApplicationTag as String: keyTag,
            kSecAttrLabel as String: "PRE-\(hostID)-key",
        ]
        let keyStatus = SecItemAdd(keyAdd as CFDictionary, nil)
        guard keyStatus == errSecSuccess || keyStatus == errSecDuplicateItem else {
            throw PREError.pairingMissing("cannot store host private key in keychain (\(keyStatus))")
        }
        // No direct "identity for this certificate" query attribute
        // exists in the iOS SDK, so list all identities and match by
        // certificate data.
        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: CFTypeRef?
        let queryStatus = SecItemCopyMatching(query as CFDictionary, &result)
        guard queryStatus == errSecSuccess, let identities = result as? [SecIdentity] else {
            throw PREError.pairingMissing("keychain identity query failed (\(queryStatus))")
        }
        let wanted = SecCertificateCopyData(certificate) as Data
        for identity in identities {
            var certRef: SecCertificate?
            guard SecIdentityCopyCertificate(identity, &certRef) == errSecSuccess,
                  let candidate = certRef else { continue }
            if (SecCertificateCopyData(candidate) as Data) == wanted {
                return identity
            }
        }
        throw PREError.pairingMissing("keychain has no identity for the host certificate")
    }

    /// The root certificate the phone trusts, used to verify the device's
    /// certificate during the TLS handshake.
    func rootCertificate() throws -> SecCertificate {
        let data = try der(fromPEM: rootCertificatePEM, label: "RootCertificate")
        guard let certificate = SecCertificateCreateWithData(nil, data as CFData) else {
            throw PREError.pairingMissing("RootCertificate is not a valid DER certificate")
        }
        return certificate
    }

    private func der(fromPEM pem: String, label: String) throws -> Data {
        let lines = pem.components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let base64 = lines.joined()
        guard let data = Data(base64Encoded: base64) else {
            throw PREError.pairingMissing("\(label) is not valid base64 PEM")
        }
        return data
    }
}

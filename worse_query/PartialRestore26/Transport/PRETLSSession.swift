// PRETLSSession.swift — PartialRestoreEngine
//
// Mutual-TLS parameters for talking to the phone's own services.
// The phone presents its device certificate; the client presents the
// pairing identity (host certificate + private key). Trust is anchored
// on the pairing root certificate only — no system trust store.
//
// Shared by the lockdown client (session upgrade) and the mobilebackup2
// client (service connections with EnableServiceSSL).

import Foundation
import Network
import Security

enum PRETLSSession {
    static func parameters(pairing: PREPairingRecord) throws -> NWParameters {
        let identity = try pairing.clientIdentity()
        let rootCertificate = try pairing.rootCertificate()

        let tlsOptions = NWProtocolTLS.Options()
        // SecIdentity -> sec_identity_t (Network framework identity).
        guard let secIdentity = sec_identity_create(identity) else {
            throw PREError.pairingMissing("cannot form a TLS identity from the pairing identity")
        }
        sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)
        sec_protocol_options_set_verify_block(
            tlsOptions.securityProtocolOptions,
            { _, trust, complete in
                // sec_trust_t is toll-free bridged to SecTrust.
                let secTrust = trust as! SecTrust
                var trustError: CFError?
                SecTrustSetAnchorCertificates(secTrust, [rootCertificate] as CFArray)
                let ok = SecTrustEvaluateWithError(secTrust, &trustError)
                complete(ok)
            },
            DispatchQueue.global(qos: .userInitiated)
        )
        return NWParameters(tls: tlsOptions)
    }
}

// PRESHA1.swift — PartialRestoreEngine
//
// Pure-Swift SHA-1 (FIPS 180-1), written from the public specification.
// No CryptoKit dependency, so the backup builder's fileID computation is
// identical on every platform and testable without a device.
//
// Test vectors (FIPS 180-1):
//   SHA1("")    = da39a3ee5e6b4b0d3255bfef95601890afd80709
//   SHA1("abc") = a9993e364706816aba3e25717850c26c9cd0d89d
//   SHA1("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
//               = 84983e441c3bd26ebaae4aa1f95129e5e54670f1
//
// MobileBackup fileID = SHA-1 of (domain + "-" + relativePath), UTF-8,
// rendered as 40 lowercase hex characters.

import Foundation

enum PRESHA1 {

    static func hash(_ data: Data) -> Data {
        var h: [UInt32] = [
            0x67452301, 0xEFCDAB89, 0x98BADCFE,
            0x10325476, 0xC3D2E1F0,
        ]

        // Padding: append 0x80, then zeros until length ≡ 56 (mod 64),
        // then the original bit length as a 64-bit big-endian integer.
        var message = data
        let bitLength = UInt64(data.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 {
            message.append(0x00)
        }
        var lengthBE = bitLength.bigEndian
        withUnsafeBytes(of: &lengthBE) { message.append(contentsOf: $0) }

        // Process each 512-bit block.
        for blockStart in stride(from: 0, to: message.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 80)
            for i in 0..<16 {
                let o = blockStart + i * 4
                w[i] = (UInt32(message[o]) << 24)
                     | (UInt32(message[o + 1]) << 16)
                     | (UInt32(message[o + 2]) << 8)
                     | UInt32(message[o + 3])
            }
            for i in 16..<80 {
                w[i] = rotateLeft(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], by: 1)
            }

            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4]
            for i in 0..<80 {
                let (f, k): (UInt32, UInt32)
                switch i {
                case 0..<20:
                    f = (b & c) | ((~b) & d); k = 0x5A827999
                case 20..<40:
                    f = b ^ c ^ d; k = 0x6ED9EBA1
                case 40..<60:
                    f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC
                default:
                    f = b ^ c ^ d; k = 0xCA62C1D6
                }
                let temp = rotateLeft(a, by: 5) &+ f &+ e &+ k &+ w[i]
                e = d; d = c; c = rotateLeft(b, by: 30); b = a; a = temp
            }
            h[0] = h[0] &+ a
            h[1] = h[1] &+ b
            h[2] = h[2] &+ c
            h[3] = h[3] &+ d
            h[4] = h[4] &+ e
        }

        var out = Data()
        for value in h {
            var be = value.bigEndian
            withUnsafeBytes(of: &be) { out.append(contentsOf: $0) }
        }
        return out
    }

    static func hexDigest(_ data: Data) -> String {
        hash(data).map { String(format: "%02x", $0) }.joined()
    }

    private static func rotateLeft(_ value: UInt32, by bits: UInt32) -> UInt32 {
        (value << bits) | (value >> (32 - bits))
    }
}

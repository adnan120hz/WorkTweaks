// PREDeviceIdentity.swift — PartialRestoreEngine
//
// The device identity a sparse backup must match. A restore is refused
// when the backup's Target Identifier / Product Type do not match the
// phone it is sent to, so the engine validates before sending anything.
//
// Values come from lockdownd (QueryType / GetValue). No value here is
// ever logged in full: UDID and serial number are sensitive.

import Foundation

struct PREDeviceIdentity: Equatable {
    /// Product type, e.g. "iPhone14,7".
    var productType: String
    /// Product version, e.g. "26.0".
    var productVersion: String
    /// Device build, e.g. "23A344".
    var buildVersion: String
    /// Serial number. Kept in memory only; never logged.
    var serialNumber: String
    /// Target Identifier (UDID). Kept in memory only; never logged.
    var targetIdentifier: String
    /// Device name, e.g. "Adnan's iPhone". Safe to log.
    var deviceName: String

    /// The identity a backup declares about its target device.
    /// Only the non-sensitive fields are compared in logs.
    func matches(backup: PREBackupIdentity) -> Bool {
        backup.targetIdentifier == targetIdentifier
            && backup.productType == productType
    }

    /// Human-safe summary for logs (no UDID, no serial).
    var logSummary: String {
        "\(productType) iOS \(productVersion) (\(buildVersion)) \"\(deviceName)\""
    }
}

/// The identity block written into a sparse backup's Info.plist.
struct PREBackupIdentity {
    var productType: String
    var productVersion: String
    var buildVersion: String
    var serialNumber: String
    var targetIdentifier: String
    var deviceName: String
    /// A short, human-readable description of the backup's purpose,
    /// e.g. "PartialRestoreEngine: Disable Thermal".
    var backupName: String

    init(device: PREDeviceIdentity, backupName: String) {
        productType = device.productType
        productVersion = device.productVersion
        buildVersion = device.buildVersion
        serialNumber = device.serialNumber
        targetIdentifier = device.targetIdentifier
        deviceName = device.deviceName
        self.backupName = backupName
    }
}

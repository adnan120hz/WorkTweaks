// WSTweakPayload.swift — WorkTweaks
//
// One tweak file for the partial restore. Moved here from the
// deleted WSTweakInjector.swift (the sqlite injector is gone, but
// the payload type is shared by the features, the engine, the MBDB
// manifest and the domain gate).

import Foundation

/// One tweak file to inject into a backup.
struct WSTweakPayload {
    let domain: String
    let relativePath: String
    /// The file's contents. The six features build these in memory
    /// (merged plists, WebClip bundles); nothing is read off disk.
    let contents: Data
    /// Optional owner override for the file row only.
    let owner: (userID: Int, groupID: Int)?

    /// A domain + path the device rejects outright: a leading slash
    /// in the relative path. The device answers MBErrorDomain/205
    /// "File path is invalid".
    var normalizedRelativePath: String {
        var path = relativePath
        while path.hasPrefix("/") { path.removeFirst() }
        return path
    }
}

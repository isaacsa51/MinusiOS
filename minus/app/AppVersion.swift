//
//  AppVersion.swift
//  minus
//

import Foundation

/// The running app's version, read from the bundle Xcode stamps out of
/// `Config/Version.xcconfig`. Nothing here is hardcoded: bump `APP_VERSION` /
/// `APP_BUILD` in that file and every string below follows.
enum AppVersion {
    /// `CFBundleShortVersionString` — the version the App Store shows, e.g. "1.0.0".
    static var marketing: String { string(for: "CFBundleShortVersionString") }

    /// `CFBundleVersion` — the build number, unique per upload, e.g. "7".
    static var build: String { string(for: "CFBundleVersion") }

    /// "1.0.0 (7)" — for about screens, bug reports and support mail.
    static var displayName: String { "\(marketing) (\(build))" }

    private static func string(for key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "?"
    }
}

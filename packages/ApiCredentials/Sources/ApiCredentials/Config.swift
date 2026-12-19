import Cocoa

public final class ApiEnvironment {
    public static let apiId: Int32 = {
        guard let value = Configuration.value(for: .apiId).flatMap({ Int32($0) }), value > 0 else {
            fatalError("TAU_API_ID is not set: copy Telegram-Mac/secrets.xcconfig.example to Telegram-Mac/secrets.xcconfig")
        }
        return value
    }()
    public static let apiHash: String = {
        guard let value = Configuration.value(for: .apiHash), value.count == 32 else {
            fatalError("TAU_API_HASH is not set: copy Telegram-Mac/secrets.xcconfig.example to Telegram-Mac/secrets.xcconfig")
        }
        return value
    }()
    
    public static var bundleId: String {
        return "com.kidzyaka.taugram"
    }
    public static var teamId: String {
        return "AF4N4AKWPQ"
    }
    
    
    
    internal enum SigningTeam: Equatable {
        case team(String)
        case none
        case unknown
    }

    internal static func signingTeam(status: OSStatus, information: [String: Any]?) -> SigningTeam {
        guard status == errSecSuccess, let information else {
            return .unknown
        }
        guard let team = information[kSecCodeInfoTeamIdentifier as String] else {
            guard let identifier = information[kSecCodeInfoIdentifier as String] as? String, !identifier.isEmpty else {
                return .unknown
            }
            return .none
        }
        guard let identifier = team as? String, !identifier.isEmpty else {
            return .unknown
        }
        return .team(identifier)
    }

    private static let currentSigningTeam: SigningTeam = {
        var code: SecCode?
        guard SecCodeCopySelf(SecCSFlags(), &code) == errSecSuccess, let selfCode = code else {
            return .unknown
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, SecCSFlags(), &staticCode) == errSecSuccess, let target = staticCode else {
            return .unknown
        }
        var info: CFDictionary?
        let status = SecCodeCopySigningInformation(target, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        return signingTeam(status: status, information: info as? [String: Any])
    }()

    public static var hasAppleTeamIdentifier: Bool {
        return currentSigningTeam != .none
    }

    public static var containerRootURL: URL? {
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ApiEnvironment.group)
    }

    public static var containerURL: URL? {
        let appGroupName = ApiEnvironment.group
        let containerUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName)?.appendingPathComponent(prefix)
        if let containerUrl = containerUrl {
            try? FileManager.default.createDirectory(at: containerUrl, withIntermediateDirectories: true, attributes: nil)
            return containerUrl
        }
        return nil
    }
    
    public static func migrate() {
        if isolatedTestProfile != nil {
            return
        }
        if let containerURL = containerURL, let legacy = legacyContainerURL, let sequence = FileManager.default.enumerator(atPath: legacy.path) {
            let contents = try? FileManager.default.contentsOfDirectory(at: containerURL, includingPropertiesForKeys: nil, options: [])
            if let contents = contents, !contents.isEmpty {
                return
            }
            for value in sequence {
                if let value = value as? String {
                    if !prefixList.contains(value) && !value.hasPrefix("debug-") && !value.hasPrefix(TauLocalSecretStore.directoryName) {
                        try? FileManager.default.moveItem(at: legacy.appendingPathComponent(value), to: containerURL.appendingPathComponent(value))
                    }
                }
            }
        }
    }
    
    public static var legacyContainerURL: URL? {
        let appGroupName = ApiEnvironment.group
        let containerUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName)
        return containerUrl
    }
    
    public static var group: String {
        return teamId + "." + bundleId
    }
    
    public static var appData: Data {
        let apiData = evaluateApiData() ?? ""
        let dict:[String: String] = ["bundleId": bundleId, "data": apiData]
        return try! JSONSerialization.data(withJSONObject: dict, options: [])
    }
    public static var language: String {
        return "macos"
    }
    
    public static var isolatedTestProfile: String? {
        guard Configuration.value(for: .source) == "DEBUG", let value = ProcessInfo.processInfo.environment["TG_ISOLATED_PROFILE"], !value.isEmpty, value.count <= 32 else {
            return nil
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }
        return value
    }

    public static var keychainScope: String? {
        let prefix = ApiEnvironment.prefix
        return prefix == "debug" || prefix.hasPrefix("debug-") ? prefix : nil
    }

    public static var prefixList:[String] {
        return ["debug", "stable", "appstore", "beta"]
    }
    
    public static var prefix: String {
        var prefix: String = ""
        switch Configuration.value(for: .source) {
        case "DEBUG":
            if let profile = isolatedTestProfile {
                prefix = "debug-" + profile
            } else {
                prefix = "debug"
            }
        case "STABLE":
            prefix = "stable"
        case "APP_STORE":
            prefix = "appstore"
        default:
            prefix = "beta"
        }
        return prefix
    }
    
    public static var version: String {
        var suffix: String = ""
        
        suffix = Configuration.value(for: .source) ?? "DEBUG"
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? ""
        return "\(shortVersion) \(suffix)"
    }
    
}

extension TauLocalSecretStore {
    public static let shared: TauLocalSecretStore? = resolve(hasAppleTeamIdentifier: ApiEnvironment.hasAppleTeamIdentifier, containerRoot: ApiEnvironment.containerRootURL)

    static func resolve(hasAppleTeamIdentifier: Bool, containerRoot: URL?) -> TauLocalSecretStore? {
        guard !hasAppleTeamIdentifier, let containerRoot else {
            return nil
        }
        return TauLocalSecretStore(directory: containerRoot.appendingPathComponent(directoryName, isDirectory: true))
    }
}

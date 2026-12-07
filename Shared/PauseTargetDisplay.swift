import Foundation

/// Product names are shared; sentence localization stays with each consumer.
enum PauseTargetDisplay {
    static func name(for target: String) -> String {
        switch target {
        case "apps": return String(localized: "Selected apps", table: "Interface")
        case "youtube": return "YouTube"
        case "instagram": return "Instagram"
        case "facebook": return "Facebook"
        case "x": return "X"
        case "tiktok": return "TikTok"
        case "threads": return "Threads"
        case "reddit": return "Reddit"
        case "linkedin": return "LinkedIn"
        case "snapchat": return "Snapchat"
        default: return target
        }
    }
}

import Foundation

enum PilotConfiguration {
    static let url: URL = {
        #if DEBUG && targetEnvironment(simulator)
        if let fixture = ProcessInfo.processInfo.environment["CAMPUSYNC_LOCAL_API_URL"],
           let local = URL(string: fixture), local.scheme == "http",
           ["localhost", "127.0.0.1"].contains(local.host ?? "") {
            return local
        }
        #endif
        return URL(string: "https://kdbuclwxzgndhpukxwrn.supabase.co")!
    }()
    // Supabase's public app identifier. Access is authorized by each member's session.
    static let key = "sb_publishable_3T7X3ftKs5fML8x2mzY5jw_TTrkhTUf"
    static let invitePage = URL(string: "https://redab2.github.io/clubconnect/")!

    // Invitations and verification emails sent before the rename still open the app.
    static func handlesAppURL(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "campusync", "clubconnect": return true
        default: return false
        }
    }
}

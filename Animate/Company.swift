import Foundation

/// The company that makes Animate: Capricorn Labs. The copyright in Finder's Get Info comes from
/// Info.plist (`INFOPLIST_KEY_NSHumanReadableCopyright` in Animate.xcodeproj), with the same wording.
enum Company {
    static let name = "Capricorn Labs"
    static let tagline = "Designed in Switzerland by René Nessler"

    static var copyright: String {
        if let text = Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String, text.contains(name) {
            return text
        }
        let year = Calendar.current.component(.year, from: Date())
        return "© \(year) \(name). All rights reserved."
    }
}

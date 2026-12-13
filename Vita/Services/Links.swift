import Foundation

/// Public pages the App Store requires links to.
enum Links {
    /// Where docs/privacy.html is hosted. Replace before submitting.
    static let privacy = URL(string: "https://example.com/vita/privacy")!
    /// Apple's standard licence agreement (Terms of Use).
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

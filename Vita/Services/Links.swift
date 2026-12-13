import Foundation

/// Public pages the App Store requires links to.
enum Links {
    /// docs/privacy.html, published by Netlify from main.
    static let privacy = URL(string: "https://itsvita.netlify.app/privacy")!
    /// Apple's standard licence agreement (Terms of Use).
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

import Foundation

/// CreativeVault is free and open source. Settings › About shows these notices, as the GNU GPL
/// asks an interactive program to: the copyright, that there is no warranty, the licence and
/// where the code lives.
public enum OpenSource {
    /// The SPDX id of the licence.
    public static let spdx = "GPL-3.0-or-later"
    public static let notice = "Free and open source under the GNU GPL, version 3 or later. No warranty."
    public static let copyright = "Copyright \u{00A9} 2026 DesignCheer"
    public static let sourceURL = URL(string: "https://github.com/tonybortone/creativevault")!
    public static let authorHandle = "@tonybortone"
    public static let authorURL = URL(string: "https://github.com/tonybortone")!
    /// The licence on the web, for a build that does not carry its own copy.
    public static let licenceURL = URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!

    /// The licence text inside the app (`Contents/Resources/LICENSE.txt`), when the build has it.
    public static func bundledLicence(in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: "LICENSE", withExtension: "txt")
    }
}

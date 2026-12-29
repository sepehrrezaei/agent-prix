import Foundation

extension URL {
    /// With "~" for the home folder.
    public var pathForPeople: String {
        (path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    }
}

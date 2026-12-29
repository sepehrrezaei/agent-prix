/// The app's name and everything derived from it.
///
/// To rename the app, change the values here:
/// `scripts/build-app.sh` reads them from this file too, so keep each one a
/// plain string on its own line.
public enum AppIdentity {
    /// The name people see.
    public static let displayName = "Agent Prix"
    /// Used for file names, folders and the marker on hooks we add.
    public static let slug = "agent-prix"
    public static let bundleIdentifier = "io.github.sepehrrezaei.agent-prix"
}

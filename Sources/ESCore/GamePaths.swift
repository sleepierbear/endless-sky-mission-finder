import Foundation

/// Default locations of Endless Sky's data and saves on macOS.
public enum GamePaths {
    public static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// The game's per-user folder: saves, plugins and preferences live here.
    public static var userFolder: URL {
        home.appendingPathComponent("Library/Application Support/endless-sky", isDirectory: true)
    }

    public static var savesFolder: URL { userFolder.appendingPathComponent("saves", isDirectory: true) }

    /// Candidate app bundles, in order of preference.
    public static var gameBundles: [URL] {
        [
            URL(fileURLWithPath: "/Applications/Endless Sky.app"),
            home.appendingPathComponent("Applications/Endless Sky.app"),
            home.appendingPathComponent("Library/Application Support/Steam/steamapps/common/Endless Sky/Endless Sky.app"),
        ]
    }

    /// The data folder inside a game app bundle, if it has one.
    public static func dataFolder(inBundle bundle: URL) -> URL? {
        let candidates = [
            bundle.appendingPathComponent("Contents/Resources/data", isDirectory: true),
            bundle.appendingPathComponent("data", isDirectory: true),
        ]
        return candidates.first { isDirectory($0) }
    }

    /// Accept either an app bundle, a game folder, or a data folder, and return the data folder.
    public static func resolveDataFolder(_ url: URL) -> URL? {
        if url.pathExtension == "app" { return dataFolder(inBundle: url) }
        if url.lastPathComponent == "data", isDirectory(url) { return url }
        let inner = url.appendingPathComponent("data", isDirectory: true)
        if isDirectory(inner) { return inner }
        return isDirectory(url) ? url : nil
    }

    public static func installedGameData() -> URL? {
        for b in gameBundles { if let d = dataFolder(inBundle: b) { return d } }
        return nil
    }

    /// Data folders of plugins in the user's plugins folder. If a save is given, only the
    /// plugins it lists are included (the game records active plugins in the save).
    public static func pluginDataFolders(enabledIn save: URL?) -> [URL] {
        var dirs = [userFolder.appendingPathComponent("plugins", isDirectory: true)]
        // Plugins shipped inside the game bundle (Contents/Resources/plugins).
        if let data = installedGameData() {
            dirs.insert(data.deletingLastPathComponent().appendingPathComponent("plugins", isDirectory: true), at: 0)
        }
        let entries = dirs.flatMap {
            (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? []
        }
        if entries.isEmpty { return [] }
        var enabled: Set<String>?
        if let save, let nodes = try? DataFile.parse(url: save, source: "") {
            enabled = Set(nodes.filter { $0.token(0) == "plugins" }.flatMap { $0.children.map { $0.tokens[0] } })
        }
        return entries
            .filter { enabled?.contains($0.lastPathComponent) ?? true }
            .map { $0.appendingPathComponent("data", isDirectory: true) }
            .filter { isDirectory($0) }
            .sorted { $0.path < $1.path }
    }

    public static func detectDataDirectories(pluginsFor save: URL?) -> [URL] {
        guard let main = installedGameData() else { return [] }
        return [main] + pluginDataFolders(enabledIn: save)
    }

    /// The most recently modified save, skipping the game's automatic "~~previous" backups.
    public static func mostRecentSave() -> URL? {
        allSaves().first
    }

    public static func allSaves() -> [URL] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: savesFolder, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return []
        }
        return files
            .filter { $0.pathExtension == "txt" && !$0.lastPathComponent.contains("~") }
            .sorted { modified($0) > modified($1) }
    }

    static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}

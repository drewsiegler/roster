import Foundation

public enum WikiError: Error, Equatable {
    /// The folder isn't there, or its drive isn't connected.
    case unavailable
}

/// Finds the notes in a vault by name. Nothing here opens a note or changes anything, because the wiki may be public
/// and Roster stays out of it.
public enum WikiFolder {
    /// Every note, in every folder but Obsidian's own hidden ones, .obsidian and .trash. In no order.
    public static func find(in vault: URL) throws -> [WikiNote] {
        guard isThere(vault), let files = FileManager.default.enumerator(
            at: vault, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .producesRelativePathURLs], errorHandler: { _, _ in true })
        else { throw WikiError.unavailable }
        var notes: [WikiNote] = []
        for case let file as URL in files where file.pathExtension.lowercased() == "md" {
            try Task.checkCancellation()
            if (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { continue }
            notes.append(WikiNote(file.relativePath))
        }
        return notes
    }

    /// Whether the note is still where it was.
    public static func has(_ note: WikiNote, in vault: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: vault.appending(path: note.relativePath).path, isDirectory: &isFolder) && !isFolder.boolValue
    }

    /// Whether Obsidian has opened the folder as a vault, which leaves a hidden folder in it.
    public static func isVault(_ folder: URL) -> Bool { isThere(folder.appending(path: ".obsidian")) }

    /// Whether the vault can be looked in now.
    public static func isThere(_ vault: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: vault.path, isDirectory: &isFolder) && isFolder.boolValue
    }
}

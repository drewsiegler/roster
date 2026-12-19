import Foundation
import GRDB

extension Configuration {
    /// The configuration for every connection to a Roster database.
    static func encrypted(with key: DatabaseKey) -> Configuration {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        configuration.prepareDatabase { db in
            // The key has to be set before anything else touches the file.
            var passphrase = try key.rawKeyPassphrase
            defer { passphrase.resetBytes(in: passphrase.indices) }
            try db.usePassphrase(passphrase)
            try db.execute(sql: "PRAGMA cipher_memory_security = ON")
            // Overwrites deleted records instead of leaving them in free pages. SQLCipher's default, but Roster depends on it.
            try db.execute(sql: "PRAGMA secure_delete = ON")
            // Without this, replacing a row skips the delete triggers, and its old words would stay in the search index.
            try db.execute(sql: "PRAGMA recursive_triggers = ON")
        }
        return configuration
    }
}

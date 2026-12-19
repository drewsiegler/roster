import GRDB

extension DatabaseMigrator {
    /// Every change to the database's structure, in order. Never edit one that may have run on Drew's real database.
    static var roster: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_initial") { db in
            try db.execute(sql: SchemaV1.sql)
            try db.execute(sql: SearchIndex.schema)
            try db.execute(sql: SearchIndex.triggers)
            try SeedData.insert(into: db)
        }
        return migrator
    }
}

import GRDB

/// The full-text index over records, text custom fields and interactions. Triggers keep it current.
enum SearchIndex {
    /// `searchEntry` gives each indexed item a stable number, so an edit finds its index row without scanning.
    /// `secure-delete` removes words from the index as soon as an edit takes them out of a record.
    static let schema = """
        CREATE TABLE searchEntry (
          id       INTEGER PRIMARY KEY,
          source   TEXT NOT NULL,                     -- record | fieldValue | interaction
          sourceId TEXT NOT NULL,                     -- for a fieldValue: recordId/fieldId
          UNIQUE (source, sourceId)
        );
        CREATE VIRTUAL TABLE searchIndex USING fts5(
          name, sortName, email, notes, fieldText, summary, body,
          tokenize = 'unicode61 remove_diacritics 2', prefix = '2 3'
        );
        \(secureDelete(true));
        """

    private static func secureDelete(_ isOn: Bool) -> String {
        "INSERT INTO searchIndex (searchIndex, rank) VALUES ('secure-delete', \(isOn ? 1 : 0))"
    }

    /// Deletes a lot at once. `secure-delete` takes about 10 ms for each record, so this turns it off and then writes
    /// the whole index again, which is what removes the words. FTS5's `optimize` is faster but leaves some of them behind.
    /// Call it inside a transaction.
    static func deleteInBulk(_ db: Database, _ delete: () throws -> Void) throws {
        try db.execute(sql: secureDelete(false))
        try delete()
        try db.execute(sql: "INSERT INTO searchIndex (searchIndex) VALUES ('rebuild')")
        try db.execute(sql: secureDelete(true))
    }

    static let rebuild = """
        DELETE FROM searchIndex;
        DELETE FROM searchEntry;
        INSERT INTO searchEntry (source, sourceId) SELECT 'record', id FROM record;
        INSERT INTO searchEntry (source, sourceId)
          SELECT 'fieldValue', fieldValue.recordId || '/' || fieldValue.fieldId
          FROM fieldValue JOIN fieldDefinition ON fieldDefinition.id = fieldValue.fieldId
          WHERE fieldDefinition.type IN ('text', 'longText');
        INSERT INTO searchEntry (source, sourceId) SELECT 'interaction', id FROM interaction;
        INSERT INTO searchIndex (rowid, name, sortName, email, notes)
          SELECT searchEntry.id, record.name, record.sortName, record.email, record.notes
          FROM searchEntry JOIN record ON record.id = searchEntry.sourceId WHERE searchEntry.source = 'record';
        INSERT INTO searchIndex (rowid, fieldText)
          SELECT searchEntry.id, fieldValue.value
          FROM fieldValue JOIN searchEntry ON searchEntry.source = 'fieldValue'
            AND searchEntry.sourceId = fieldValue.recordId || '/' || fieldValue.fieldId;
        INSERT INTO searchIndex (rowid, summary, body)
          SELECT searchEntry.id, interaction.summary, interaction.body
          FROM searchEntry JOIN interaction ON interaction.id = searchEntry.sourceId WHERE searchEntry.source = 'interaction';
        """

    static let triggers = """
        CREATE TRIGGER searchRecordInsert AFTER INSERT ON record BEGIN
          INSERT INTO searchEntry (source, sourceId) VALUES ('record', new.id);
          INSERT INTO searchIndex (rowid, name, sortName, email, notes)
            SELECT id, new.name, new.sortName, new.email, new.notes FROM searchEntry WHERE source = 'record' AND sourceId = new.id;
        END;
        CREATE TRIGGER searchRecordUpdate AFTER UPDATE OF name, sortName, email, notes ON record BEGIN
          UPDATE searchIndex SET name = new.name, sortName = new.sortName, email = new.email, notes = new.notes
            WHERE rowid = (SELECT id FROM searchEntry WHERE source = 'record' AND sourceId = new.id);
        END;
        CREATE TRIGGER searchRecordDelete AFTER DELETE ON record BEGIN
          DELETE FROM searchIndex WHERE rowid = (SELECT id FROM searchEntry WHERE source = 'record' AND sourceId = old.id);
          DELETE FROM searchEntry WHERE source = 'record' AND sourceId = old.id;
        END;

        CREATE TRIGGER searchFieldInsert AFTER INSERT ON fieldValue
        WHEN (SELECT type FROM fieldDefinition WHERE id = new.fieldId) IN ('text', 'longText') BEGIN
          INSERT INTO searchEntry (source, sourceId) VALUES ('fieldValue', new.recordId || '/' || new.fieldId);
          INSERT INTO searchIndex (rowid, fieldText)
            SELECT id, new.value FROM searchEntry WHERE source = 'fieldValue' AND sourceId = new.recordId || '/' || new.fieldId;
        END;
        CREATE TRIGGER searchFieldUpdate AFTER UPDATE OF value ON fieldValue BEGIN
          UPDATE searchIndex SET fieldText = new.value
            WHERE rowid = (SELECT id FROM searchEntry WHERE source = 'fieldValue' AND sourceId = new.recordId || '/' || new.fieldId);
        END;
        CREATE TRIGGER searchFieldDelete AFTER DELETE ON fieldValue BEGIN
          DELETE FROM searchIndex
            WHERE rowid = (SELECT id FROM searchEntry WHERE source = 'fieldValue' AND sourceId = old.recordId || '/' || old.fieldId);
          DELETE FROM searchEntry WHERE source = 'fieldValue' AND sourceId = old.recordId || '/' || old.fieldId;
        END;

        CREATE TRIGGER searchInteractionInsert AFTER INSERT ON interaction BEGIN
          INSERT INTO searchEntry (source, sourceId) VALUES ('interaction', new.id);
          INSERT INTO searchIndex (rowid, summary, body)
            SELECT id, new.summary, new.body FROM searchEntry WHERE source = 'interaction' AND sourceId = new.id;
        END;
        CREATE TRIGGER searchInteractionUpdate AFTER UPDATE OF summary, body ON interaction BEGIN
          UPDATE searchIndex SET summary = new.summary, body = new.body
            WHERE rowid = (SELECT id FROM searchEntry WHERE source = 'interaction' AND sourceId = new.id);
        END;
        CREATE TRIGGER searchInteractionDelete AFTER DELETE ON interaction BEGIN
          DELETE FROM searchIndex WHERE rowid = (SELECT id FROM searchEntry WHERE source = 'interaction' AND sourceId = old.id);
          DELETE FROM searchEntry WHERE source = 'interaction' AND sourceId = old.id;
        END;
        """
}

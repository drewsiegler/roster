/// The first schema, from docs/SPEC.md §4. Don't edit it once `scripts/install.sh` has installed Roster. Add a migration instead.
enum SchemaV1 {
    static let sql = """
    -- Every row in every table view
    CREATE TABLE record (
      id             TEXT PRIMARY KEY,            -- UUID string
      kind           TEXT NOT NULL CHECK (kind IN ('person','org','campaign','event','place','issue')),
      name           TEXT NOT NULL,
      sortName       TEXT,                        -- e.g. "Lee, Jordan"; the UI falls back to name
      category       TEXT,                        -- org type, place type, event type… (suggested values per kind)
      status         TEXT,                        -- campaigns: active | paused | won | lost
      pronouns       TEXT,                        -- people
      email          TEXT,
      phone          TEXT,
      website        TEXT,
      address        TEXT,
      startsAt       TEXT,                        -- events: ISO-8601 datetime; campaigns: YYYY-MM-DD
      endsAt         TEXT,
      engagementRank INTEGER,                     -- people and orgs; see engagementLevel. NULL = no level; negative = adversarial (orgs only)
      followUpOn     TEXT,                        -- YYYY-MM-DD
      followUpNote   TEXT,
      notes          TEXT NOT NULL DEFAULT '',
      archivedAt     TEXT,                        -- soft delete
      createdAt      TEXT NOT NULL,
      updatedAt      TEXT NOT NULL
    );

    -- Editable ladders, one per kind that uses engagement (person, org).
    -- Positive ranks are the engagement ladder. Negative ranks are the adversarial ladder (org only). 0 is never used.
    CREATE TABLE engagementLevel (
      kind TEXT NOT NULL,
      rank INTEGER NOT NULL,
      name TEXT NOT NULL,
      PRIMARY KEY (kind, rank)
    );

    -- Labeled, directional link types
    CREATE TABLE linkType (
      id          TEXT PRIMARY KEY,
      name        TEXT NOT NULL,                  -- read from → to:  "Jordan · member of · Tenants United"
      inverseName TEXT NOT NULL,                  -- read to → from:  "Tenants United · members · Jordan"
      symmetric   INTEGER NOT NULL DEFAULT 0,     -- 1 means name == inverseName and direction is ignored
      fromKinds   TEXT,                           -- comma-separated list, or NULL for any kind
      toKinds     TEXT,
      sortOrder   INTEGER NOT NULL DEFAULT 0,
      builtIn     INTEGER NOT NULL DEFAULT 0,
      hidden      INTEGER NOT NULL DEFAULT 0
    );

    CREATE TABLE link (
      id        TEXT PRIMARY KEY,
      fromId    TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
      typeId    TEXT NOT NULL REFERENCES linkType(id) ON DELETE RESTRICT,
      toId      TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
      role      TEXT,                             -- "co-chair", "treasurer"…
      isCurrent INTEGER NOT NULL DEFAULT 1,
      startedOn TEXT,
      endedOn   TEXT,
      note      TEXT,
      createdAt TEXT NOT NULL,
      CHECK (fromId <> toId)
    );

    -- Activity log: 1:1s, calls, meetings…
    CREATE TABLE interaction (
      id         TEXT PRIMARY KEY,
      type       TEXT NOT NULL,                   -- oneOnOne | call | text | email | meeting | event | canvass | note | other
      occurredAt TEXT NOT NULL,
      summary    TEXT NOT NULL,
      body       TEXT NOT NULL DEFAULT '',
      createdAt  TEXT NOT NULL,
      updatedAt  TEXT NOT NULL
    );

    CREATE TABLE interactionParticipant (
      interactionId TEXT NOT NULL REFERENCES interaction(id) ON DELETE CASCADE,
      recordId      TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
      PRIMARY KEY (interactionId, recordId)
    );

    -- Spectrum of allies, per issue, with history: changing a stance appends a row
    CREATE TABLE stance (
      id         TEXT PRIMARY KEY,
      recordId   TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,  -- a person or org
      issueId    TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,  -- a record of kind 'issue'
      level      INTEGER NOT NULL CHECK (level BETWEEN -2 AND 2),
      note       TEXT,
      recordedOn TEXT NOT NULL,                   -- YYYY-MM-DD
      createdAt  TEXT NOT NULL
    );

    CREATE TABLE tag (
      id    TEXT PRIMARY KEY,
      name  TEXT NOT NULL UNIQUE COLLATE NOCASE,
      color TEXT
    );

    CREATE TABLE recordTag (
      recordId TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
      tagId    TEXT NOT NULL REFERENCES tag(id) ON DELETE CASCADE,
      PRIMARY KEY (recordId, tagId)
    );

    -- Columns Drew defines himself
    CREATE TABLE fieldDefinition (
      id        TEXT PRIMARY KEY,
      kind      TEXT NOT NULL,                    -- the record kind this column belongs to
      name      TEXT NOT NULL,
      type      TEXT NOT NULL,                    -- text | longText | number | date | checkbox | choice | multiChoice | url
      options   TEXT,                             -- JSON array of options for choice types
      sortOrder INTEGER NOT NULL DEFAULT 0,
      UNIQUE (kind, name)
    );

    CREATE TABLE fieldValue (
      recordId TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
      fieldId  TEXT NOT NULL REFERENCES fieldDefinition(id) ON DELETE CASCADE,
      value    TEXT NOT NULL,                     -- canonical text: ISO date, decimal number, "1"/"0", JSON array for multiChoice
      PRIMARY KEY (recordId, fieldId)
    );

    -- Links to notes in Drew's Obsidian vault (file paths only, never note contents)
    CREATE TABLE wikiLink (
      id           TEXT PRIMARY KEY,
      recordId     TEXT NOT NULL REFERENCES record(id) ON DELETE CASCADE,
      vaultName    TEXT NOT NULL,
      relativePath TEXT NOT NULL,                 -- e.g. "People/Jordan Lee.md"
      createdAt    TEXT NOT NULL,
      UNIQUE (recordId, vaultName, relativePath)
    );

    -- How each list's columns are arranged. It's here and not in UserDefaults because column names can be private.
    CREATE TABLE tableLayout (
      list   TEXT PRIMARY KEY,                    -- a record kind, "archive" or "tag"
      layout TEXT NOT NULL                        -- JSON
    );

    CREATE INDEX linkByFrom ON link(fromId);
    CREATE INDEX linkByTo ON link(toId);
    CREATE INDEX linkByType ON link(typeId);
    CREATE INDEX interactionParticipantByRecord ON interactionParticipant(recordId);
    CREATE INDEX stanceByRecord ON stance(recordId, issueId, recordedOn);
    CREATE INDEX stanceByIssue ON stance(issueId);
    CREATE INDEX recordByKind ON record(kind, archivedAt);
    CREATE INDEX recordByFollowUp ON record(followUpOn);
    CREATE INDEX recordTagByTag ON recordTag(tagId);
    CREATE INDEX fieldValueByField ON fieldValue(fieldId);
    """
}

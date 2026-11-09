import Foundation

/// Skeeman migraatiot. Versio tallennetaan `PRAGMA user_version` -arvoon.
enum Schema {
    static let migrations: [String] = [
        // 1: perusskeema
        """
        CREATE TABLE meta (
            key   TEXT PRIMARY KEY,
            value TEXT
        );

        CREATE TABLE areas (
            id           TEXT PRIMARY KEY,
            key          TEXT NOT NULL UNIQUE,
            name         TEXT NOT NULL,
            color        TEXT NOT NULL DEFAULT '',
            icon         TEXT NOT NULL DEFAULT '',
            sortOrder    INTEGER NOT NULL DEFAULT 0,
            issueCounter INTEGER NOT NULL DEFAULT 0,
            createdAt    TEXT NOT NULL,
            updatedAt    TEXT NOT NULL,
            archivedAt   TEXT
        );

        CREATE TABLE cycles (
            id        TEXT PRIMARY KEY,
            name      TEXT NOT NULL,
            startsOn  TEXT NOT NULL,
            endsOn    TEXT NOT NULL,
            createdAt TEXT NOT NULL
        );

        CREATE TABLE projects (
            id         TEXT PRIMARY KEY,
            areaId     TEXT NOT NULL REFERENCES areas(id),
            name       TEXT NOT NULL,
            status     TEXT NOT NULL DEFAULT 'backlog'
                       CHECK (status IN ('backlog','shaping','shaped','inProgress','done','canceled')),
            appetite   TEXT,
            targetDate TEXT,
            brief      TEXT NOT NULL DEFAULT '',
            sortOrder  INTEGER NOT NULL DEFAULT 0,
            createdAt  TEXT NOT NULL,
            updatedAt  TEXT NOT NULL,
            archivedAt TEXT
        );
        CREATE INDEX projects_area ON projects(areaId);

        CREATE TABLE issues (
            id          TEXT PRIMARY KEY,
            areaId      TEXT NOT NULL REFERENCES areas(id),
            number      INTEGER NOT NULL,
            title       TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            status      TEXT NOT NULL DEFAULT 'backlog'
                        CHECK (status IN ('backlog','todo','inProgress','inReview','done','canceled')),
            priority    INTEGER NOT NULL DEFAULT 0 CHECK (priority BETWEEN 0 AND 4),
            projectId   TEXT REFERENCES projects(id) ON DELETE SET NULL,
            cycleId     TEXT REFERENCES cycles(id) ON DELETE SET NULL,
            parentId    TEXT REFERENCES issues(id) ON DELETE SET NULL,
            dueDate     TEXT,
            sortOrder   INTEGER NOT NULL DEFAULT 0,
            createdAt   TEXT NOT NULL,
            updatedAt   TEXT NOT NULL,
            completedAt TEXT,
            archivedAt  TEXT,
            UNIQUE (areaId, number)
        );
        CREATE INDEX issues_project ON issues(projectId);
        CREATE INDEX issues_cycle ON issues(cycleId);
        CREATE INDEX issues_parent ON issues(parentId);
        CREATE INDEX issues_status ON issues(status);

        CREATE TABLE labels (
            id        TEXT PRIMARY KEY,
            name      TEXT NOT NULL UNIQUE COLLATE NOCASE,
            color     TEXT NOT NULL DEFAULT '',
            createdAt TEXT NOT NULL
        );

        CREATE TABLE issue_labels (
            issueId TEXT NOT NULL REFERENCES issues(id) ON DELETE CASCADE,
            labelId TEXT NOT NULL REFERENCES labels(id) ON DELETE CASCADE,
            PRIMARY KEY (issueId, labelId)
        ) WITHOUT ROWID;
        CREATE INDEX issue_labels_label ON issue_labels(labelId);

        CREATE TABLE comments (
            id         TEXT PRIMARY KEY,
            issueId    TEXT REFERENCES issues(id) ON DELETE CASCADE,
            projectId  TEXT REFERENCES projects(id) ON DELETE CASCADE,
            body       TEXT NOT NULL,
            kind       TEXT NOT NULL DEFAULT 'note' CHECK (kind IN ('note','decision','progress')),
            author     TEXT NOT NULL CHECK (author IN ('sami','claude')),
            createdAt  TEXT NOT NULL,
            updatedAt  TEXT NOT NULL,
            archivedAt TEXT,
            CHECK ((issueId IS NULL) <> (projectId IS NULL))
        );
        CREATE INDEX comments_issue ON comments(issueId);
        CREATE INDEX comments_project ON comments(projectId);
        CREATE INDEX comments_kind ON comments(kind, createdAt);

        CREATE TABLE docs (
            id         TEXT PRIMARY KEY,
            areaId     TEXT REFERENCES areas(id),
            projectId  TEXT REFERENCES projects(id),
            title      TEXT NOT NULL DEFAULT '',
            body       TEXT NOT NULL DEFAULT '',
            createdAt  TEXT NOT NULL,
            updatedAt  TEXT NOT NULL,
            archivedAt TEXT
        );
        CREATE INDEX docs_area ON docs(areaId);
        CREATE INDEX docs_project ON docs(projectId);

        CREATE TABLE activity (
            id         TEXT PRIMARY KEY,
            actor      TEXT NOT NULL CHECK (actor IN ('sami','claude')),
            entityType TEXT NOT NULL,
            entityId   TEXT NOT NULL,
            summary    TEXT NOT NULL,
            createdAt  TEXT NOT NULL,
            readAt     TEXT
        );
        CREATE INDEX activity_entity ON activity(entityType, entityId);
        CREATE INDEX activity_inbox ON activity(actor, createdAt);
        """,
    ]

    static var currentVersion: Int { migrations.count }

    /// Ajaa puuttuvat migraatiot yhdessä `BEGIN IMMEDIATE` -transaktiossa,
    /// jotta kaksi samanaikaista avaajaa eivät aja samaa migraatiota.
    static func migrate(_ db: Connection) throws {
        try db.execute("BEGIN IMMEDIATE")
        do {
            let version: Int = try db.query("PRAGMA user_version").first?["user_version"] ?? 0
            if version < currentVersion {
                for index in version..<currentVersion {
                    try db.executeScript(migrations[index])
                }
                try db.execute("PRAGMA user_version = \(currentVersion)")
            }
            try db.execute("COMMIT")
        } catch {
            try? db.execute("ROLLBACK")
            throw error
        }
    }
}

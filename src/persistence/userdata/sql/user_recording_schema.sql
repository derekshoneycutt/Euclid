CREATE TABLE user_recording (
    name TEXT PRIMARY KEY COLLATE BINARY NOT NULL
        CHECK (
            length(CAST(name AS BLOB)) BETWEEN 1 AND 256
            AND instr(name, char(0)) = 0
            AND length(trim(name)) > 0
        ),
    format_version INTEGER NOT NULL CHECK (format_version = 2),
    action_count INTEGER NOT NULL CHECK (action_count BETWEEN 0 AND 4096)
) STRICT, WITHOUT ROWID;

CREATE TABLE user_recording_action (
    name TEXT NOT NULL COLLATE BINARY,
    sequence INTEGER NOT NULL CHECK (sequence BETWEEN 1 AND 4096),
    format_version INTEGER NOT NULL CHECK (format_version = 2),
    payload BLOB NOT NULL CHECK (
        typeof(payload) = 'blob'
        AND length(payload) = 512
    ),
    PRIMARY KEY (name, sequence),
    FOREIGN KEY (name)
        REFERENCES user_recording(name)
        ON DELETE CASCADE
) STRICT, WITHOUT ROWID;

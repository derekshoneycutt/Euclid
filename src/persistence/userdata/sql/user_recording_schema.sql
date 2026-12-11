CREATE TABLE user_recording (
    recording_id BLOB PRIMARY KEY NOT NULL
        CHECK (
            length(recording_id) = 16
            AND recording_id <> X'00000000000000000000000000000000'
        ),
    title TEXT NOT NULL
        CHECK (
            length(CAST(title AS BLOB)) BETWEEN 1 AND 256
            AND instr(title, char(0)) = 0
            AND length(trim(title)) > 0
        ),
    scope TEXT NOT NULL CHECK (scope IN ('terminal', 'collection')),
    format_version INTEGER NOT NULL CHECK (format_version = 2),
    action_count INTEGER NOT NULL CHECK (action_count BETWEEN 0 AND 4096)
) STRICT, WITHOUT ROWID;

CREATE TABLE user_terminal_recording (
    name TEXT PRIMARY KEY COLLATE BINARY NOT NULL
        CHECK (
            length(CAST(name AS BLOB)) BETWEEN 1 AND 256
            AND instr(name, char(0)) = 0
            AND length(trim(name)) > 0
        ),
    recording_id BLOB NOT NULL UNIQUE
        CHECK (length(recording_id) = 16),
    FOREIGN KEY (recording_id)
        REFERENCES user_recording(recording_id)
        ON DELETE CASCADE
) STRICT, WITHOUT ROWID;

CREATE TABLE user_recording_action (
    recording_id BLOB NOT NULL CHECK (length(recording_id) = 16),
    sequence INTEGER NOT NULL CHECK (sequence BETWEEN 1 AND 4096),
    format_version INTEGER NOT NULL CHECK (format_version = 2),
    payload BLOB NOT NULL CHECK (
        typeof(payload) = 'blob'
        AND length(payload) = 512
    ),
    PRIMARY KEY (recording_id, sequence),
    FOREIGN KEY (recording_id)
        REFERENCES user_recording(recording_id)
        ON DELETE CASCADE
) STRICT, WITHOUT ROWID;

CREATE TEMP TABLE IF NOT EXISTS animation_recording_definition (
    take_generation INTEGER PRIMARY KEY CHECK (take_generation > 0),
    format_version INTEGER NOT NULL CHECK (format_version = 2),
    next_sequence INTEGER NOT NULL CHECK (next_sequence BETWEEN 1 AND 4097),
    closed INTEGER NOT NULL CHECK (closed IN (0, 1))
) STRICT;

CREATE TEMP TABLE IF NOT EXISTS animation_recording_action (
    take_generation INTEGER NOT NULL,
    sequence INTEGER NOT NULL CHECK (sequence BETWEEN 1 AND 4096),
    format_version INTEGER NOT NULL CHECK (format_version = 2),
    payload BLOB NOT NULL CHECK (
        typeof(payload) = 'blob'
        AND length(payload) = 512
    ),
    PRIMARY KEY (take_generation, sequence),
    FOREIGN KEY (take_generation)
        REFERENCES animation_recording_definition(take_generation)
        ON DELETE CASCADE
) STRICT, WITHOUT ROWID;

CREATE TEMP TRIGGER IF NOT EXISTS animation_recording_action_order
BEFORE INSERT ON animation_recording_action
WHEN NOT EXISTS (
    SELECT 1
    FROM animation_recording_definition AS definition
    WHERE definition.take_generation = NEW.take_generation
        AND definition.format_version = NEW.format_version
        AND definition.next_sequence = NEW.sequence
        AND definition.closed = 0
)
BEGIN
    SELECT RAISE(ABORT, 'invalid animation recording sequence');
END;

CREATE TEMP TRIGGER IF NOT EXISTS animation_recording_action_advance
AFTER INSERT ON animation_recording_action
BEGIN
    UPDATE animation_recording_definition
    SET next_sequence = next_sequence + 1
    WHERE take_generation = NEW.take_generation;
END;

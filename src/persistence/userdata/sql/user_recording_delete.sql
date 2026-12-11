DELETE FROM user_recording
WHERE recording_id IN (
    SELECT recording_id
    FROM user_terminal_recording
    WHERE name = ?1
);

INSERT INTO user_recording_action (
    recording_id, sequence, format_version, payload
) VALUES (?1, ?2, ?3, ?4)
ON CONFLICT(recording_id, sequence) DO NOTHING;

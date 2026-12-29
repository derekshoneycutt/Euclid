INSERT INTO user_recording (
    recording_id, title, scope, format_version, action_count
) VALUES (?1, ?2, 'collection', ?3, ?4)
ON CONFLICT(recording_id) DO NOTHING;

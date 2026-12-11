DELETE FROM user_recording
WHERE scope = 'collection'
    AND NOT EXISTS (
        SELECT 1
        FROM user_collection_entry AS entry
        WHERE entry.entry_kind = 'recording'
            AND entry.recording_id = user_recording.recording_id
    );

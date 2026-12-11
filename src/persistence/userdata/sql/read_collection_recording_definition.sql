SELECT title, format_version, action_count
FROM user_recording
WHERE recording_id = ?1
  AND scope = 'collection';

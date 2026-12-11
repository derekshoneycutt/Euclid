SELECT sequence, format_version, payload
FROM user_recording_action
WHERE recording_id = ?1
ORDER BY sequence;

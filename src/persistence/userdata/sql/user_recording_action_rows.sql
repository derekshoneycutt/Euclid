SELECT sequence, format_version, payload
FROM user_recording_action
WHERE name = ?1
ORDER BY sequence;

SELECT sequence, format_version, payload
FROM temp.animation_recording_action
WHERE take_generation = ?1
ORDER BY sequence;

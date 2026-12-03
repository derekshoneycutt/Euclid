SELECT format_version, next_sequence, closed
FROM temp.animation_recording_definition
WHERE take_generation = ?1;

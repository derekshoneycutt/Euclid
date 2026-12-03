UPDATE temp.animation_recording_definition
SET closed = 1
WHERE take_generation = ?1
    AND format_version = ?2
    AND closed = 0;

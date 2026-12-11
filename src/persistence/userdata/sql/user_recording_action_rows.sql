SELECT sequence, format_version, payload
FROM user_recording_action AS action
JOIN user_terminal_recording AS terminal
    ON terminal.recording_id = action.recording_id
WHERE terminal.name = ?1
ORDER BY sequence;

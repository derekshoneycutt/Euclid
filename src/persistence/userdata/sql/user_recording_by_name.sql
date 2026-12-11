SELECT recording.format_version, recording.action_count
FROM user_terminal_recording AS terminal
JOIN user_recording AS recording
    ON recording.recording_id = terminal.recording_id
WHERE terminal.name = ?1;

SELECT entry_id, collection_id, parent_entry_id, sibling_order, entry_kind, animation_id,
       entry.recording_id, entry.custom_name, recording.title
FROM user_collection_entry AS entry
LEFT JOIN user_recording AS recording
    ON recording.recording_id = entry.recording_id
   AND recording.scope = 'collection'
ORDER BY collection_id, parent_entry_id, sibling_order, entry_id;

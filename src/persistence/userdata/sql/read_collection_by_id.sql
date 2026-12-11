SELECT is_read_only
FROM user_collection
WHERE system_role IS NULL
    AND collection_id = ?1;

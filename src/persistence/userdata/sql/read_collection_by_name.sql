SELECT collection_id, is_read_only
FROM user_collection
WHERE system_role IS NULL
    AND display_name = ?1 COLLATE BINARY
ORDER BY collection_order
LIMIT 1 OFFSET ?2;

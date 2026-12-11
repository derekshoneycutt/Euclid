SELECT COALESCE(MAX(sibling_order) + 1, 0)
FROM user_collection_entry
WHERE collection_id = ?1
    AND parent_entry_id IS NULL;

SELECT i.id,i.title,i.content_zh,i.price_hint,i.checked_at
FROM city_pack_fts JOIN city_pack_items i ON i.id=city_pack_fts.rowid
WHERE city_pack_fts MATCH ? AND i.city_code=?
ORDER BY bm25(city_pack_fts,5,4,2,1,3),i.id LIMIT ?;

SET enable_seqscan = off;

DO $$
DECLARE
  query text;
  plan jsonb;
  bad boolean := false;
BEGIN
  FOREACH query IN ARRAY ARRAY[
    'SELECT * FROM orders WHERE email = $1',
    'SELECT * FROM orders WHERE customer_id = $1 ORDER BY id LIMIT 10'
  ] LOOP
    EXECUTE 'EXPLAIN (GENERIC_PLAN, FORMAT JSON) ' || query INTO plan;
    IF EXISTS (
      SELECT FROM
        jsonb_path_query(
          plan,
          'strict $.** ? (exists(@."Relation Name"))'
        ) scan
      WHERE scan->>'Node Type' = 'Seq Scan'
         OR (scan ? 'Filter' AND NOT scan ?| ARRAY['Index Cond', 'Recheck Cond']
             AND NOT scan @?
               '$.** ? (@."Node Type" == "Bitmap Index Scan")."Index Cond"')
    ) THEN
      RAISE WARNING 'no index for: %', query;
      bad := true;
    END IF;
  END LOOP;
  IF bad THEN RAISE 'some queries have no index to use'; END IF;
END $$;

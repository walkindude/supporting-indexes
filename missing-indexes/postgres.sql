-- Nobody thought of putting an index on orders.customer_id.
CREATE TABLE customers (id bigint PRIMARY KEY, email text NOT NULL, city text NOT NULL);
CREATE TABLE orders (id bigint PRIMARY KEY, customer_id bigint NOT NULL, email text NOT NULL);
CREATE INDEX ON customers (email);
CREATE INDEX ON orders (email);

-- Runs two checks on a query. The original looks for a sequential scan with a filter.
-- The improved one, same as in check.sql, looks for any sequential scan, or any other
-- scan that filters without looking anything up in an index.
CREATE FUNCTION check_query(query text, OUT original text, OUT improved text)
LANGUAGE plpgsql SET enable_seqscan = off AS $$
DECLARE
  plan jsonb;
BEGIN
  EXECUTE 'EXPLAIN (GENERIC_PLAN, FORMAT JSON) ' || query INTO plan;
  SELECT
    CASE WHEN bool_or(scan->>'Node Type' = 'Seq Scan' AND scan ? 'Filter') THEN 'FAIL' ELSE 'pass' END,
    CASE WHEN bool_or(scan->>'Node Type' = 'Seq Scan'
         OR (scan ? 'Filter' AND NOT scan ?| ARRAY['Index Cond', 'Recheck Cond']
             AND NOT scan @?
               '$.** ? (@."Node Type" == "Bitmap Index Scan")."Index Cond"')) THEN 'FAIL' ELSE 'pass' END
  INTO original, improved
  FROM jsonb_path_query(plan, 'strict $.** ? (exists(@."Relation Name"))') scan;
END $$;

-- All the orders of a customer: both checks catch it.
SELECT * FROM check_query('SELECT * FROM orders WHERE customer_id = $1');

-- Only ten of them: Postgres walks the primary key instead, and the original check passes.
SELECT * FROM check_query('SELECT * FROM orders WHERE customer_id = $1 ORDER BY id LIMIT 10');
SET enable_seqscan = off;
EXPLAIN (COSTS OFF) SELECT * FROM orders WHERE customer_id = 1 ORDER BY id LIMIT 10;

-- A join: there is a sequential scan, but no filter on it.
SELECT * FROM check_query('SELECT o.* FROM customers c JOIN orders o ON o.customer_id = c.id WHERE c.email = $1');

-- The check to run in CI fails...
\! psql -X -v ON_ERROR_STOP=1 -f check.sql

-- ...until the index is there.
CREATE INDEX ON orders (customer_id, id);
\! psql -X -v ON_ERROR_STOP=1 -f check.sql
SELECT * FROM check_query('SELECT * FROM orders WHERE customer_id = $1');
SELECT * FROM check_query('SELECT o.* FROM customers c JOIN orders o ON o.customer_id = c.id WHERE c.email = $1');
EXPLAIN (COSTS OFF) SELECT * FROM orders WHERE customer_id = 1 ORDER BY id LIMIT 10;

-- Caveat: a bare $1 takes the type of the column, which may not be what your application sends.
CREATE EXTENSION citext;
CREATE TABLE users (email citext PRIMARY KEY);
SELECT * FROM check_query('SELECT * FROM users WHERE email = $1');
SELECT * FROM check_query('SELECT * FROM users WHERE email = $1::text');

-- Caveat: LIKE needs a real pattern, and the collation matters.
CREATE TABLE products (name text COLLATE "en_US.utf8", code text COLLATE "C");
CREATE INDEX ON products (name);
CREATE INDEX ON products (code);
SELECT * FROM check_query('SELECT * FROM products WHERE code LIKE $1');
SELECT * FROM check_query('SELECT * FROM products WHERE code LIKE ''abc%''');
SELECT * FROM check_query('SELECT * FROM products WHERE name LIKE ''abc%''');

-- Caveat: with row-level security, a superuser may get an index that the application can't use.
CREATE ROLE app;
GRANT SELECT ON products TO app;
ALTER TABLE products ENABLE ROW LEVEL SECURITY;
CREATE POLICY everything ON products USING (code <> 'secret');
SELECT * FROM check_query('SELECT * FROM products WHERE code LIKE ''abc%''');
SET ROLE app;
SELECT * FROM check_query('SELECT * FROM products WHERE code LIKE ''abc%''');
RESET ROLE;

-- Caveat: ANALYZE on an empty table hides the missing index on customers.city. TRUNCATE brings it back.
SELECT * FROM check_query('SELECT o.* FROM customers c JOIN orders o ON o.customer_id = c.id WHERE c.city = $1');
ANALYZE orders;
SELECT * FROM check_query('SELECT o.* FROM customers c JOIN orders o ON o.customer_id = c.id WHERE c.city = $1');
TRUNCATE orders;
SELECT * FROM check_query('SELECT o.* FROM customers c JOIN orders o ON o.customer_id = c.id WHERE c.city = $1');

-- Pages read with a million orders, three of them from this customer: without the index, then with it.
RESET enable_seqscan;
SET max_parallel_workers_per_gather = 0;
CREATE FUNCTION pages_read(query text) RETURNS int LANGUAGE plpgsql AS $$
DECLARE
  plan jsonb;
BEGIN
  EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' || query INTO plan;
  RETURN (plan #> '{0,Plan,Shared Hit Blocks}')::int + (plan #> '{0,Plan,Shared Read Blocks}')::int;
END $$;
DROP INDEX orders_customer_id_id_idx;
INSERT INTO orders SELECT n, n % 300000 + 1, 'user' || n || '@example.com' FROM generate_series(1, 1000000) n;
VACUUM ANALYZE orders;
SELECT count(*) FROM orders WHERE customer_id = 1;
SELECT pages_read('SELECT * FROM orders WHERE customer_id = 1 ORDER BY id LIMIT 10');
CREATE INDEX ON orders (customer_id, id);
SELECT pages_read('SELECT * FROM orders WHERE customer_id = 1 ORDER BY id LIMIT 10');

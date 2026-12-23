CREATE TABLE orders (id int PRIMARY KEY, status text, placed_at timestamp);

-- Which one rewrites the table? On an empty one, both are green.
ALTER TABLE orders ADD COLUMN priority int DEFAULT 42;
ALTER TABLE orders ADD COLUMN token uuid DEFAULT gen_random_uuid();
ALTER TABLE orders DROP COLUMN token;

-- The guard: veto any ALTER that rewrites a table, even an empty one.
CREATE FUNCTION no_rewrite() RETURNS event_trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE 'migration rewrites table %', pg_event_trigger_table_rewrite_oid()::regclass;
END $$;
CREATE EVENT TRIGGER no_rewrite ON table_rewrite EXECUTE FUNCTION no_rewrite();
\set VERBOSITY terse

-- Now the second one is red.
ALTER TABLE orders ADD COLUMN token uuid DEFAULT gen_random_uuid();

-- Split in two, it only touches metadata.
ALTER TABLE orders ADD COLUMN token uuid;
ALTER TABLE orders ALTER COLUMN token SET DEFAULT gen_random_uuid();
ALTER TABLE orders DROP COLUMN token;

-- The same line can rewrite or not, depending on the session's timezone.
SET timezone = 'Europe/London';
ALTER TABLE orders ALTER COLUMN placed_at TYPE timestamptz;
SET timezone = 'UTC';
ALTER TABLE orders ALTER COLUMN placed_at TYPE timestamptz;

-- What it can't see: full scans and index builds. They show up at debug1.
SET client_min_messages = debug1;
ALTER TABLE orders ALTER COLUMN status SET NOT NULL;
CREATE INDEX ON orders (status);
RESET client_min_messages;

-- The escape hatch: let one table through, for one transaction.
CREATE OR REPLACE FUNCTION no_rewrite() RETURNS event_trigger LANGUAGE plpgsql AS $$
DECLARE
  t regclass := pg_event_trigger_table_rewrite_oid();
BEGIN
  IF t IS DISTINCT FROM to_regclass(current_setting('ci.allow_rewrite', true)) THEN
    RAISE 'migration rewrites table %', t;
  END IF;
END $$;

BEGIN;
SET LOCAL ci.allow_rewrite = 'public.orders';
ALTER TABLE orders ADD COLUMN token uuid DEFAULT gen_random_uuid();
COMMIT;

-- The next migration is blocked again.
ALTER TABLE orders ADD COLUMN token2 uuid DEFAULT gen_random_uuid();

-- Clean up before dumping the schema.
DROP EVENT TRIGGER no_rewrite;
DROP FUNCTION no_rewrite();

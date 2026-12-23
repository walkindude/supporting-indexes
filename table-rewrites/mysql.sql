CREATE TABLE orders (id INT PRIMARY KEY, status VARCHAR(20));
INSERT INTO orders VALUES (1, 'paid');

-- INSTANT only touches metadata, or it fails.
ALTER TABLE orders ADD COLUMN priority INT DEFAULT 42, ALGORITHM=INSTANT;

-- It also refuses changes that don't rewrite the table, like an index.
ALTER TABLE orders ADD INDEX (status), ALGORITHM=INSTANT;
ALTER TABLE orders ADD INDEX (status), ALGORITHM=INPLACE, LOCK=NONE;

-- Wider is fine, until the column can hold more than 255 bytes.
ALTER TABLE orders MODIFY status VARCHAR(63), ALGORITHM=INPLACE, LOCK=NONE;
ALTER TABLE orders MODIFY status VARCHAR(64), ALGORITHM=INPLACE, LOCK=NONE;

-- The escape hatch is COPY, without LOCK=NONE.
ALTER TABLE orders MODIFY status VARCHAR(100), ALGORITHM=COPY, LOCK=NONE;
ALTER TABLE orders MODIFY status VARCHAR(100) NOT NULL DEFAULT 'new', ALGORITHM=COPY;

-- INPLACE can still rebuild the table. Repeat every attribute and it doesn't...
SET @id = (SELECT table_id FROM information_schema.innodb_tables WHERE name = 'test/orders');
ALTER TABLE orders MODIFY status VARCHAR(200) NOT NULL DEFAULT 'new', ALGORITHM=INPLACE, LOCK=NONE;
SELECT table_id <> @id AS rebuilt FROM information_schema.innodb_tables WHERE name = 'test/orders';

-- ...forget NOT NULL, and it does.
ALTER TABLE orders MODIFY status VARCHAR(210), ALGORITHM=INPLACE, LOCK=NONE;
SELECT table_id <> @id AS rebuilt FROM information_schema.innodb_tables WHERE name = 'test/orders';

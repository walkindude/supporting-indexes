SELECT setval(pg_get_serial_sequence('orders', 'id'), 2147483647);
INSERT INTO orders (status) VALUES ('new');
INSERT INTO order_items (order_id) SELECT max(id) FROM orders;
SELECT o.id, i.order_id FROM orders o JOIN order_items i ON i.order_id = o.id;

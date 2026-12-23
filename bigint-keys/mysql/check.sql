ALTER TABLE orders AUTO_INCREMENT = 2147483648;
INSERT INTO orders (status) VALUES ('new');
INSERT INTO order_items (order_id) SELECT max(id) FROM orders;
SELECT o.id, i.order_id FROM orders o JOIN order_items i ON i.order_id = o.id;

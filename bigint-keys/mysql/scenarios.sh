orders='CREATE TABLE orders (id INT AUTO_INCREMENT PRIMARY KEY, status VARCHAR(20));'
items='CREATE TABLE order_items (id BIGINT AUTO_INCREMENT PRIMARY KEY, order_id INT NOT NULL);'
wide_items=${items/order_id INT/order_id BIGINT}
fk='CONSTRAINT order_items_order_fk FOREIGN KEY (order_id) REFERENCES orders (id)'
widen='ALTER TABLE orders MODIFY id BIGINT NOT NULL AUTO_INCREMENT;'
insert_order="INSERT INTO orders (status) VALUES ('new');"
insert_item='INSERT INTO order_items (order_id) SELECT max(id) FROM orders;'

scenario "MODIFY without AUTO_INCREMENT, strict mode"
setup   "$orders $wide_items"
works   "the migration passes" "ALTER TABLE orders MODIFY id BIGINT"
refuses "the next insert doesn't" "ERROR 1364 (HY000) at line 1: Field 'id' doesn't have a default value" "$insert_order"
check_catches
works   "fix: write the whole definition out" "$widen"
check_passes

scenario "MODIFY without AUTO_INCREMENT, not strict" lax
setup   "$orders $wide_items ALTER TABLE orders MODIFY id BIGINT;"
returns "the first order gets the id 0" 0 "$insert_order SELECT id FROM orders"
refuses "the second one fails" "Duplicate entry '0'" "$insert_order"
setup   "TRUNCATE orders"
check_catches

scenario "how the table is widened"
setup   "$orders"
for how in ALGORITHM=INSTANT ALGORITHM=INPLACE "ALGORITHM=COPY, LOCK=NONE"; do
  refuses "not with $how" "is not supported" "${widen%;}, $how"
done
works   "only by copying, with writes blocked" "${widen%;}, ALGORITHM=COPY, LOCK=SHARED"

for mode in strict lax; do
  scenario "orders.id was never widened ($mode)" "$mode"
  setup   "$orders $wide_items"
  check_catches
done

scenario "order_items.order_id is still an int, with a foreign key"
setup   "$orders ${items%);}, $fk);"
refuses "orders.id can't be widened" "ERROR 3780" "$widen"
refuses "nor can order_id" "ERROR 3780" "ALTER TABLE order_items MODIFY order_id BIGINT NOT NULL"
refuses "foreign_key_checks = 0 doesn't help" "ERROR 3780" "SET foreign_key_checks = 0; $widen"
works   "fix: drop the key, change both, add it back" \
        "ALTER TABLE order_items DROP FOREIGN KEY order_items_order_fk; $widen
         ALTER TABLE order_items MODIFY order_id BIGINT NOT NULL;
         ALTER TABLE order_items ADD $fk;"
check_passes

scenario "order_items.order_id is still an int, no foreign key, strict mode"
setup   "$orders $items $widen ALTER TABLE orders AUTO_INCREMENT = 2147483648;"
works   "the order goes in" "$insert_order"
refuses "its items don't" "ERROR 1264 (22003) at line 1: Out of range value for column 'order_id'" "$insert_item"
setup   "TRUNCATE orders"
check_catches
setup   "TRUNCATE orders; ALTER TABLE order_items MODIFY order_id BIGINT NOT NULL"
check_passes

scenario "order_items.order_id is still an int, no foreign key, not strict" lax
setup   "$orders $items $widen ALTER TABLE orders AUTO_INCREMENT = 2147483647;
         $insert_order $insert_order"
returns "the items go in, with only a warning" \
        $'Warning\t1264\tOut of range value for column \'order_id\' at row 1' "$insert_item SHOW WARNINGS"
returns "and end up on somebody else's order" $'2147483647\t2147483647' \
        "SELECT o.id, i.order_id FROM orders o JOIN order_items i ON i.order_id = o.id"
setup   "TRUNCATE orders; TRUNCATE order_items"
check_catches
setup   "TRUNCATE orders; TRUNCATE order_items; ALTER TABLE order_items MODIFY order_id BIGINT NOT NULL"
check_passes

scenario "transactions"
setup   "$orders"
setup   "START TRANSACTION; $insert_order ALTER TABLE orders AUTO_INCREMENT = 100; ROLLBACK"
returns "ALTER TABLE commits what came before it" 1 "SELECT count(*) FROM orders"
setup   "START TRANSACTION; $insert_order ROLLBACK"
returns "an insert that's rolled back still uses up an id" 101 "$insert_order SELECT max(id) FROM orders"

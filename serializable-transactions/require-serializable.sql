CREATE FUNCTION require_serializable() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF current_setting('transaction_isolation') <> 'serializable' THEN
    RAISE '% on % must be serializable', TG_OP, TG_TABLE_NAME;
  END IF;
  RETURN NULL;
END $$;

CREATE TRIGGER require_serializable BEFORE INSERT OR UPDATE OR DELETE ON "Bookings"
  FOR EACH STATEMENT EXECUTE FUNCTION require_serializable();
CREATE TRIGGER require_serializable BEFORE INSERT OR UPDATE OR DELETE ON "Workshops"
  FOR EACH STATEMENT EXECUTE FUNCTION require_serializable();

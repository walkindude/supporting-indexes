SELECT
    s.seqrelid::regclass AS sequence,
    a.attrelid::regclass AS "table",
    a.attname AS "column"
FROM pg_attrdef def
JOIN pg_depend d ON d.objid = def.oid AND d.classid = 'pg_attrdef'::regclass AND d.refclassid = 'pg_class'::regclass
JOIN pg_sequence s ON s.seqrelid = d.refobjid
JOIN pg_attribute a ON a.attrelid = def.adrelid AND a.attnum = def.adnum
WHERE a.atttypid = 'bigint'::regtype AND s.seqtypid <> 'bigint'::regtype;

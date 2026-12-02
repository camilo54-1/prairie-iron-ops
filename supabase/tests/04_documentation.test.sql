-- Every table and column in public has a description (COMMENT ON), so
-- docs/DATA_DICTIONARY.md never has gaps. If this fails, add the missing
-- comments in a migration and regenerate the dictionary.
begin;

select plan(3);

select is(
  array(select c.relname::text from pg_class c
        where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
          and coalesce(obj_description(c.oid, 'pg_class'), '') = ''
        order by 1),
  '{}'::text[],
  'every table in public has a comment'
);

select is(
  array(select c.relname || '.' || a.attname from pg_class c
        join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
        where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
          and coalesce(col_description(c.oid, a.attnum), '') = ''
        order by 1),
  '{}'::text[],
  'every column in public has a comment'
);

select is(
  array(select t.typname::text from pg_type t
        where t.typnamespace = 'public'::regnamespace and t.typtype = 'd'
          and coalesce(obj_description(t.oid, 'pg_type'), '') = ''
        order by 1),
  '{}'::text[],
  'every domain type in public has a comment'
);

select * from finish();
rollback;

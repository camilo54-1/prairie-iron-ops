-- The private claim-photos Storage bucket: only the server (service_role) can use it.
begin;
\ir fixtures/setup.psql

select plan(10);

-- One stored photo (rolled back with the test).
insert into storage.objects (bucket_id, name)
values ('claim-photos', 'claims/33333333-3333-4333-8333-333333333333.jpg');

-- ---------------------------------------------------------------------------
-- Bucket settings
-- ---------------------------------------------------------------------------

select is(
  (select public from storage.buckets where id = 'claim-photos'),
  false,
  'claim-photos is a private bucket'
);

select is(
  (select file_size_limit from storage.buckets where id = 'claim-photos'),
  5242880::bigint,
  'claim-photos accepts files up to 5 MB'
);

select is(
  (select allowed_mime_types from storage.buckets where id = 'claim-photos'),
  array['image/jpeg', 'image/png'],
  'claim-photos accepts JPEG and PNG only'
);

-- ---------------------------------------------------------------------------
-- anon and logged-in staff: no access
-- ---------------------------------------------------------------------------

select tests.as_anon();

select is(
  (select count(*)::int from storage.objects where bucket_id = 'claim-photos'),
  0,
  'anon cannot see any claim photo'
);

select throws_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('claim-photos', 'claims/44444444-4444-4444-8444-444444444444.jpg') $$,
  '42501', null,
  'anon cannot upload a claim photo'
);

reset role;

select tests.as_user('admin');

select is(
  (select count(*)::int from storage.objects where bucket_id = 'claim-photos'),
  0,
  'logged-in staff (even an admin) cannot see claim photos yet'
);

select throws_ok(
  $$ insert into storage.objects (bucket_id, name)
     values ('claim-photos', 'claims/55555555-5555-4555-8555-555555555555.jpg') $$,
  '42501', null,
  'logged-in staff cannot upload a claim photo'
);

reset role;

-- Reading, uploading and deleting through the Storage API are all governed by
-- policies on storage.objects (direct SQL deletes are blocked by Storage
-- itself). With no policies, nobody but service_role can do any of them.
-- Feature 2 will add a staff read policy and update this test.
select is(
  (select count(*)::int from pg_policies where schemaname = 'storage' and tablename = 'objects'),
  0,
  'there are no storage policies, so anon and logged-in users cannot read, upload or delete'
);

-- ---------------------------------------------------------------------------
-- The server
-- ---------------------------------------------------------------------------

select tests.as_service();

select is(
  (select count(*)::int from storage.objects where bucket_id = 'claim-photos'),
  1,
  'the server can see the stored photo'
);

reset role;

select is(
  (select count(*)::int from storage.objects
   where bucket_id = 'claim-photos' and name like 'claims/%'),
  1,
  'no other objects were added to the bucket'
);

select * from finish();
rollback;

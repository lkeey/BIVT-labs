-- Add private Firebase Storage objects to the relational demo without rewriting existing payloads.
DO $$ BEGIN
 IF NOT EXISTS (
   SELECT 1 FROM pg_attribute
   WHERE attrelid='social.documentversion'::regclass AND attname='storageobjectkey' AND NOT attisdropped
 ) THEN
  ALTER TABLE social.documentversion
    ADD COLUMN storageobjectkey varchar(80),
    ALTER COLUMN sizebytes DROP NOT NULL,
    ALTER COLUMN sha256 DROP NOT NULL,
    DROP CONSTRAINT documentversion_mimetype_check,
    DROP CONSTRAINT documentversion_check;
  ALTER TABLE social.documentversion
    ADD CONSTRAINT documentversion_mimetype_allowed CHECK (mimetype IN
      ('text/plain','application/pdf','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
       'image/png','image/jpeg')),
    ADD CONSTRAINT documentversion_payload CHECK (
      (mimetype IN ('image/png','image/jpeg') AND storageobjectkey IS NOT NULL
       AND storageobjectkey COLLATE "C" ~ '^images/[0-9a-f]{32}$'
       AND filename IS NOT NULL AND filebytes IS NULL AND plaintext IS NULL
       AND sizebytes IS NULL AND sha256 IS NULL)
      OR
      (mimetype NOT IN ('image/png','image/jpeg') AND storageobjectkey IS NULL
       AND sizebytes IS NOT NULL AND sha256 IS NOT NULL
       AND ((mimetype='text/plain' AND plaintext IS NOT NULL AND filebytes IS NULL)
        OR (mimetype<>'text/plain' AND filebytes IS NOT NULL AND plaintext IS NULL AND filename IS NOT NULL)))
    );
 END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_documentversion_storagekey
 ON social.documentversion(storageobjectkey) WHERE storageobjectkey IS NOT NULL;

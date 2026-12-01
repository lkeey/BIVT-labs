/* Existing PDF, DOCX and text versions keep their original data. */
SET XACT_ABORT ON;
IF COL_LENGTH(N'social.DocumentVersion', N'StorageObjectKey') IS NULL
BEGIN
    BEGIN TRANSACTION;
    ALTER TABLE social.DocumentVersion DROP CONSTRAINT CK_DocumentVersion_Payload, CK_DocumentVersion_Size;
    ALTER TABLE social.DocumentVersion DROP COLUMN MimeType;
    ALTER TABLE social.DocumentVersion ADD
        StorageObjectKey varchar(80) NULL,
        MimeType AS CONVERT(varchar(127),
            CASE
                WHEN FileName IS NULL THEN 'text/plain'
                WHEN LOWER(RIGHT(FileName,4)) = N'.pdf' THEN 'application/pdf'
                WHEN LOWER(RIGHT(FileName,5)) = N'.docx' THEN
                    'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
                WHEN LOWER(RIGHT(FileName,4)) = N'.png' THEN 'image/png'
                WHEN LOWER(RIGHT(FileName,4)) = N'.jpg' OR LOWER(RIGHT(FileName,5)) = N'.jpeg' THEN 'image/jpeg'
            END);
    EXEC(N'ALTER TABLE social.DocumentVersion ADD
        CONSTRAINT CK_DocumentVersion_Payload CHECK
        (
            (StorageObjectKey IS NULL AND FileName IS NULL AND PlainText IS NOT NULL AND FileBytes IS NULL)
            OR (StorageObjectKey IS NULL AND FileName IS NOT NULL AND FileBytes IS NOT NULL AND PlainText IS NULL
                AND (LOWER(RIGHT(FileName,4)) = N''.pdf'' OR LOWER(RIGHT(FileName,5)) = N''.docx''))
            OR (StorageObjectKey IS NOT NULL AND FileName IS NOT NULL AND FileBytes IS NULL AND PlainText IS NULL
                AND (LOWER(RIGHT(FileName,4)) IN (N''.pdf'',N''.png'',N''.jpg'')
                     OR LOWER(RIGHT(FileName,5)) IN (N''.docx'',N''.jpeg''))
                AND DATALENGTH(StorageObjectKey) = 42
                AND LEFT(StorageObjectKey,10) COLLATE Latin1_General_100_BIN2 = ''documents/''
                AND SUBSTRING(StorageObjectKey,11,32) COLLATE Latin1_General_100_BIN2 NOT LIKE ''%[^0-9a-f]%'')
        ),
        CONSTRAINT CK_DocumentVersion_Size CHECK
            (StorageObjectKey IS NOT NULL OR COALESCE(DATALENGTH(FileBytes),DATALENGTH(PlainText)) BETWEEN 1 AND 10485760);');
    COMMIT TRANSACTION;
END;
GO

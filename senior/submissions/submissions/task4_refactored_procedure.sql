/*

TASK 4 - MIGRATION SCRIPT AND ROLLBACK File: submissions/task4_refactored_procedure.sql

SOURCE: SQL Server 2019 Enterprise on self-managed EC2

TARGET: Amazon RDS for SQL Server 2022 Enterprise Multi-AZ

INTEGRATION: Dedicated EC2 SSIS host Amazon S3 Amazon SQS Analytics Data Warehouse

DEPLOYMENT: Flyway via Octopus Deploy

COMPLIANCE: HIPAA / HITRUST E1

OBJECTIVES:

Remove xp_cmdshell and xp_fileexist.
Remove linked server dependencies.
Remove RDS SQL Agent dependency.
Replace file operations with application-managed S3 integration.
Replace linked server operations with application-managed connectivity.
Preserve appointment extraction and summary calculations.
Implement idempotent deployment and processing.
Include error handling and rollback instructions.
IMPORTANT: The rollback restores the original procedure on EC2 only. Do not execute the rollback on RDS.

*/

/*
SECTION 1 - CREATE EXPORT OUTBOX TABLE

*/

SET NOCOUNT ON; SET XACT_ABORT ON;

BEGIN TRY

IF OBJECT_ID('dbo.APPOINTMENT_EXPORT_OUTBOX', 'U') IS NULL
BEGIN

    CREATE TABLE dbo.APPOINTMENT_EXPORT_OUTBOX
    (
        batch_id BIGINT IDENTITY(1,1) NOT NULL,

        export_date DATE NOT NULL,

        file_name VARCHAR(200) NOT NULL,

        row_count INT NOT NULL,

        cancelled_count INT NOT NULL,

        avg_duration INT NULL,

        payload_json NVARCHAR(MAX) NOT NULL,

        status VARCHAR(20) NOT NULL
            CONSTRAINT DF_APPOINTMENT_EXPORT_OUTBOX_STATUS
            DEFAULT ('PENDING'),

        created_at DATETIME2(0) NOT NULL
            CONSTRAINT DF_APPOINTMENT_EXPORT_OUTBOX_CREATED
            DEFAULT (SYSUTCDATETIME()),

        updated_at DATETIME2(0) NULL,

        error_message NVARCHAR(4000) NULL,

        CONSTRAINT PK_APPOINTMENT_EXPORT_OUTBOX
            PRIMARY KEY CLUSTERED (batch_id),

        CONSTRAINT UQ_APPOINTMENT_EXPORT_OUTBOX_DATE
            UNIQUE (export_date),

        CONSTRAINT CK_APPOINTMENT_EXPORT_OUTBOX_STATUS
            CHECK
            (
                status IN
                (
                    'PENDING',
                    'PROCESSING',
                    'FAILED',
                    'COMPLETED'
                )
            )
    );

END;


END TRY

BEGIN CATCH

THROW;


END CATCH; GO

/*
SECTION 2 - REFACTORED STORED PROCEDURE

Procedure: dbo.APPOINTMENT_Export_NightlyAnalytics

The procedure:

Extracts appointment information.
Calculates the original summary values.
Serializes records into JSON.
Stores the export in the outbox.
Allows an external worker to process the batch.

The procedure does not perform file-system operations, external network calls, or linked server operations.

The @OutputPath parameter is retained for compatibility with existing callers but is no longer used.

*/

CREATE OR ALTER PROCEDURE dbo.APPOINTMENT_Export_NightlyAnalytics

@ExportDate DATETIME = NULL,

@OutputPath VARCHAR(500) = 'D:\SQLExports\Analytics\'


AS BEGIN

SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @NormalizedExportDate DATE;

DECLARE @NextExportDate DATE;

DECLARE @FileName VARCHAR(200);

DECLARE @RowCount INT;

DECLARE @CancelledCount INT;

DECLARE @AverageDuration INT;

DECLARE @ExportPayload NVARCHAR(MAX);

DECLARE @ErrorMessage NVARCHAR(4000);

IF @ExportDate IS NULL
BEGIN
    SET @ExportDate =
        DATEADD(DAY, -1, GETDATE());
END;

SET @NormalizedExportDate =
    CONVERT(DATE, @ExportDate);

SET @NextExportDate =
    DATEADD(DAY, 1, @NormalizedExportDate);

SET @FileName =
    'appointments_' +
    CONVERT(VARCHAR(8), @NormalizedExportDate, 112) +
    '.csv';

BEGIN TRY

    BEGIN TRANSACTION;

    /*
      STEP 1 - EXTRACT APPOINTMENT DATA

      Preserve the original selected columns,
      table relationships, and date filtering.

      No production table is exclusively locked.
    */

    SELECT
        a.id AS appointment_id,
        a.appointment_date,
        a.duration_minutes,
        a.status,
        a.provider_id,
        p.last_name AS provider_name,
        p.specialty,
        a.location_id,
        a.created_at,
        a.cancelled_at

    INTO #ExportStaging

    FROM dbo.APPOINTMENT AS a

    INNER JOIN dbo.PROVIDER AS p
        ON a.provider_id = p.provider_id

    WHERE a.appointment_date >= @NormalizedExportDate

      AND a.appointment_date < @NextExportDate;

    SET @RowCount = @@ROWCOUNT;

    /*
      STEP 2 - CALCULATE ORIGINAL SUMMARY VALUES
    */

    SELECT
        @CancelledCount =
            COUNT
            (
                CASE
                    WHEN status = 'cancelled' THEN 1
                END
            ),

        @AverageDuration =
            AVG
            (
                CASE
                    WHEN status != 'cancelled'
                    THEN duration_minutes
                END
            )

    FROM #ExportStaging;

    /*
      STEP 3 - SERIALIZE EXPORT DATA

      Explicit column list preserves the export contract.
    */

    SELECT
        @ExportPayload =
        (
            SELECT
                appointment_id,
                appointment_date,
                duration_minutes,
                status,
                provider_id,
                provider_name,
                specialty,
                location_id,
                created_at,
                cancelled_at

            FROM #ExportStaging

            ORDER BY appointment_id

            FOR JSON PATH, INCLUDE_NULL_VALUES
        );

    IF @ExportPayload IS NULL
    BEGIN
        SET @ExportPayload = N'[]';
    END;

    /*
      STEP 4 - INSERT OR REFRESH EXPORT BATCH

      The unique export_date constraint prevents
      duplicate batches for the same calendar day.

      A completed or currently processing batch
      cannot be overwritten.
    */

    UPDATE dbo.APPOINTMENT_EXPORT_OUTBOX

    SET
        file_name = @FileName,

        row_count = @RowCount,

        cancelled_count = @CancelledCount,

        avg_duration = @AverageDuration,

        payload_json = @ExportPayload,

        status = 'PENDING',

        updated_at = SYSUTCDATETIME(),

        error_message = NULL

    WHERE export_date = @NormalizedExportDate

      AND status IN ('PENDING', 'FAILED');

    IF @@ROWCOUNT = 0
    BEGIN

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.APPOINTMENT_EXPORT_OUTBOX

            WHERE export_date = @NormalizedExportDate
        )
        BEGIN

            INSERT INTO dbo.APPOINTMENT_EXPORT_OUTBOX
            (
                export_date,
                file_name,
                row_count,
                cancelled_count,
                avg_duration,
                payload_json,
                status
            )

            VALUES
            (
                @NormalizedExportDate,
                @FileName,
                @RowCount,
                @CancelledCount,
                @AverageDuration,
                @ExportPayload,
                'PENDING'
            );

        END;

    END;

    COMMIT TRANSACTION;

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    SET @ErrorMessage = ERROR_MESSAGE();

    /*
      Log the original failure.

      Do not allow a logging failure to hide
      the original database exception.
    */

    BEGIN TRY

        INSERT INTO dbo.EXPORT_LOG
        (
            export_date,
            file_name,
            row_count,
            status,
            error_message,
            completed_at
        )

        VALUES
        (
            @NormalizedExportDate,
            @FileName,
            0,
            'FAILED',
            @ErrorMessage,
            GETDATE()
        );

    END TRY

    BEGIN CATCH

        /*
          Preserve the original error.
        */

    END CATCH;

    THROW;

END CATCH;


END; GO

/*
SECTION 3 - ATOMIC EXPORT WORKER CLAIM

The external SSIS/application worker must claim batches before processing them.

This procedure prevents multiple workers from claiming the same pending batch simultaneously.

The UPDATE uses UPDLOCK and READPAST to avoid workers claiming the same queue item.

No production appointment tables are modified.

*/

CREATE OR ALTER PROCEDURE dbo.APPOINTMENT_Claim_ExportBatch

@BatchId BIGINT OUTPUT


AS BEGIN

SET NOCOUNT ON;
SET XACT_ABORT ON;

SET @BatchId = NULL;

BEGIN TRY

    BEGIN TRANSACTION;

    ;WITH NEXT_BATCH AS
    (
        SELECT TOP (1)
            batch_id,
            status,
            updated_at

        FROM dbo.APPOINTMENT_EXPORT_OUTBOX
            WITH (UPDLOCK, READPAST, ROWLOCK)

        WHERE status = 'PENDING'

        ORDER BY batch_id
    )

    UPDATE NEXT_BATCH

    SET
        status = 'PROCESSING',

        updated_at = SYSUTCDATETIME();

    IF @@ROWCOUNT > 0
    BEGIN

        SELECT TOP (1)
            @BatchId = batch_id

        FROM dbo.APPOINTMENT_EXPORT_OUTBOX

        WHERE status = 'PROCESSING'

          AND updated_at IS NOT NULL

        ORDER BY updated_at DESC, batch_id DESC;

    END;

    COMMIT TRANSACTION;

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    THROW;

END CATCH;


END; GO

/*
SECTION 4 - UPDATE EXPORT STATUS

The worker must update the batch only after successful processing.

The batch identifier is used to prevent accidental updates to another export.

*/

CREATE OR ALTER PROCEDURE dbo.APPOINTMENT_Update_ExportStatus

@BatchId BIGINT,

@Status VARCHAR(20),

@ErrorMessage NVARCHAR(4000) = NULL


AS BEGIN

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY

    IF @Status NOT IN ('COMPLETED', 'FAILED')
    BEGIN

        THROW 51002,
            'Invalid export status.',
            1;

    END;

    UPDATE dbo.APPOINTMENT_EXPORT_OUTBOX

    SET
        status = @Status,

        error_message = @ErrorMessage,

        updated_at = SYSUTCDATETIME()

    WHERE batch_id = @BatchId

      AND status = 'PROCESSING';

    IF @@ROWCOUNT = 0
    BEGIN

        THROW 51003,
            'Export batch was not found or is not processing.',
            1;

    END;

END TRY

BEGIN CATCH

    THROW;

END CATCH;


END; GO

/*
SECTION 5 - EXTERNAL S3 / SQS INTEGRATION

The database does not directly upload files to S3.

The dedicated EC2 SSIS/application worker performs:

Execute dbo.APPOINTMENT_Claim_ExportBatch.
Retrieve the claimed batch using its batch_id.
Read payload_json from the outbox.
Generate the CSV file.
Preserve the original export column order.
Validate CSV escaping, date formatting, and null handling.
Upload the CSV to the approved S3 bucket.
Encrypt the object using SSE-KMS.
Publish an SQS message containing:

batch_id export_date file_name S3 object key

Connect to the analytics warehouse.
Replace the linked server INSERT with a parameterized application-managed database operation.
Insert the analytics summary.
Mark the export batch COMPLETED.

S3 DESTINATION:

s3://<approved-export-bucket>/analytics/appointments/

S3 RETENTION:

30 days, subject to approved healthcare retention requirements.

FAILURE HANDLING:

If processing fails:

Record the error.
Mark the batch FAILED.
Retry through a controlled worker process.
Do not create duplicate analytics records.
Use batch_id and export_date as idempotency keys.

The worker must also implement a stale PROCESSING batch recovery mechanism for crashed or disconnected workers.

SECURITY:

AWS Secrets Manager for credentials.
IAM roles with least-privilege access.
SSE-KMS encryption for S3.
TLS for database connections.
Private networking.
Restricted PHI access.
Centralized audit logging.

APPLICATION TEAM CHANGES:

The application team must replace the former linked server operation with an application-managed connection to the analytics warehouse.

The application must use parameterized SQL or a stored procedure and implement retry and duplicate protection.

*/

/*
SECTION 6 - SQL AGENT SCHEDULING REPLACEMENT

RDS execution: Amazon RDS SQL Server endpoint.

Scheduling: SQL Server Agent on the dedicated EC2 SSIS host.

Schedule: Daily at 01:00 UTC.

JOB STEPS:

Execute dbo.APPOINTMENT_Export_NightlyAnalytics on RDS.
Run the SSIS/application worker.
Generate the CSV.
Upload the file to S3.
Publish the SQS notification.
Load the analytics warehouse.
Update the outbox status.

RETRY: Two attempts, five-minute interval.

MONITORING: Datadog and CloudWatch.

The EC2 SQL Agent job must use a dedicated least-privilege database account.

*/

/*
SECTION 7 - ROLLBACK SCRIPT

IMPORTANT:

Execute this section ONLY on the original self-managed EC2 SQL Server environment.

This restores the original procedure and its dependencies.

It is not compatible with RDS.

The original SQL Agent job must also be restored or re-enabled on the source environment if required.

The rollback must be tested before production migration.

*/

/*

-- SOURCE EC2 ONLY

CREATE OR ALTER PROCEDURE dbo.APPOINTMENT_Export_NightlyAnalytics

@ExportDate DATETIME = NULL,

@OutputPath VARCHAR(500) = 'D:\SQLExports\Analytics\'


AS BEGIN

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF @ExportDate IS NULL
    SET @ExportDate =
        DATEADD(DAY, -1, CAST(GETDATE() AS DATE));

DECLARE @FileName VARCHAR(200);

DECLARE @FullPath VARCHAR(700);

DECLARE @CMD VARCHAR(2000);

DECLARE @RowCount INT;

DECLARE @LinkedServerQuery NVARCHAR(MAX);

SET @FileName =
    'appointments_' +
    CONVERT(VARCHAR(8), @ExportDate, 112) +
    '.csv';

SET @FullPath = @OutputPath + @FileName;

BEGIN TRY

    BEGIN TRANSACTION;

    IF OBJECT_ID('tempdb..#ExportStaging') IS NOT NULL
        DROP TABLE #ExportStaging;

    SELECT
        a.id AS appointment_id,
        a.appointment_date,
        a.duration_minutes,
        a.status,
        a.provider_id,
        p.last_name AS provider_name,
        p.specialty,
        a.location_id,
        a.created_at,
        a.cancelled_at

    INTO #ExportStaging

    FROM dbo.APPOINTMENT AS a

    INNER JOIN dbo.PROVIDER AS p
        ON a.provider_id = p.provider_id

    WHERE a.appointment_date >= @ExportDate

      AND a.appointment_date <
          DATEADD(DAY, 1, @ExportDate);

    SET @RowCount = @@ROWCOUNT;

    SET @CMD =
        'bcp "SELECT * FROM #ExportStaging" queryout "' +
        @FullPath +
        '" -c -t"," -T -S ' +
        @@SERVERNAME;

    EXEC master.dbo.xp_cmdshell
        @CMD,
        no_output = 1;

    DECLARE @FileExists INT;

    EXEC master.dbo.xp_fileexist
        @FullPath,
        @FileExists OUTPUT;

    IF @FileExists = 0
    BEGIN

        RAISERROR(
            'Export file was not created: %s',
            16,
            1,
            @FullPath
        );

    END;

    SET @LinkedServerQuery = '
        INSERT INTO [ANALYTICS-DW].AnalyticsDB.dbo.APPOINTMENT_DAILY_SUMMARY
        (
            export_date,
            total_appointments,
            cancelled_count,
            avg_duration,
            export_file,
            exported_at
        )
        VALUES
        (
            ''' + CONVERT(VARCHAR(10), @ExportDate, 120) + ''',
            ' + CAST(@RowCount AS VARCHAR) + ',
            (SELECT COUNT(*) FROM #ExportStaging WHERE status = ''cancelled''),
            (SELECT AVG(duration_minutes) FROM #ExportStaging WHERE status != ''cancelled''),
            ''' + @FileName + ''',
            GETDATE()
        )';

    EXEC (@LinkedServerQuery);

    INSERT INTO dbo.EXPORT_LOG
    (
        export_date,
        file_name,
        row_count,
        status,
        completed_at
    )

    VALUES
    (
        @ExportDate,
        @FileName,
        @RowCount,
        'SUCCESS',
        GETDATE()
    );

    SET @CMD =
        'forfiles /p "D:\SQLExports\Analytics" /m *.csv /d -30 /c "cmd /c del @file"';

    EXEC master.dbo.xp_cmdshell
        @CMD,
        no_output = 1;

    COMMIT TRANSACTION;

    DECLARE @Subject VARCHAR(200) =
        'Nightly Export Complete: ' + @FileName;

    DECLARE @Body VARCHAR(500) =
        'Exported ' +
        CAST(@RowCount AS VARCHAR) +
        ' rows for ' +
        CONVERT(VARCHAR(10), @ExportDate, 120);

    EXEC msdb.dbo.sp_send_dbmail

        @profile_name = 'DBA Notifications',

        @recipients = 'dba-team@company.com',

        @subject = @Subject,

        @body = @Body;

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    INSERT INTO dbo.EXPORT_LOG
    (
        export_date,
        file_name,
        row_count,
        status,
        error_message,
        completed_at
    )

    VALUES
    (
        @ExportDate,
        @FileName,
        0,
        'FAILED',
        ERROR_MESSAGE(),
        GETDATE()
    );

    DECLARE @ErrSubject VARCHAR(200) =
        'FAILED: Nightly Export ' +
        ISNULL(@FileName, 'unknown');

    DECLARE @ErrBody VARCHAR(1000) =
        'Error: ' + ERROR_MESSAGE();

    EXEC msdb.dbo.sp_send_dbmail

        @profile_name = 'DBA Notifications',

        @recipients = 'dba-team@company.com',

        @subject = @ErrSubject,

        @body = @ErrBody,

        @importance = 'High';

    THROW;

END CATCH;


END; GO

*/

/*
SECTION 8 - POST-DEPLOYMENT VALIDATION

DATABASE VALIDATION:

Confirm the outbox table exists.
Confirm the unique export-date constraint exists.
Confirm the refactored procedure exists.
Confirm the worker claim procedure exists.
Confirm the status update procedure exists.
Execute a test export date.
Verify appointment counts.
Verify cancelled appointment counts.
Verify average duration.
Verify JSON payload contents.

INTEGRATION VALIDATION:

Verify atomic batch claiming.
Verify duplicate processing is prevented.
Verify CSV formatting.
Verify S3 upload.
Verify KMS encryption.
Verify SQS message delivery.
Verify analytics warehouse insertion.
Verify failed batches can be retried.
Verify stale PROCESSING batches can be recovered.
Verify completed batches cannot be overwritten.

ROLLBACK VALIDATION:

Test the original procedure restoration on EC2.
Verify original SQL Agent scheduling.
Verify original linked server connectivity.
Confirm the original environment remains available until migration acceptance.

COMPLIANCE VALIDATION:

Verify PHI access restrictions.
Verify TLS connections.
Verify audit logging.
Verify S3 retention and encryption.
Verify IAM least-privilege permissions.

Production deployment requires approval from the DBA, application, analytics, and security teams.

=============================================================================== END OF TASK 4

*/

Task 1 — SQL Server to AWS RDS Migration Plan

Source: SQL Server 2016 Enterprise on EC2
Target: Amazon RDS for SQL Server 2022 Enterprise Edition, Multi-AZ
Compliance: HIPAA and HITRUST E1
Migration Method: Native SQL Server Backup and Restore using Amazon S3
Status: Proposed for technical review and approval

1. Edition Decision
Recommendation: SQL Server 2022 Enterprise Edition

I recommend migrating to Amazon RDS for SQL Server 2022 Enterprise Edition with Multi-AZ.

However, I would not select Enterprise Edition simply because the existing servers use it. The decision should be based on the features currently used by the production databases and whether those features justify the additional licensing cost.

The existing environment runs SQL Server 2016 Enterprise on two production EC2 instances. Before migration, I will review the database workload and identify any Enterprise-specific dependencies.

Technical Justification

The following features will be reviewed:

Always On Availability Groups: The existing environment uses an Availability Group. RDS Multi-AZ provides managed high availability, so AWS will manage the underlying replication and failover.
Online Index Operations: Review current index maintenance operations and confirm that the required functionality is supported by the selected RDS edition.
Resource Governor: Check whether production workloads depend on Resource Governor for workload management.
Data Compression: Review existing compressed tables and indexes and confirm compatibility with the target edition.
Table Partitioning: Identify partitioned tables and validate their compatibility with the selected RDS version.

Data compression and partitioning are also available in Standard Edition in supported SQL Server versions, so they are not sufficient reasons by themselves to select Enterprise Edition.

Cost Considerations

Enterprise Edition has higher licensing costs than Standard Edition.

I will review AWS licensing options, RDS instance sizing, and current resource utilization to determine whether the existing production capacity is still required.

I will also compare the current EC2 infrastructure costs against the proposed RDS Multi-AZ configuration.

Target SQL Server Version

I propose SQL Server 2022 Enterprise Edition rather than keeping SQL Server 2016.

SQL Server 2016 extended support ended on July 14, 2026. Moving to SQL Server 2022 provides a newer supported database platform.

Before selecting the target version, I will:

Review database compatibility levels.
Identify deprecated SQL Server features.
Test stored procedures, queries, and application dependencies.
Review SQL Agent jobs, linked servers, and SSIS dependencies.
Test restoring representative SQL Server 2016 database backups to SQL Server 2022.
Compare application performance and query execution plans.

The upgrade path and compatibility will be validated during the migration rehearsal.

Final Decision: Deploy Amazon RDS for SQL Server 2022 Enterprise Edition with Multi-AZ, subject to successful compatibility testing and confirmation that Enterprise features are required.

2. Migration Strategy
Selected Method: Native SQL Server Backup and Restore to Amazon S3

I recommend native SQL Server backup and restore for this migration.

Since both environments use SQL Server, this approach allows the databases to be migrated while preserving their existing database objects, indexes, stored procedures, constraints, and transactional data.

It also supports transaction-log restores, allowing the target database to remain synchronized with the source before production cutover.

Migration Process

Step 1 — Prepare the Source

Confirm that production databases use the FULL recovery model.
Review existing backup schedules.
Confirm the source database is healthy.
Identify the preferred backup replica within the existing Availability Group.
Verify that all databases have valid backup chains.

Step 2 — Full Database Backup

Take a full database backup from EC2-SQLPROD-01.
Verify the backup using RESTORE VERIFYONLY.
Perform a test restore to confirm backup integrity.
Upload the backup files to an encrypted Amazon S3 bucket.

Step 3 — Initial RDS Restore

Provision Amazon RDS for SQL Server 2022 Enterprise Edition.
Configure the native backup and restore option group.
Configure the required S3 integration and IAM permissions.
Restore the full backup to RDS.
Keep the database in NORECOVERY state so additional transaction logs can be applied.

Step 4 — Transaction-Log Synchronization

To keep the target database synchronized with the source:

Schedule transaction-log backups every five minutes.
Upload completed backup files to Amazon S3.
Track backup filenames, timestamps, and log sequence information.
Restore transaction-log backups to RDS in the correct sequence.
Keep the target database in NORECOVERY state.
Monitor backup and restore completion.
Investigate any missing or failed backup before continuing.

The full backup establishes the initial database state. Each subsequent transaction-log backup contains changes that must be applied in sequence.

The log chain must remain continuous. Missing log backups or restoring logs out of sequence will prevent the next log from being applied.

Differential backups can also be used, but if one is used, it must be restored after the full backup and before the subsequent transaction-log backups.

Step 5 — Final Cutover

During the approved maintenance window:

Stop application writes against the source database.
Disable scheduled ETL jobs and other database writers.
Take the final transaction-log backup.
Upload the final backup to S3.
Restore the final transaction log to RDS.
Recover the target database.
Validate database availability and critical records.
Redirect application connections to the RDS endpoint.
Run application smoke tests before enabling normal production activity.

The source Availability Group will remain operational until the migration is validated.

Proposed RPO and RTO
Metric Target
Synchronization RPO 5 minutes
Final cutover RPO 0 seconds
Planned migration RTO 60 minutes
Multi-AZ failover RTO Established through testing

The five-minute synchronization target is an operational objective. Actual lag will be monitored using backup completion and restore status.

The final cutover RPO is zero because application writes will be stopped before the final transaction-log backup.

The 60-minute RTO will be confirmed through a timed migration rehearsal.

3. Downtime Window and Cutover Plan
Proposed Downtime: 60 Minutes

The initial full database restore will be completed before the production migration window.

This reduces the work required during cutover and allows the final migration window to focus on synchronizing the last transactions and switching application connections.

Pre-Migration Preparation

Approximately 2–3 weeks before production migration:

Inventory all production databases, SQL Agent jobs, logins, permissions, and dependencies.
Review database sizes and storage requirements.
Provision RDS using Terraform.
Configure Multi-AZ, KMS encryption, networking, and security groups.
Configure S3 backup integration.
Configure CloudWatch and Datadog.
Perform a full backup and restore rehearsal.
Test application connectivity against RDS.
Review application compatibility.
Confirm rollback procedures with application owners.
Production Cutover
Time Activity
T-60 Confirm migration approval and readiness
T-45 Disable scheduled ETL jobs and application writers
T-35 Place applications into maintenance mode
T-30 Stop remaining source database writes
T-25 Take final transaction-log backup
T-20 Restore final transaction log to RDS
T-15 Recover target database and perform validation
T-10 Update application connection strings
T-5 Run application smoke tests
T Enable production writes against RDS
T+15 Validate critical clinical workflows
T+30 Confirm production stability

The initial restore must be completed before the maintenance window. The schedule will be adjusted based on actual rehearsal timings.

Rollback Plan

Rollback must account for transactions committed to RDS after production cutover.

The original EC2 environment will remain available for 7–14 days after migration, but it will not automatically be a valid rollback target once new production transactions have been committed to RDS.

Before production writes begin on RDS:

Stop the migration if a critical issue is identified.
Keep applications in maintenance mode.
Redirect application connections to the original EC2 environment.
Validate the source databases.
Resume production activity after approval.

After production writes begin on RDS:

Stop new application writes against RDS.
Identify all transactions committed after cutover.
Determine whether the issue can be resolved without returning to EC2.
If rollback is required, use a tested reverse-migration or transaction-reconciliation process.
Restore or reconcile the committed transactions on the original environment.
Compare critical transaction totals and records.
Validate database consistency.
Redirect application connections only after the original environment is confirmed consistent.
Obtain approval before resuming production activity.

Before cutover, I will design and test a reverse-migration procedure using supported RDS backup and transaction-log backup capabilities, or an application-level reconciliation process where appropriate.

I will not assume that RDS transaction logs can simply be restored to the original EC2 database without testing the recovery sequence.

If reverse synchronization is not reliable, the preferred approach will be to resolve the problem on RDS rather than risk losing committed clinical transactions.

4. SSIS Migration Strategy
Recommendation: Dedicated EC2 Windows Server SSIS Host

I recommend using a dedicated EC2 Windows Server for the initial migration of the 14 SSIS packages.

Amazon RDS for SQL Server does support SSIS on supported SQL Server versions and editions, including SQL Server 2022 Enterprise.

However, SSIS runs on the RDS database instance itself. This means ETL workloads can compete with production database workloads for CPU, memory, and storage resources.

The existing packages also need to be reviewed for file-system dependencies, custom components, scripts, and other external requirements.

Keeping SSIS on a dedicated EC2 host provides more control over the execution environment and keeps ETL resource consumption separate from the production database.

Target Architecture
Execution: Dedicated EC2 Windows Server with compatible SSIS runtime.
Scheduling: SQL Server Agent on the SSIS host.
Database Connectivity: Amazon RDS SQL Server endpoint.
File Storage: Amazon S3.
Credentials: AWS Secrets Manager.
Monitoring: Datadog and CloudWatch.
Migration Steps
Review all 14 SSIS packages and their dependencies.
Identify packages requiring local file access or third-party components.
Provision a dedicated Windows Server EC2 instance.
Install the compatible SSIS runtime.
Deploy the existing packages.
Migrate package configurations and environment variables.
Move credentials to AWS Secrets Manager.
Update database connection managers to use the RDS endpoint and TLS.
Replace local file dependencies with approved S3 integration or encrypted storage.
Recreate SQL Agent schedules and job dependencies.
Configure execution logging and failure notifications.
Test all packages using production-like data volumes.
Future Modernization

After the database migration is stable, I will evaluate whether suitable packages can move to the RDS SSIS option or AWS Glue.

The immediate priority is to keep all 14 existing ETL packages running without introducing unnecessary changes during the database migration.

5. SSRS Migration Strategy
Recommendation: Dedicated EC2 Windows Server SSRS Host

I recommend moving SSRS to a separate EC2 Windows Server instance.

The existing SSRS environment serves 23 operational reports used by clinical staff daily.

Keeping SSRS during the initial migration will reduce reporting disruption and avoid requiring clinical users to learn a new reporting platform at the same time as the database migration.

Migration Steps
Review all 23 reports, subscriptions, schedules, and shared data sources.
Back up report definitions and SSRS encryption keys.
Export report definitions as RDL files.
Provision a dedicated EC2 Windows Server for SSRS.
Configure the report server databases using a supported migration approach.
Recreate shared data sources and credentials.
Deploy the existing reports.
Configure Active Directory authentication and role-based access.
Test report execution, subscriptions, and database connectivity.
Have clinical users validate the reports.

SSRS catalog database compatibility and encryption key restoration will be tested before production migration.

Future Reporting Improvements

Once the environment is stable, I will evaluate QuickSight or Power BI for management dashboards.

SSRS will remain available for operational paginated reports until a replacement has been tested and approved.

All reporting changes involving PHI will go through security and compliance review.

6. Security and Compliance

Security controls must be implemented before production data is moved to AWS.

The database environment must meet HIPAA and HITRUST E1 requirements, particularly around encryption, access control, and audit logging.

Encryption at Rest
Enable RDS storage encryption using a customer-managed AWS KMS key.
Encrypt S3 backup files using SSE-KMS.
Enable S3 versioning.
Restrict KMS permissions through IAM policies.
Document key rotation and recovery procedures.
Encryption in Transit
Enforce TLS for SQL Server connections.
Validate server certificates.
Require encryption and certificate validation in application connection strings.
Keep RDS in private subnets.
Restrict database access through security groups.
Auditing

Configure:

SQL Server Audit for database activity.
RDS audit log publication to CloudWatch Logs.
CloudTrail for AWS account and API activity.
Centralized S3 storage for audit records.
Restricted access to audit logs.
HIPAA and HITRUST Controls
Apply least-privilege IAM permissions.
Restrict PHI access to authorized users.
Enable encryption at rest and in transit.
Centralize audit logging.
Maintain documented backup and recovery procedures.
Establish incident response procedures.
Verify AWS Business Associate Agreement coverage and service eligibility for every AWS service handling PHI.
7. Monitoring and Alerting
Recommendation: Amazon CloudWatch with Datadog Integration

I recommend using Amazon CloudWatch integrated with Datadog to monitor the RDS environment.

CloudWatch will collect RDS metrics and AWS infrastructure events. Datadog will provide centralized dashboards, performance monitoring, and operational alerts.

Monitoring Configuration
Metric Alert Threshold
CPU utilization Sustained above 80%
Free storage Below 20%
Database connections Approaching configured capacity
Read/write latency Above established baseline
Multi-AZ failover Unexpected failover
Backup failures Any failed backup
SQL Audit logs Missing audit events
Database availability Connectivity failure
SSIS execution Package failure or missed schedule
SSRS availability Report server unavailable
Implementation Steps
Enable RDS monitoring through CloudWatch.
Configure CloudWatch alarms for important database metrics.
Publish SQL Server audit logs to CloudWatch Logs.
Integrate CloudWatch monitoring with Datadog.
Create Datadog dashboards for database health and performance.
Configure alerts for CPU, storage, latency, connectivity, and failover events.
Set up notifications for critical incidents.
Establish normal performance baselines before production cutover.

The objective is to identify database issues early, monitor production performance, and make sure the DBA team is notified when something requires attention.

8. Terraform and Flyway Deployment Strategy
Terraform

Terraform will manage the AWS infrastructure required for the migration.

Resources will include:

RDS instances and Multi-AZ configuration.
DB subnet groups.
Security groups.
KMS keys and policies.
S3 buckets.
IAM roles.
Parameter groups and option groups.
CloudWatch alarms.
Secrets Manager resources.

Terraform state will use encrypted remote storage with restricted access and state locking.

All production infrastructure changes will require peer review and an approved deployment plan.

Flyway Through Octopus Deploy

Flyway will remain the database schema deployment tool.

The existing deployment standards will continue to apply:

All DDL must be idempotent.
No SELECT *.
No cursors.
No triggers.
Explicit column lists.
BEGIN TRY / BEGIN CATCH error handling.
SET XACT_ABORT ON where appropriate.
No exclusive table locks on production tables during deployments.
Expand-and-Contract Deployment

Database changes will follow an expand-and-contract approach.

Add backward-compatible nullable columns or new database structures.
Deploy application changes that support both old and new structures.
Backfill data in controlled batches.
Validate data consistency.
Switch application usage to the new structures.
Remove obsolete structures in a later deployment.

Online index operations will be used where supported by the selected RDS edition and engine version.

9. Risk Register — Top 5 Risks and Mitigation
1. Data Loss During Migration

Risk:

Important healthcare data could be lost during backup, transfer, or restore.
Transaction logs may be restored in the wrong sequence.
Source and target databases could become inconsistent.

Mitigation:

Take full database backups before migration.
Schedule transaction-log backups every five minutes.
Track backup files and log sequence information.
Verify backup integrity before restoring to RDS.
Compare critical records between source and target.
Confirm that the final transaction log has been restored before cutover.
2. Production Downtime

Risk:

Migration may take longer than the planned 60-minute window.
Clinical applications may become unavailable.
Healthcare staff may not be able to access patient information.

Mitigation:

Complete the initial database restore before cutover.
Perform a timed migration rehearsal.
Schedule migration during an approved maintenance window.
Notify application teams and clinical stakeholders.
Prepare and test a rollback plan.
3. Application Compatibility Issues

Risk:

Existing applications may not work correctly with RDS.
Stored procedures or SQL queries may behave differently.
Database connection strings and authentication may need changes.

Mitigation:

Review application dependencies before migration.
Test stored procedures, queries, and database objects.
Update application connection strings to use the RDS endpoint.
Perform integration and regression testing.
Validate critical clinical workflows before production approval.
4. SSIS and SSRS Migration Failures

Risk:

Existing SSIS packages may fail after migration.
Scheduled ETL jobs may stop running.
Clinical staff may lose access to operational reports.

Mitigation:

Use a dedicated EC2 Windows Server for the initial SSIS migration.
Test all 14 SSIS packages.
Verify SQL Agent schedules and package configurations.
Move SSRS to a dedicated EC2 Windows Server.
Test all 23 operational reports, subscriptions, and data sources.
Obtain approval from clinical users before completing migration.
5. Security and Compliance Issues

Risk:

Patient information could be exposed during migration.
Unauthorized users could access sensitive healthcare data.
Audit logs may be missing or incomplete.
Encryption requirements may not be configured correctly.

Mitigation:

Enable AWS KMS encryption for RDS storage.
Encrypt S3 backups using SSE-KMS.
Enforce TLS for database connections.
Use IAM roles and least-privilege access.
Enable SQL Server Audit and CloudTrail.
Send audit logs to CloudWatch.
Verify HIPAA and HITRUST requirements before production cutover.

References
AWS — Amazon RDS for SQL Server: https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_SQLServer.html
AWS — SQL Server Version Support: https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/SQLServer.Concepts.General.VersionSupport.html
AWS — Native SQL Server Backup and Restore: https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/SQLServer.Procedural.Importing.html
AWS — SQL Server Multi-AZ Deployments: https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_SQLServerMultiAZ.html
AWS — SSIS Support on RDS for SQL Server: https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Appendix.SQLServer.Options.SSIS.html

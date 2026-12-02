Task 5 – Team Mentoring & Documentation
Runbook: How to Apply a Parameter Group Change That Requires a Reboot on Amazon RDS for SQL Server

Platform: Amazon RDS for Microsoft SQL Server
Audience: Junior Database Administrators
Estimated execution time: 20–30 minutes, excluding the maintenance window
Risk: Medium to High
Access required: AWS Console or AWS CLI access and SQL Server connectivity

1. Purpose

This runbook explains how to make a parameter group change on an Amazon RDS SQL Server instance when the change requires a reboot.

The intended audience is DBAs who already understand SQL Server but are new to AWS.

On an on-premises SQL Server, we normally connect to the Windows server and make configuration changes directly. With Amazon RDS, AWS manages the underlying infrastructure, so we use the AWS Console or AWS CLI to manage database settings and instance operations.

The goal is to make the change safely, understand when a reboot is required, and confirm that everything is working afterward.

By following this runbook, a junior DBA should be able to:

Locate the correct RDS SQL Server instance.
Identify its associated parameter group.
Understand the difference between static and dynamic parameters.
Change a parameter using the AWS Console or CLI.
Reboot the database when required.
Confirm the new setting has taken effect.
Troubleshoot common problems and know when to ask for help.
2. Understanding the AWS terminology

Before starting, there are a few AWS terms worth understanding.

Amazon RDS: AWS service that manages databases such as SQL Server. AWS takes care of the underlying infrastructure, backups, and other managed database operations.
DB Instance: The SQL Server instance hosted in AWS. Think of it as the database server we would normally manage on-premises.
DB Parameter Group: A collection of database configuration settings. It is similar to managing SQL Server configuration settings, except that AWS controls how these settings are applied.
Parameter Group Family: Defines which SQL Server engine version and edition a parameter group supports. The parameter group must be compatible with the database instance.
Static Parameter: A setting that requires a database reboot before the new value takes effect.
Dynamic Parameter: A setting that can take effect without restarting the database.
Pending-reboot: A status indicating that a parameter change has been saved but has not yet been applied through a reboot.
Availability Zone (AZ): A separate physical location within an AWS region where database infrastructure runs.
Multi-AZ: An RDS configuration that maintains a standby database in another Availability Zone to improve availability.
IAM: AWS security service that controls who can access AWS resources and what actions they are allowed to perform.
AWS CLI: A command-line tool that allows us to manage AWS services without using the Console.

One important thing to remember is that making a change to a parameter group does not always mean the running SQL Server instance has picked it up. Static parameters need a reboot before they become active.

3. Before making any changes

I would never start changing production database settings without first confirming exactly which instance I am working on and what the impact will be.

Access and permissions

Make sure you have:

Access to the correct AWS account.
Access to the AWS region where the database is running.
Permission to view and modify RDS parameter groups.
Permission to reboot the target RDS instance.
SQL Server credentials for validation after the change.
AWS CLI installed and configured if using command-line instructions.
Change preparation

Before proceeding:

Confirm the change has been approved.
Identify the correct SQL Server instance.
Confirm the parameter that needs to change.
Record the current parameter value.
Identify all instances using the parameter group.
Confirm whether the parameter is static or dynamic.
Check whether the instance is Single-AZ or Multi-AZ.
Agree on a maintenance window with the application team.
Confirm that the backup and recovery arrangements are in place.
Notify anyone who could be affected by the reboot.

Important: Do not reboot a production database without an approved change and an agreed maintenance window.

4. Step 1 – Locate the RDS SQL Server instance

First, we need to identify the correct database and understand its current configuration.

AWS Console steps
Sign in to the AWS Management Console.
Search for RDS and open Amazon RDS.
Check the region selector in the top-right corner and select the region where the database is hosted.
Select Databases from the left-hand navigation.
Find and select the SQL Server instance.
Open the Configuration tab.
Record the following information:
DB instance identifier.
SQL Server engine and version.
DB instance class.
DB parameter group name.
Parameter group status.
Multi-AZ configuration.
Database endpoint.
Confirm the instance status is available.
AWS CLI steps

First, confirm which AWS account you are connected to:

bash
aws sts get-caller-identity


Set the region and database identifier:

bash
export AWS_REGION="us-east-1"
export DB_INSTANCE="production-sqlserver"


These are example values and should be replaced with the actual environment details.

Retrieve the database configuration:

bash
aws rds describe-db-instances \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$AWS_REGION" \
  --query 'DBInstances[0].{
    Identifier:DBInstanceIdentifier,
    Engine:Engine,
    EngineVersion:EngineVersion,
    Status:DBInstanceStatus,
    ParameterGroups:DBParameterGroups,
    MultiAZ:MultiAZ,
    Endpoint:Endpoint.Address,
    Class:DBInstanceClass
  }'


Check that the output matches the database you intend to modify.

At this point, the database should be available, and you should have the correct parameter group name recorded.

If anything does not match, stop and confirm the correct environment before continuing.

5. Step 2 – Find and check the parameter group

Once we have identified the database, the next step is to inspect its parameter group.

AWS Console steps
Open the RDS Console.
Select Parameter groups from the left-hand navigation.
Search for the parameter group associated with your database.
Select the parameter group.
Confirm that the parameter group family matches the SQL Server engine version and edition.
Find the parameter that needs to be changed.
Check its current value.
Check whether its Apply type is static or dynamic.
Record the existing value so it can be restored if necessary.

If the instance is using an AWS default parameter group, it cannot be edited directly. An appropriate customer-created parameter group must be created and associated with the instance through an approved change.

AWS CLI steps

Set the parameter group name:

bash
export PARAM_GROUP="production-sqlserver-custom"


Check the parameter group:

bash
aws rds describe-db-parameter-groups \
  --db-parameter-group-name "$PARAM_GROUP" \
  --region "$AWS_REGION"


List its parameters:

bash
aws rds describe-db-parameters \
  --db-parameter-group-name "$PARAM_GROUP" \
  --region "$AWS_REGION" \
  --query 'Parameters[].{
    Name:ParameterName,
    Value:ParameterValue,
    ApplyType:ApplyType,
    Modifiable:IsModifiable,
    Source:Source
  }' \
  --output table


To check a specific parameter:

bash
aws rds describe-db-parameters \
  --db-parameter-group-name "$PARAM_GROUP" \
  --region "$AWS_REGION" \
  --query "Parameters[?ParameterName=='PARAMETER_NAME']"


Replace PARAMETER_NAME with the actual parameter name.

Before moving forward, make sure the parameter is modifiable and confirm that it is static.

6. Step 3 – Make the parameter change

Once we have confirmed the correct parameter group and recorded the existing value, we can make the change.

AWS Console steps
Open RDS → Parameter groups.
Select the correct customer-created parameter group.
Choose Parameter group actions.
Select Edit.
Locate the parameter you need to change.
Enter the new approved value.
Double-check the parameter name and value.
Select Save changes.
Return to the parameter group details.
Confirm that the new value has been saved.

Saving the change does not necessarily mean it is active in SQL Server. Because this is a static parameter, we still need to reboot the database.

AWS CLI steps

Use the following command to modify the parameter:

bash
aws rds modify-db-parameter-group \
  --db-parameter-group-name "$PARAM_GROUP" \
  --region "$AWS_REGION" \
  --parameters \
  "ParameterName=PARAMETER_NAME,ParameterValue=NEW_VALUE,ApplyMethod=pending-reboot"


Replace the example parameter name and value with the approved settings.

For static parameters, pending-reboot tells RDS to apply the setting after the database is restarted.

Note: RDS for SQL Server does not support pending-reboot for dynamic parameters. Dynamic parameters should use ApplyMethod=immediate where supported.

Check the parameter group again:

bash
aws rds describe-db-parameters \
  --db-parameter-group-name "$PARAM_GROUP" \
  --region "$AWS_REGION" \
  --source user


Confirm that the new value is present.

7. Step 4 – Check the database before rebooting

Before restarting the instance, I would carry out a few final checks.

The reboot will interrupt database connections, so we need to make sure the application team is aware and that the timing has been agreed.

Check the following:

The change has been approved.
The maintenance window is active.
Application owners have been notified.
No critical batch jobs or deployments are running.
The database is healthy.
The correct parameter group is being modified.
The expected downtime is understood.

Run the following CLI command to check the instance:

bash
aws rds describe-db-instances \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$AWS_REGION" \
  --query 'DBInstances[0].{
    Status:DBInstanceStatus,
    ParameterGroups:DBParameterGroups,
    MultiAZ:MultiAZ
  }'


Look for the parameter group status:

pending-reboot

This confirms that a reboot is needed to apply the static parameter change.

One thing worth remembering is that a pending-reboot status does not mean AWS will automatically restart the instance during the next maintenance window. We need to plan and initiate the reboot ourselves.

8. Step 5 – Reboot the RDS SQL Server instance

Once everything has been checked and approved, we can restart the database.

This is the point where the application may temporarily lose its connection to SQL Server.

For Multi-AZ deployments, understand the expected failover behavior before proceeding. Do not assume that a reboot is risk-free simply because the database has a standby.

AWS Console steps
Open the RDS Console.
Select Databases.
Select the correct SQL Server instance.
Double-check the DB instance identifier.
Select Actions.
Choose Reboot.
Review the confirmation screen.
Do not select a failover option unless it is part of the approved change.
Confirm the reboot.
Return to the Databases page.
Monitor the instance status.

The status should normally move through the following stages:

available → rebooting → available

Wait for the instance to return to available before attempting the SQL Server validation.

AWS CLI steps

Run the reboot command:

bash
aws rds reboot-db-instance \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$AWS_REGION"


Wait for the instance to become available:

bash
aws rds wait db-instance-available \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$AWS_REGION"


Check the final status:

bash
aws rds describe-db-instances \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$AWS_REGION" \
  --query 'DBInstances[0].{
    Identifier:DBInstanceIdentifier,
    Status:DBInstanceStatus,
    ParameterGroups:DBParameterGroups
  }'


The expected result is:

Instance status: available.
Parameter group status: in-sync.

Do not repeatedly issue reboot commands if the database takes longer than expected. Check the instance status and RDS events first.

9. Step 6 – Validate the change

Getting the database back to available does not automatically mean the change was successful.

I would validate the change from both the AWS side and the SQL Server side.

9.1 Check the parameter group status

In the AWS Console:

Open RDS → Databases.
Select the database.
Open the Configuration tab.
Find the DB parameter group section.
Confirm the status is in-sync.

Using the CLI:

bash
aws rds describe-db-instances \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$AWS_REGION" \
  --query 'DBInstances[0].DBParameterGroups'


Expected result:

json
[
  {
    "DBParameterGroupName": "production-sqlserver-custom",
    "ParameterApplyStatus": "in-sync"
  }
]


The parameter group name is only an example.

9.2 Check the configured parameter value

Run:

bash
aws rds describe-db-parameters \
  --db-parameter-group-name "$PARAM_GROUP" \
  --region "$AWS_REGION" \
  --query "Parameters[?ParameterName=='PARAMETER_NAME']"


Make sure the displayed value matches the approved change.

9.3 Connect to SQL Server

Open SSMS and connect using the RDS endpoint.

Once connected, check that SQL Server is responding:

sql
SELECT
    @@SERVERNAME AS ServerName,
    @@VERSION AS SQLServerVersion;


Check the database states:

sql
SELECT
    name,
    state_desc,
    user_access_desc
FROM sys.databases
ORDER BY name;


The expected result is that all required databases are online and accessible.

9.4 Confirm the effective SQL Server setting

If the AWS parameter maps to a SQL Server configuration setting, validate the actual running value.

For example, for MAXDOP:

sql
SELECT
    name,
    value AS ConfiguredValue,
    value_in_use AS EffectiveValue
FROM sys.configurations
WHERE name = 'max degree of parallelism';


Compare the effective value against the approved configuration.

Not every RDS parameter maps directly to sys.configurations, so use the appropriate AWS or SQL Server validation method for the setting being changed.

9.5 Check application connectivity

Contact the application team and ask them to confirm that:

Applications can connect to SQL Server.
Normal transactions are completing successfully.
No unexpected connection timeouts are occurring.
Scheduled jobs and integrations are working.
No new application errors have appeared.
9.6 Check CloudWatch metrics

AWS CloudWatch provides database performance metrics without requiring access to the underlying Windows server.

To review the metrics:

Open CloudWatch in the AWS Console.
Select Metrics.
Open the RDS metrics.
Select the target DB instance.
Review the following:
Metric What to look for
CPUUtilization CPU should return to its normal range
DatabaseConnections Application connections should recover
FreeStorageSpace Confirm there is sufficient available storage
FreeableMemory Check for unexpected memory pressure
ReadLatency Check read performance
WriteLatency Check write performance

Compare the results against the normal baseline rather than relying on a single metric value.

Final validation checklist
Database status is available.
Parameter group status is in-sync.
New parameter value is saved.
Effective setting is correct where independently verifiable.
SQL Server connection works.
Required databases are online.
Application connectivity is restored.
No unexpected errors are reported.
Monitoring looks healthy.
Change ticket has been updated.

Once these checks pass, the change can be marked as successful.

10. What can go wrong?

There are a few common issues that can occur when changing RDS parameter groups.

The important thing is not to rush into making additional changes. First identify what went wrong, check the available evidence, and then decide whether to recover or escalate.

Problem Possible reason What to do
Cannot edit the parameter group Using an AWS default parameter group Create a compatible custom parameter group and plan its association
Parameter modification fails Invalid value or insufficient permissions Check the valid parameter range and IAM permissions
Wrong parameter group family Parameter group does not match the SQL Server engine version or edition Identify the correct family and use a compatible group
Parameter still shows pending-reboot Instance has not completed a reboot Check the instance status and reboot through the approved process
Reboot takes longer than expected Database recovery or infrastructure activity Check RDS events and contact the senior DBA if recovery is delayed
Database becomes unavailable SQL Server startup or infrastructure issue Check RDS events and escalate to Cloud Operations
Application cannot reconnect Connection pools have not recovered or application connectivity is affected Contact application support and check endpoint connectivity
Wrong parameter value applied Incorrect value entered during the change Restore the previous value and arrange an approved rollback
Other databases are affected Multiple instances share the same parameter group Identify affected instances and notify their owners
Parameter does not appear to have taken effect Wrong group, unsupported parameter mapping, or incorrect effective setting Verify the association and inspect the effective configuration
Rollback procedure

If the new parameter causes an issue, the first step is to understand the impact.

I would not immediately restore the database or start making unrelated configuration changes.

Step 1 – Investigate

Check whether the database is available.
Review recent RDS events.
Check whether the problem started immediately after the change.
Identify which applications or databases are affected.
Contact the senior DBA if the cause is unclear.

Step 2 – Restore the previous parameter value

Use the AWS Console:

Open RDS.
Select Parameter groups.
Select the affected custom parameter group.
Choose Edit.
Enter the previously recorded parameter value.
Save the change.

Alternatively, use the CLI:

bash
aws rds modify-db-parameter-group \
  --db-parameter-group-name "$PARAM_GROUP" \
  --region "$AWS_REGION" \
  --parameters \
  "ParameterName=PARAMETER_NAME,ParameterValue=PREVIOUS_VALUE,ApplyMethod=pending-reboot"


This example is for a static parameter. For a dynamic parameter, use the supported immediate application method instead.

Step 3 – Reboot to apply the rollback

After approval:

bash
aws rds reboot-db-instance \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$AWS_REGION"


Wait for the database to return:

bash
aws rds wait db-instance-available \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$AWS_REGION"


Step 4 – Validate

Confirm the instance is available.
Confirm the parameter group is in-sync.
Check that the previous parameter value is active.
Test SQL Server connectivity.
Confirm the applications are working.
Update the change ticket.

A parameter rollback changes the configuration back to its previous value. It does not restore database data.

A database snapshot restore is a separate recovery operation and should only be considered if there is a genuine data recovery requirement.

If the parameter group is shared by multiple instances, assess the impact on every associated instance before making another change.

11. When to escalate

As a junior DBA, it is important to know when to stop and ask for help rather than making the situation worse.

I would use the following decision process.

Decision tree
text
START
  |
  v
Are you working on the correct AWS account,
region and SQL Server instance?
  |
  +-- NO --> STOP.
  |          Confirm the correct environment.
  |
  +-- YES
       |
       v
Is the parameter group compatible
with the SQL Server instance?
       |
       +-- NO --> STOP.
       |          Contact the senior DBA.
       |
       +-- YES
            |
            v
Is the parameter supported and modifiable?
            |
            +-- NO --> Check AWS parameter
            |          documentation.
            |          Escalate if unsupported.
            |
            +-- YES
                 |
                 v
Was the parameter value saved successfully?
                 |
                 +-- NO --> Check permissions,
                 |          parameter name and value.
                 |
                 +-- YES
                      |
                      v
Has the reboot been approved?
                      |
                      +-- NO --> Do not reboot.
                      |          Reschedule the change.
                      |
                      +-- YES
                           |
                           v
Did the database return to available?
                           |
                           +-- NO --> Check RDS events.
                           |          Contact senior DBA
                           |          and Cloud Operations.
                           |
                           +-- YES
                                |
                                v
Is the parameter group in-sync?
                                |
                                +-- NO --> Check the
                                |          parameter group
                                |          association and
                                |          reboot status.
                                |
                                +-- YES
                                     |
                                     v
Are SQL Server and application
validation checks successful?
                                     |
                                     +-- NO --> Investigate.
                                     |          Discuss rollback
                                     |          with senior DBA.
                                     |
                                     +-- YES
                                          |
                                          v
                                      SUCCESS
                                          |
                                          v
                                      Update change ticket,
                                      document results and
                                      notify stakeholders.

Who should I contact?
Situation Team to contact
Not sure which AWS account, region or instance to use Senior DBA / Cloud Operations
Parameter is unsupported or cannot be modified Senior DBA
AWS permissions are insufficient IAM / Cloud Security team
Database does not come back after reboot Senior DBA / Cloud Operations
Multi-AZ failover or connectivity problems Cloud Operations / Network team
Application cannot reconnect Application Support
Performance gets worse after the change Senior DBA / Performance Engineering
Rollback does not resolve the problem Senior DBA / AWS Support
Suspected AWS infrastructure issue Cloud Operations / AWS Support

When escalating, provide as much information as possible so the next person does not have to start the investigation from scratch.

I would include:

AWS account and region.
DB instance identifier.
SQL Server engine version.
Parameter group name.
Parameter name.
Previous and new parameter values.
Change ticket number.
Time the reboot started.
Current database status.
Any relevant RDS events.
CLI output and validation results.
Application impact.

My rule would be: If the database is unavailable, the wrong configuration has been applied, or the issue is affecting production applications, stop making changes and escalate.

12. Change documentation

Once the operation is complete, update the change ticket.

I would record the following information:

Field Details
Change ticket Approved change reference
AWS account and region Target environment
DB instance RDS instance identifier
SQL Server version Engine version
Parameter group Parameter group name
Parameter changed Parameter name
Previous value Original value
New value Approved value
Change time Date and time
Reboot time Date and time
Completion time Date and time
Final status Successful / Rolled back / Escalated
Validation SQL Server and application checks
DBA Person who performed the change
Reviewer Senior DBA or approver

Attach relevant screenshots or CLI output as evidence.

Do not include passwords, access keys, or other sensitive information in the change ticket.

13. Things to remember

A few points I would want a junior DBA to take away from this procedure:

RDS is a managed service. We do not need direct Windows Server access to manage supported database parameters.
Always check the parameter group before making a change.
Static and dynamic parameters behave differently.
Saving a parameter change does not necessarily mean it has taken effect.
Static parameter changes require a reboot.
A production reboot should always be treated as a planned maintenance activity.
Always validate the database from both AWS and SQL Server.
Check application connectivity, not just the database status.
Record the previous parameter value before changing anything.
If something goes wrong, investigate first and escalate when necessary.
14. AWS documentation and useful references

The following AWS documentation should be used when carrying out this procedure:

Modifying parameters in a DB parameter group
Overview of DB parameter groups
Rebooting an RDS DB instance
Associating a DB parameter group with a DB instance
AWS CLI – modify-db-parameter-group
AWS CLI – reboot-db-instance
15. Mentoring and knowledge transfer

Since this procedure will also be used to train two junior DBAs, I would not just give them the document and expect them to follow it without understanding what they are doing.

I would walk them through the process in a non-production environment first.

I would ask each DBA to:

Locate an RDS SQL Server instance in the AWS Console.
Identify its parameter group and engine version.
Explain the difference between static and dynamic parameters.
Find a parameter and check its Apply type using the CLI.
Explain why a reboot is required for a static parameter.
Demonstrate how to check the instance status.
Explain how they would validate the change in SSMS.
Walk through the rollback procedure.
Explain when they would escalate an issue.

I would also ask them to explain what they would do if the database did not come back after a reboot.

The idea is to make sure they understand the process and the potential impact, rather than simply copying commands from a runbook.

End of runbook

# Task 2 — Cost Optimization

## 1. Objective

The objective is to reduce the monthly operating cost of the existing SQL Server environment by at least 30% while maintaining performance, availability, security, and business continuity.

The current environment runs SQL Server 2016 Enterprise on Amazon EC2. The proposed target architecture uses Amazon RDS for SQL Server 2022 Enterprise with Multi-AZ deployment, supported by dedicated EC2 instances for SSIS and SSRS.

**Target AWS Region:** `us-east-1`  
**Cost Reduction Goal:** At least 30%

## 2. Current Environment

The existing environment consists of SQL Server 2016 Enterprise running on two production EC2 instances.

| Cost Component | Monthly Cost |
|---|---:|
| EC2 compute and SQL Server licensing | $12,643.60 |
| Storage | $407.68 |
| **Total Monthly Cost** | **$13,051.28** |

**Current Annual Cost:** $156,615.36

## 3. Proposed Optimized Architecture

The proposed architecture moves the database workload to Amazon RDS for SQL Server 2022 Enterprise using a Multi-AZ deployment.

### Database Layer
- Replace the two production EC2 database instances with Amazon RDS SQL Server 2022 Enterprise.
- Use a `db.r6i.4xlarge` instance with Multi-AZ deployment.
- Allocate 1,500 GiB of GP3 storage.
- Enable AWS KMS encryption.
- Deploy the database within private subnets.
- Retain SQL Server Enterprise initially to minimize migration risk and maintain compatibility with existing features.

### SSIS and SSRS Layer
- Run SSIS on a dedicated Windows EC2 instance.
- Run SSRS on a separate dedicated Windows EC2 instance.
- Keep integration and reporting workloads separate from the database server to improve workload isolation and simplify resource management.

### Future Optimization
After migration, evaluate whether SQL Server Standard Edition can support the application's requirements. This assessment should include feature dependencies, performance requirements, and licensing considerations before making any edition changes.

## 4. Proposed Monthly Cost Breakdown

| Component | Monthly Cost |
|---|---:|
| Amazon RDS SQL Server Enterprise | $6,834.22 |
| Dedicated SSIS EC2 instance | $1,337.36 |
| Dedicated SSRS EC2 instance | $1,337.36 |
| RDS storage | $345.00 |
| Supporting storage | $128.00 |
| Backup costs | $100.00 |
| **Total Proposed Monthly Cost** | **$10,081.94** |

## 5. Cost Savings Analysis

| Metric | Amount |
|---|---:|
| Current monthly cost | $13,051.28 |
| Proposed monthly cost | $10,081.94 |
| Monthly savings | $2,969.34 |
| Annual savings | $35,632.08 |
| Cost reduction | 22.75% |

The proposed architecture reduces estimated monthly spending by approximately **22.75%**.

The 30% reduction target requires a monthly cost of no more than **$9,135.90**. An additional estimated **$946.04 in monthly savings** is therefore needed to meet the target.

## 6. Additional Cost Optimization Recommendations

The following actions can help close the remaining savings gap:

### Reserved Instances
Evaluate Reserved Instance pricing for eligible RDS and EC2 workloads. One-year or three-year commitments may reduce compute costs when workload requirements are stable.

### Storage Optimization
- Review actual database storage utilization before finalizing allocated capacity.
- Monitor storage growth and unused capacity.
- Evaluate backup retention requirements.
- Review supporting storage for unused or oversized volumes.

### SQL Server Edition Assessment
Evaluate the possibility of moving from Enterprise to Standard Edition after confirming that application dependencies and required SQL Server features are supported. This could provide additional licensing savings, subject to workload and compatibility testing.

### Workload Optimization
- Review CPU and memory utilization.
- Identify underutilized EC2 resources.
- Schedule non-production workloads to stop outside business hours where appropriate.
- Monitor SSIS and SSRS resource consumption and right-size instances based on observed usage.

## 7. Risks and Considerations

| Risk | Mitigation |
|---|---|
| SQL Server feature incompatibility | Complete an Enterprise feature assessment before migration. |
| Performance changes after migration | Conduct load testing and baseline comparisons. |
| Migration downtime | Develop and test a migration and rollback plan. |
| Unexpected AWS costs | Monitor usage through AWS Cost Explorer and CloudWatch. |
| Insufficient storage capacity | Monitor storage utilization and growth trends. |
| Reporting or integration disruption | Validate SSIS packages and SSRS reports before production cutover. |

## 8. Monitoring and Cost Governance

After migration, use AWS Cost Explorer and AWS CloudWatch to monitor spending and resource utilization.

Recommended practices include:
- Establish monthly cost reviews.
- Configure AWS Budgets and cost alerts.
- Monitor RDS CPU, memory, storage, and database connections.
- Monitor EC2 CPU and memory utilization for SSIS and SSRS.
- Review backup storage and retention costs.
- Reassess instance sizing based on actual workload performance.

## 9. Final Recommendation

The recommended approach is to migrate the existing SQL Server 2016 Enterprise environment to Amazon RDS SQL Server 2022 Enterprise using Multi-AZ deployment, while maintaining dedicated EC2 instances for SSIS and SSRS.

The estimated architecture reduces monthly costs from **$13,051.28 to $10,081.94**, generating approximately **$2,969.34 in monthly savings**, or **22.75%**.

Although this initial design does not fully achieve the 30% reduction target, it provides a practical starting point while preserving Enterprise functionality and availability. Additional savings should be pursued through Reserved Instance pricing, storage optimization, resource right-sizing, and a future SQL Server Standard Edition assessment.

The 30% target should be treated as a goal requiring further validation rather than a guaranteed outcome. Final savings will depend on actual AWS pricing, licensing eligibility, workload utilization, and the results of post-migration optimization.

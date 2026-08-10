# observability

The block that closes the loop: the other blocks *produce* audit evidence and findings;
this one makes sure **a human hears about the ones that matter**. Without it,
§164.308(a)(1)(ii)(D) activity review depends on somebody remembering to open consoles.

- **CloudTrail → CloudWatch Logs delivery surface** — a CMK-encrypted log group and
  delivery role that the `baseline` block's trail consumes (wired through your root
  module, flat as always).
- **Ten CIS-style metric filters + alarms** over trail events, each annotated with its
  citation in `main.tf`: unauthorized API calls, root account usage, console sign-in
  without MFA, auth failures, IAM policy changes, trail tampering, CMK
  disabling/deletion, bucket policy changes, security-group and route/VPC mutations.
- **An encrypted SNS alert topic** that CloudWatch alarms and EventBridge publish to;
  optionally subscribe an email, or wire your pager/chat integration to `sns_topic_arn`.
- **Findings routing**: GuardDuty (severity ≥ threshold, default high) and Security Hub
  (CRITICAL/HIGH, active) findings land on the same topic via EventBridge.
- **A watchdog on the watchdog** (`enable_trail_delivery_alarm`, on by default) — every
  alarm above reads the trail log group, so if nothing is delivering into it they all sit
  green while covering nothing. That is the failure mode of forgetting to wire
  `baseline`'s `cloudtrail_cloudwatch_logs_*` inputs to this block's outputs, and no
  other check can catch it: this module cannot see the trail. The alarm watches
  `IncomingLogEvents` with `treat_missing_data = "breaching"`, so "no metric at all" —
  the never-wired case — fires. It also catches `StopLogging` and a broken delivery role.

Deploy once per account alongside `baseline` (see `examples/account-baseline`).

> **Wire the trail, or the alarms are decorative.** This block owns the log group and
> delivery role; `baseline` owns the trail that fills them. Pass
> `module.observability.trail_log_group_arn` and `trail_logs_role_arn` into `baseline`'s
> `cloudtrail_cloudwatch_logs_group_arn` / `cloudtrail_cloudwatch_logs_role_arn`, as
> `examples/account-baseline` does. Skip it and the delivery alarm will tell you — which
> is the point.

## Usage

```hcl
module "observability" {
  source           = "github.com/valbarov/terraform-aws-hipaa-blocks//modules/observability?ref=v0.3.0"
  name_prefix      = "acme"
  logs_kms_key_arn = module.kms.key_arns["logs"]
  alert_email      = "security@example.com" # or subscribe your pager to sns_topic_arn
}

module "baseline" {
  source           = "github.com/valbarov/terraform-aws-hipaa-blocks//modules/baseline?ref=v0.3.0"
  name_prefix      = "acme"
  logs_kms_key_arn = module.kms.key_arns["logs"]

  cloudtrail_cloudwatch_logs_group_arn = module.observability.trail_log_group_arn
  cloudtrail_cloudwatch_logs_role_arn  = module.observability.trail_logs_role_arn
}
```

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.9 |
| aws | ~> 6.0 |

## Providers

| Name | Version |
|------|---------|
| aws | 6.58.0 |

## Resources

| Name | Type |
|------|------|
| [aws_cloudwatch_event_rule.guardduty](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_rule.securityhub](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_rule) | resource |
| [aws_cloudwatch_event_target.guardduty](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_cloudwatch_event_target.securityhub](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_event_target) | resource |
| [aws_cloudwatch_log_group.trail](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_log_metric_filter.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_metric_alarm.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.trail_delivery_stalled](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_iam_role.trail](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.trail](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_sns_topic.alerts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic) | resource |
| [aws_sns_topic_policy.alerts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_policy) | resource |
| [aws_sns_topic_subscription.email](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_subscription) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.alerts](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.trail](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.trail_assume](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| logs\_kms\_key\_arn | ARN of the logs-purpose CMK (from the kms block) encrypting the trail log group and the SNS alert topic. | `string` | n/a | yes |
| name\_prefix | Prefix for all resource names. | `string` | n/a | yes |
| alert\_email | Email address subscribed to the alert topic (confirmation email must be accepted). Null skips the subscription — wire your own subscriber (PagerDuty, Slack via HTTPS, Lambda) to sns\_topic\_arn instead. An alarm nobody receives satisfies nothing. | `string` | `null` | no |
| enable\_guardduty\_alerts | Route GuardDuty findings at or above the severity threshold to the alert topic via EventBridge. | `bool` | `true` | no |
| enable\_securityhub\_alerts | Route CRITICAL and HIGH Security Hub findings to the alert topic via EventBridge. | `bool` | `true` | no |
| enable\_trail\_delivery\_alarm | Alarm when no CloudTrail events reach this block's log group for trail\_delivery\_stall\_hours. This is the watchdog on the watchdog: every other alarm here reads that log group, so if the root module never wired baseline's cloudtrail\_cloudwatch\_logs\_* inputs to this block's outputs — or logging was stopped — they all stay green while covering nothing. Leave on unless you deliberately run this block without a trail feeding it. | `bool` | `true` | no |
| guardduty\_severity\_threshold | Minimum GuardDuty finding severity routed to the alert topic (GuardDuty scale: 4 = medium, 7 = high, 8 = critical). | `number` | `7` | no |
| log\_retention\_days | Retention for the CloudTrail CloudWatch log group. The metric filters only need recent events, but the group is still 164.312(b) audit evidence; defaults to six years like every other log surface (see docs/hipaa-principles.md §3). | `number` | `2192` | no |
| tags | Tags merged into every taggable resource. | `map(string)` | `{}` | no |
| trail\_delivery\_stall\_hours | Hours without a single delivered trail event before the delivery alarm fires. An account with CloudTrail enabled is never silent this long in practice, so the default is deliberately generous; lower it if you want a tighter detection window. | `number` | `6` | no |

## Outputs

| Name | Description |
|------|-------------|
| sns\_topic\_arn | The security alert topic — subscribe your paging/chat integrations here. |
| trail\_log\_group\_arn | CloudWatch log group for trail events — wire into baseline's cloudtrail\_cloudwatch\_logs\_group\_arn. |
| trail\_log\_group\_name | Name of the trail log group. |
| trail\_logs\_role\_arn | IAM role CloudTrail assumes to deliver events — wire into baseline's cloudtrail\_cloudwatch\_logs\_role\_arn. |
<!-- END_TF_DOCS -->

## HIPAA control mapping

| Citation | Safeguard | Type | How this module addresses it | What remains yours |
|---|---|---|---|---|
| 164.308(a)(1)(ii)(D) | Information system activity review | Required | Should-never-happen API patterns become alarms; high-severity findings become notifications — review is prompted, not remembered. The trail-delivery alarm catches the case where the pipeline feeding all of it was never wired | Answering the page: triage ownership, response cadence, documented outcomes. An unconfirmed email subscription or unwatched topic satisfies nothing |
| 164.308(a)(6) | Security incident procedures | Required | GuardDuty/Security Hub findings and tamper alarms delivered to a single topic your on-call actually receives | The procedures themselves: escalation, containment, breach-notification decision tree |
| 164.312(b) | Audit controls | Required | Trail events mirrored to an encrypted log group, enabling real-time examination alongside the S3 archive | Tuning thresholds so alerts stay credible; adding app-specific filters |
| 164.312(c)(1) | Integrity | Required | Trail-tampering and CMK-deletion alarms fire within minutes of the attempt | Acting before the deletion window closes |

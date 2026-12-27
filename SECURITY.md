# Security and release support

## Reporting a concern today

Do not put sensitive details, affected deployments, secrets or a reproducer in a
public issue, pull request, discussion or CI log. Use
[**Report a vulnerability**](https://github.com/eskiu-lang/eskiu/security/advisories/new),
GitHub's private form. Only you and the maintainers can read the report.

If you cannot use the form, [request a private contact](https://github.com/eskiu-lang/eskiu/issues/new)
with only the text “Please provide a private security reporting channel.”
Wait for a maintainer to confirm a private route before sharing details. Verify
the recipient's project role. Never send credentials or personal data.

In private, include the affected component, compiler version, target, observed
impact, relevant build flags and a minimal sanitized example if available.
Indicate whether the issue is public, any known workaround and how to reach you.
For ordinary non-sensitive compiler bugs use the bug report template.

## Supported releases

There is no promised response deadline or long-term support. See the
[compatibility rules](docs/lang/stability.md) for what a release may change.

| Release line | Maintenance |
| --- | --- |
| Before 1.0 | Target the newest published 0.x minor. Ship fixes in a new patch of that line. |
| From 1.0 | Maintain the newest stable 1.x minor until its successor becomes stable. Publish the upgrade path at each transition. |
| Older minors and superseded majors | Recommend upgrading. List any exceptional backport and its end date in the advisory. |
| Prereleases, development snapshots and experimental features | Accept reports and fix forward where applicable. No dedicated patch line. |

A patch supersedes earlier patches in its minor line. Use the latest patch to
verify a fix. A maintained line begins at its release tag. Prepare a private
maintenance branch from the latest affected tag when development has moved on.
A support window determines where fixes ship. It does not shorten the promised
source compatibility window. Separately versioned packages follow their own
policies. Coordinate reports involving a bundled dependency with its maintainers.

## Handling and disclosure

1. A release maintainer acknowledges privately, assigns an owner and limits access
   to the reporter, reviewers and affected maintainers. Record the report date,
   affected versions, targets, component and the next update agreed with the reporter.
2. The owner assesses impact, exposure, prerequisites and workarounds. Prioritize
   active exploitation, broad exposure or serious data loss. If the issue is public,
   expedite a mitigation notice. Keep confidential details out of public automation.
3. Prepare a minimal fix and a regression test in private. A second maintainer reviews
   the change, compatibility implications and affected release lines when the project
   has one. Apply it to development and each supported affected line. Record why any
   backport is unsafe
   and provide an upgrade or mitigation instead.
4. Verify the packaged fix on affected targets. Run the relevant compiler,
   compatibility and bootstrap checks. For compiler output defects, state whether
   applications must be recompiled, relinked or redeployed. Follow the
   [compatibility exception process](docs/lang/stability.md#source-and-behavior)
   for any unavoidable break.
5. Coordinate publication with the reporter and downstream maintainers. Publish
   fixed artifacts and checksums, the advisory and changelog together. Include
   affected and fixed versions, impact, workarounds, upgrade steps and a CVE if
   assigned. Credit the reporter only with consent. Confirm availability before
   making the regression case public and close the report with the resolution.

## Who handles reports

The project's maintainers receive the private reports. A backup owner will be named
when there is another maintainer.

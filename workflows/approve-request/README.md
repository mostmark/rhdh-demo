# approve-request

Platform workflow: approve or reject a request that another workflow is waiting for.

- Input: the request ID from the notification (the waiting run's ID), the decision, a comment.
- Sends the CloudEvent `rhdh.approval.decision` (data: `decision`, `comment`) to the Broker
  `rhdh/default` with `kogitoprocrefid` = the request ID. The waiting workflow consumes it in
  a callback state and continues.

Seeded from the platform repo (`workflows/approve-request` on top of `workflows/_chart`);
build and deployment as for every workflow repo in this group.

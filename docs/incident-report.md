# Kubernetes rollback drill

- Change: Set the readiness probe to an incorrect HTTP path in staging.
- Diagnosis: The rollout timed out, and the new pod's events showed a failed readiness probe.
- Recovery: Rolled back to the previous Deployment revision and verified that both API endpoints returned HTTP 200.

## Replica availability alert drill

- Baseline: Prometheus was scraping both Incident API replicas successfully.
- Test: Scaled the local staging Deployment from two replicas to one.
- Detection: Grafana's replica count dropped to one. The alert fired after the one-minute pending period.
- Recovery: Scaled back to two replicas. The dashboard returned to two and the alert returned to Normal.

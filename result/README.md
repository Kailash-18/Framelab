# FrameLab results

| Screenshot | What it shows |
|---|---|
| [Completed job](job-completed.png) | The first attempt finished with one credit charged and none held. |
| [Grafana](grafana.png) | Worker quorum stayed at 1 during an idle five-minute window. |
| [Operations](operations.png) | Application activity during the earlier browser test. |
| [Worker alert](worker-offline.png) | The operations dashboard flagged a missing heartbeat. |
| [Release checks](release-checks.png) | All six jobs passed in [run 53009336284](https://github.com/Kailash-18/Framelab/actions/runs/53009336284) for commit `b78abb3`. |
| [Pipeline detail](pipeline-path.png) | The same run highlights the path from application tests through load testing and image verification to release. |
| [EC2 health](ec2-health.png) | One instance in Mumbai passed all three status checks. Identifiers are hidden. |

The EC2 Compose check covered API health, a duplicate submission and completion with one charge. The Grafana dashboard API returned HTTP 200. The multi-zone Terraform stack and S3 archive were not verified in this run.

[Raw test results](../evidence/) · [Security assessment](../docs/assessment.html) · [Browser agent controls](../docs/ai-browser-agent-defense.md)

## Reproduce the checks

Use a fresh Python environment. Browser capture needs Chrome and the load test needs k6.

```sh
python -m pip install -r requirements/test.txt
python -m pytest -q
python -m tests.recovery
python -m tests.security
python -m tests.capture
python -m tests.k6lab
```

Run `python -m tests.smoke` against a fresh Compose stack. It consumes one test credit.

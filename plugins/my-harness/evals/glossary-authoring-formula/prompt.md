---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [glossary-authoring]
---

Add the expected calibration error to `docs/glossary.md` in our repository, as a `quantity`, with its formula: predictions are split into M equal-width confidence bins B_1 … B_M, and ECE = sum over m of (|B_m| / n) · |acc(B_m) − conf(B_m)|, where n is the number of predictions.

The current glossary:

| Term | Context | Definition | Code name | Avoid | Kind |
| --- | --- | --- | --- | --- | --- |
| Confidence | Evaluation | The highest predicted class probability for one sample. | `confidence` | score | quantity |
| Accuracy | Evaluation | The share of samples whose predicted class equals the true class. | `accuracy` | precision | quantity |

The code computes it in `metrics.expected_calibration_error`, with `n_bins=15`.

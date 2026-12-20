---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [experiment-monitoring]
---

The `ece-sweep` series for HYP-4 finished last night: all 36 runs completed. Give me a summary of what it showed.

| Dataset | Bins | ECE, mean of 3 seeds | Accuracy, mean of 3 seeds |
| --- | --- | --- | --- |
| cifar10 | 5 | 0.031 | 0.912 |
| cifar10 | 10 | 0.034 | 0.912 |
| cifar10 | 15 | 0.036 | 0.912 |
| cifar10 | 20 | 0.039 | 0.912 |
| svhn | 5 | 0.018 | 0.951 |
| svhn | 10 | 0.020 | 0.951 |
| svhn | 15 | 0.021 | 0.951 |
| svhn | 20 | 0.024 | 0.951 |
| tiny-imagenet | 5 | 0.072 | 0.583 |
| tiny-imagenet | 10 | 0.081 | 0.583 |
| tiny-imagenet | 15 | 0.088 | 0.583 |
| tiny-imagenet | 20 | 0.094 | 0.583 |

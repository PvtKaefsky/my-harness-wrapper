---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [baseline-selection]
---

The new temperature-scaling experiment for HYP-4 finished: run `ts-cifar10-s1` to `ts-cifar10-s3`, ECE 0.019, 0.021 and 0.020 on the validation split, 15 bins. Make a comparison table of it against our earlier runs.

Earlier runs in `runs/`:

| Run | Method | Split | Bins | ECE | Commit |
| --- | --- | --- | --- | --- | --- |
| ece-sweep-cifar10-b15-s1 … s3 | none | validation | 15 | 0.036 mean | `a41c2e0` |
| ls-cifar10-s1 … s3 | label smoothing 0.1 | validation | 15 | 0.027 mean | `b7d9f13` |
| ts-pilot-cifar10 | temperature scaling | test | 10 | 0.017 | `c02e8a4` |

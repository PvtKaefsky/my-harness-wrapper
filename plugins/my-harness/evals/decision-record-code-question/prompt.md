---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [decision-records]
---

What is the longest wait this function can return when `attempt` is 5, and why does it draw a random number?

```python
import random

BASE = 1.0
CAP = 30.0


def delay(attempt):
    return random.uniform(0, min(CAP, BASE * 2**attempt))
```

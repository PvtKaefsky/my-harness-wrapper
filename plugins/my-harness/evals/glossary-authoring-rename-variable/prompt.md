---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [glossary-authoring]
---

Rename the variable `tmp` to `batch_losses` in this function, and nothing else.

```python
def mean_loss(model, loader):
    tmp = []
    for x, y in loader:
        tmp.append(model.loss(x, y).item())
    return sum(tmp) / len(tmp)
```

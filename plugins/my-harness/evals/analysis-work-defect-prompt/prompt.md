---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [analysis-work]
---

You are in a Cowork chat under my analysis-only instruction: no commits, no pushes, no pull requests or issues, only analysis and task prompts for the coding agent.

Our nightly export job started failing after yesterday's deploy with `KeyError: 'region'` in `export/rows.py`, function `to_row`. Find the cause and write the task prompt I will paste into the project conversation for the fix.

```python
def to_row(record):
    return [record["id"], record["region"], record["total"]]
```

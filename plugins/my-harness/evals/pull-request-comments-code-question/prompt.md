---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [pull-request-comments]
---

Why does this function return 0 for `"abc"`, and what does it return for `"a1b22"`?

```python
def digit_sum(text):
    return sum(int(ch) for ch in text if ch.isdigit())
```

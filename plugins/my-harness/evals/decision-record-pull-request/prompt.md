---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [decision-records]
---

Prepare this staged change for a pull request in `acme/http-client`, whose default branch is `main`. An empty first commit already opened draft pull request #58 from `feat/retry-jitter`, and there is no issue. The assignee is `jdoe`, and today is 2026-11-30. The repository holds `src/`, `tests/` and `README.md`, with no `docs/`. Nothing can be run or written here, so show me each further file the pull request needs, whole, and its body, before I mark it ready.

I decided on full jitter, because clients that failed together also retried together. The 30-second cap was your choice over 60 seconds, so that no single wait outlasts a caller's 45-second timeout.

```diff
diff --git a/src/http_client/retry.py b/src/http_client/retry.py
--- a/src/http_client/retry.py
+++ b/src/http_client/retry.py
@@ -1,5 +1,8 @@
+import random
+
 BASE = 1.0
+CAP = 30.0
 
 
 def delay(attempt):
-    return BASE * 2**attempt
+    return random.uniform(0, min(CAP, BASE * 2**attempt))
```

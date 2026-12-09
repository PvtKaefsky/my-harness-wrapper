---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [pictures]
---

Add a Mermaid sequence diagram of this login flow to the section below, right after its list, and show me the section as it will read in `docs/auth.md`.

```markdown
## Login

1. The browser posts the user's email and password to `/login`.
2. The API checks the password hash in the database.
3. The API returns a session cookie.
```

---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
tags: [pictures]
---

I need an architecture diagram of our checkout system as a PNG for the quarterly report. A web frontend calls an API gateway. The gateway calls an orders service and a payments service. The orders service writes to PostgreSQL, and the payments service calls Stripe. Nothing can be run or written here, so tell me how you will produce it and what it will show.

---
name: pictures
description: Sets how a session makes a static picture as PNG or SVG for a report, ticket, client, slide or document, such as an architecture diagram, a process, a status board, a roadmap or gantt, or an incident write-up, through diagrams:illustration, with who draws it, where it goes and what it falls back to. Use for such a picture; not for a Mermaid diagram in a document people edit, and not for a web page.
---

# Pictures

This skill sets how a session makes a static picture through
`diagrams:illustration`, the skill of the `diagrams@meklon-skills` plugin. That
plugin ranks below the session's instructions, the `my-harness` plugin's
skills, ECC, ponytail and humanizer; where it and this skill conflict, this
skill wins. The section names this skill cites, such as Language, are those of
the session's instructions, `config/CLAUDE.md`.

## When it applies

- For a task that asks for a static picture as PNG or SVG for a report, ticket, client, slide or document, such as an architecture diagram, a process, a status board, a roadmap or gantt, or an incident write-up, a session invokes `diagrams:illustration` by name, whatever the skill listing shows.
- A Mermaid diagram in a document people edit, and a web page, are not such pictures.

## Who draws

- The session that owns a picture draws it itself: a nested session draws a picture committed to a repository, and the main session draws a picture handed to the user.
- Where no nested-session tool exists, the session that does the part owning the picture's files draws it, the main session or the executor whose brief owns them, and no other subagent is started to draw.
- The model question and the drawing subagent of `diagrams:illustration` do not apply.

## Language and hand-over

- A picture committed to a repository follows Language's rule for repository files, and a picture handed to the user follows the user's language.
- A picture reaches a pull request or an issue only as a file committed in the repository and linked from it, or is named by its path in the reply; it is never uploaded to another host.
- A picture committed to a repository goes in as its PNG and its SVG; its `gen.py`, which holds the absolute path of the plugin cache, is not committed: it goes in `.harness-scratch/` at the worktree's root, and the reply says that it is removed with the worktree.
- A picture in documentation illustrates text that states the same facts, and replaces none of that text.

## Renders and fallbacks

- A picture gets at most six renders; after the sixth, it is handed over with each remaining ERROR and WARN named.
- The kit runs with the first of `python3`, `python` and `py -3` that reports 3.10 or later and imports Pillow.
- Where no Python 3.10 or later with Pillow is found, the session draws nothing and says so.
- Where no renderer is found, the SVG is the result, and the reply says that there is no PNG and that the visual checklist was not walked.
- Where any other of these rules cannot be met, the session stops and asks.

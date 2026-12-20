---
name: glossary-authoring
description: Sets how a session writes and checks a project glossary, docs/glossary.md, with its rows, its bilingual terms and its numbered formula articles with each symbol's role. Use when creating, updating or checking docs/glossary.md, adding a term, or checking definitions, in any repository; not for renaming a variable or another code change that adds no term.
---

# Glossary authoring

This skill governs `docs/glossary.md` in any repository: creating it, adding
or changing a term, and checking its rows and articles. Where this skill and
the session's instructions conflict, the instructions win. The template is
`templates/docs/glossary.md` of `my-harness:repository-setup`.

## One glossary

- Before creating a glossary, the session looks for the existing
  `docs/glossary.md` and adds to it. A repository has one glossary.
- Rows and articles the request does not reach stay as they are, wording
  included.
- A request only to check the glossary changes nothing. Its report gives,
  for each finding, the row or article number, the rule it breaks and the
  fix proposed.

## Rows

- A row's definition is one sentence.
- A noun gets one row per state with its own meaning, and one row per context
  where it means something else.
- `Code name` is the identifier, table or module carrying the term. `Avoid`
  lists rejected synonyms.
- A research glossary has no rows for classes or helpers.
- The `Kind` column appears only where the repository has `research/`.

## Terms

- In a repository whose documentation is in Russian, a row's term is
  `Русский / English`. In any other repository it is the English term alone.
- The English term is checked against a relevant English source or the
  primary documentation of the field or tool. An accepted abbreviation and
  its spelling are kept.
- A literal translation is never given as an established term.
- Where the sources do not settle a term's name or meaning, the session shows
  the options with their sources and asks the user one precise question.

## Definitions

- A definition states what the term means and when it applies.
- It uses no quotation marks in place of meaning, no metaphor, no circular
  wording and no synonym the glossary does not define.

## Articles

- Each `quantity` or `hyperparameter` row that has a formula links from its
  definition to a numbered article. Articles sit below the table, in the same
  file, under the heading `Articles`.
- An article holds:
  - the explicit formula, written piecewise or as an exact rule where one
    expression does not state it;
  - each symbol's role in that formula: the result, the arguments, the
    indices with their bounds, the sets, the parameters, the constants and
    the operators;
  - the domain, the units and the special cases, where the meaning depends on
    them.
- A link to another article may replace a repeated definition. It never
  replaces a symbol's role in the current formula.
- A formula is checked against its source, which the article names. Where
  the project's form differs from the source's, the article gives both,
  labelled `Project form` and `Source form`.

## Numbers and anchors

- Article numbers such as `1`, `1.1` and `1.2` are visible in the headings
  and unique in the file.
- Each article carries an explicit anchor, `<a id="..."></a>`, named for its
  term, which stays stable when the article's number or heading changes.
- A new article takes a number no article uses.
- Articles are renumbered only where it cannot be avoided. A renumbering
  updates every link to the changed numbers and keeps each old anchor where
  it can.

## Before handing over

- Each changed row and article is checked against this skill's rules.
- Every anchor is unique, and every link into the file has a target.
- The reply names what the sources left unresolved.

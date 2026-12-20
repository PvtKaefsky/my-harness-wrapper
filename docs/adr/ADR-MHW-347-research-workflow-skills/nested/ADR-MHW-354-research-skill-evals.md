# ADR-MHW-354: eval-кейсы для навыков глоссария, мониторинга и выбора контрольного запуска

- Статус: На рассмотрении
- Дата: 2026-12-20
- Pull request: [#354](https://github.com/PvtKaefsky/my-harness-wrapper/pull/354)
- Задачи: #346
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-347](../ADR-MHW-347-research-workflow-skills.md)

## Контекст

Навыки `glossary-authoring`, `experiment-monitoring` и `baseline-selection` добавлены в [#352](https://github.com/PvtKaefsky/my-harness-wrapper/pull/352), [#351](https://github.com/PvtKaefsky/my-harness-wrapper/pull/351) и [#350](https://github.com/PvtKaefsky/my-harness-wrapper/pull/350).
Разделы этих навыков в `docs/requirements.md`, принятые в [#348](https://github.com/PvtKaefsky/my-harness-wrapper/pull/348), называют шесть каталогов `plugins/my-harness/evals/` как проверку строк о вызове навыка и о его невызове.
Раздел «Eval suite» в `plugins/my-harness/README.md` задаёт форму кейса: `prompt.md` с `max_turns: 8` и `allowed_tools: [Read, Glob, Grep, Skill]` и грейдер `graders/skill.md` типа `tool_used` на `Skill`; кейс «не вызывает» добавляет `min: 0`, `max: 0` и `arm: both`.

## Решение

- Каждый навык получает один кейс «вызывает» и один кейс «не вызывает» с именами из `docs/requirements.md`.
- Запрос кейса «вызывает» совпадает с триггером в описании навыка, а запрос кейса «не вызывает» соседний и исключён этим описанием.
- Кейсы проверяют только вызов навыка и не несут грейдеров ответа, поэтому таблица грейдеров в `plugins/my-harness/README.md` не меняется.

## Последствия

- `claude plugin eval` измеряет, срабатывают ли три новых навыка на своих запросах и молчат ли на соседних.

## Риски и непроверенное

- Кейсы не запускались: прогон eval выполняет отдельный тестовый поток.

# ADR-MHW-355: описание плагина с тринадцатью навыками

- Статус: На рассмотрении
- Дата: 2026-12-20
- Pull request: [#355](https://github.com/PvtKaefsky/my-harness-wrapper/pull/355)
- Задачи: #346
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-347](../ADR-MHW-347-research-workflow-skills.md)

## Контекст

Описание в `plugins/my-harness/.claude-plugin/plugin.json` называет десять навыков и занимает 495 символов из 500 допустимых.
В плагин добавлены навыки `glossary-authoring`, `experiment-monitoring` и `baseline-selection` ([#346](https://github.com/PvtKaefsky/my-harness-wrapper/issues/346)).
`scripts/test-plugin-inventory.sh` закрепляет фразу «Ten skills (» и предел в 500 символов.

## Решение

- Описание начинается с «Thirteen skills (» и называет glossaries, experiment monitoring и baseline selection.
- Три пункта сокращены, чтобы описание уложилось в 500 символов: «task delegation», «repository setup» и «front-end work with telemetry and reply section off». Длина описания 497 символов.
- `scripts/test-plugin-inventory.sh` закрепляет «Thirteen skills (» и три новых названия.

## Последствия

- Строку `scripts/test-plugin-inventory.sh` в `docs/scripts.md`, которая называет десять навыков, `marketplace.json` и README меняют другие части изменения.

## Риски и непроверенное

- В описании остаётся три символа запаса до предела: следующий навык потребует нового сокращения.

# ADR-MHW-356: три новых навыка в правиле вызова по имени

- Статус: На рассмотрении
- Дата: 2026-12-20
- Pull request: [#356](https://github.com/PvtKaefsky/my-harness-wrapper/pull/356)
- Задачи: #346
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-347](../ADR-MHW-347-research-workflow-skills.md)

## Контекст

Пункт `config/CLAUDE.md`, который начинается словами «A session invokes a `my-harness` skill by name», перечисляет навыки, которые сессия вызывает по имени, когда срабатывает их триггер, что бы ни показывал список навыков ([#346](https://github.com/PvtKaefsky/my-harness-wrapper/issues/346)).
Навыки `my-harness:glossary-authoring` ([#352](https://github.com/PvtKaefsky/my-harness-wrapper/pull/352)), `my-harness:experiment-monitoring` ([#351](https://github.com/PvtKaefsky/my-harness-wrapper/pull/351)) и `my-harness:baseline-selection` ([#350](https://github.com/PvtKaefsky/my-harness-wrapper/pull/350)) влиты в комбинированную ветку, но в этом пункте их нет.
Строка спецификации `docs/requirements.md` из [#348](https://github.com/PvtKaefsky/my-harness-wrapper/pull/348) требует вызывать три навыка по имени и называет проверку `the P14 check for the three skills` в `scripts/test-team-practice-rules.sh`.

## Решение

- Пункт полезной нагрузки дополняется тремя навыками. Триггер каждого повторяет часть «Use when» поля `description` в его `SKILL.md`, вместе с исключением из части «not for».
- Проверка `the P14 check for the three skills` закрепляет добавленный текст целиком: и имена навыков, и их триггеры.
- Проверка `P14 the research skill is invoked by name` теперь заканчивается на `;`, потому что фраза о `my-harness:research-workflow` больше не последняя в пункте.

## Последствия

- Сессия вызывает три навыка по имени, когда срабатывает их триггер, что бы ни показывал список навыков.
- Если изменить описание одного из трёх навыков, текст пункта нужно обновить вручную: проверка сравнивает пункт с закреплённой строкой, а не с полем `description`.

## Риски и непроверенное

- Случаи оценки трёх навыков здесь не запускались.

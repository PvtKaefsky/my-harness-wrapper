# ADR-MHW-365: `leftovers.sh --task` удаляет ветки частей, слитых в объединённую ветку

- Статус: На рассмотрении
- Дата: 2026-12-20
- Pull request: [#365](https://github.com/PvtKaefsky/my-harness-wrapper/pull/365)
- Задачи: #364
- Ответственный: PvtKaefsky

## Постановка задачи

Задача [#364](https://github.com/PvtKaefsky/my-harness-wrapper/issues/364) требует, чтобы `scripts/leftovers.sh --task <объединённая ветка>` в конце задачи удалял головные ветки частей, слитых в эту ветку, на форже и в клоне, который запускает скрипт.

В задаче заранее решено:

- ветки удаляются в конце задачи запуском `scripts/leftovers.sh --task`, который комбинатор или оркестратор уже выполняет там; `--check` выводит их, а повторный запуск не находит ничего для удаления;
- удаляется и ветка на `origin`, и локальная ветка того же имени;
- объединённые и отдельные ветки не удаляются никогда.

Задача задаёт умолчания от D1 до D7, каждое из которых меняет только `PvtKaefsky`:

| Умолчание | Содержание |
| --- | --- |
| D1 | `--task <label>` удаляет головную ветку каждого pull request, который форж показывает слитым в `<label>`; изменение без разбиения не удаляет ничего |
| D2 | Не удаляются ветка по умолчанию, объединённая ветка, голова pull request в ветку по умолчанию в любом состоянии, база и голова открытого pull request и голова из форка |
| D3 | Ветка на `origin` удаляется только при вершине, равной слитому головному коммиту; локальная ветка ещё и только если её не взяло рабочее дерево; другая ветка выводится как оставленная, и запуск завершается с кодом 1 |
| D4 | Порядок: рабочие деревья, локальные ветки, ветки на `origin`; ветки не меняют шагов Docker и рабочих деревьев |
| D5 | Без `gh` на `PATH` или без удалённого репозитория GitHub ветки пропускаются с сообщением; сбой списка делает запуск неполным с кодом 1; отклонённое удаление выводится как оставленное без другого пути |
| D6 | `--session` не удаляет веток, а журнал хука `SessionEnd` сохраняет пять видов |
| D7 | Меняется только харнесс Claude на `main`; харнесс Codex на `platform/codex` и настройка репозитория «Automatically delete head branches» остаются как есть |

`PvtKaefsky` расширила D2 головой открытого pull request с любой базой.

Не меняются `scripts/leftovers-hook.sh` и поля журнала `SessionEnd`, поведение Docker и рабочих деревьев в `leftovers.sh`, команды слияния шага 7 и проектного пути, настройки репозитория на форже, `platform/codex` и инструкция проекта Cowork.

## Контекст

На `main` `9ee8275` скрипт `scripts/leftovers.sh --task` удалял контейнеры, образы, тома, сети и помеченные рабочие деревья и не удалял веток. Строка `docs/requirements.md` «`scripts/leftovers.sh` removes no branch.» и проверка «removal removes no branch» в `scripts/test-leftovers.sh` закрепляли это поведение.

Каждая часть крупного изменения сливается в объединённую ветку и оставляет свою головную ветку на форже. На 2026-12-20 на `origin` оставались 15 веток частей [#347](https://github.com/PvtKaefsky/my-harness-wrapper/pull/347), слитого как `9ee8275`, рядом с его объединённой веткой `release/346-research-workflow-skills` (раздел «Итоги»).

В конце задачи оркестратор, а на проектном пути комбинатор, уже запускает `leftovers.sh --task <task label>` (`my-harness:task-delegation`, «Scratch work and cleanup»). Ни хук, ни правило разрешений харнесса не запрещают удалять ветку на `origin` (`plugins/my-harness/hooks/`, `config/settings.json`).

## Ограничения

- Удаление ветки, которая служит базой или головой открытого pull request, закрывает этот pull request.
- Проверка «the payload holds no moved rule» запрещает упоминать `leftovers.sh --` в разделе `Harness` файла `config/CLAUDE.md`, поэтому правила удаления веток живут в навыке.

## Решение

- `--task <label>` берёт через `gh api` pull request, слитые в `<label>`, с головным коммитом и репозиторием головы, головы pull request в ветку по умолчанию в любом состоянии, базы и головы открытых pull request; ветки на `origin` берутся через `git ls-remote --heads origin`, локальные через `git for-each-ref`.
- Кандидат на удаление: голова слитого pull request из того же репозитория, кроме ветки по умолчанию, `release/*`, головы pull request в ветку по умолчанию, базы и головы открытого pull request.
- Решение `PvtKaefsky`: ветка, которая служит головой любого открытого pull request, не удаляется при любой базе этого pull request. Её слова: «Fix that, this should not happen» и «Add the guard: never delete a branch that heads any open pull request.»
- Ветка удаляется только при вершине, равной слитому головному коммиту, а локальная ветка ещё и только если её не взяло рабочее дерево. Удаление сравнивает вершину: `git update-ref -d` со старым значением для локальной ветки и `git push --force-with-lease` для ветки на `origin`.
- Ветка со сдвинутой вершиной, взятая рабочим деревом или с отклонённым удалением выводится строкой `left ->`, и запуск завершается с кодом 1. Сбой списка делает запуск неполным, ветки пропускаются.
- Порядок удаления: рабочие деревья и `git worktree prune`, затем локальные ветки, затем ветки на `origin`.
- `--check` выводит ветки строкой `leftover ->` с видами `branch` для локальной ветки и `remote-branch` для ветки на `origin`.
- Без `gh` на `PATH` или без адреса GitHub у `origin` ветки пропускаются, и вывод сообщает об этом.
- `--session` не удаляет веток, поэтому `--check --session` в хуке `SessionEnd` их не выводит.
- Раздел «Scratch work and cleanup» навыка `my-harness:task-delegation` описывает удаление веток слитых частей, а строка таблицы для конца задачи требует цитировать в отчёте строки `removed ->` и `left ->`. Пункт `config/CLAUDE.md` об очистке называет ветки слитых частей рядом с объектами Docker и рабочими деревьями.
- `docs/scripts.md`, `docs/runbook.md` и `README.md` описывают удаляемые и сохраняемые ветки и зависимость от `gh`.

## Последствия

- После слияния частей и запуска `--task` в конце задачи на форже и в клоне остаётся объединённая ветка без веток частей.
- Изменение без разбиения не теряет ни одной ветки: в его метку не сливается ни один pull request.
- `scripts/test-leftovers.sh` подменяет `gh` заглушкой и использует локальный голый репозиторий как `origin`; проверка «removal removes no branch» заменена проверками веток.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Удаление веток в конце задачи через `leftovers.sh --task` | принят | решено в задаче [#364](https://github.com/PvtKaefsky/my-harness-wrapper/issues/364) |
| Настройка репозитория «Automatically delete head branches» | отклонён | D7: настройка остаётся как есть; причина не указана |
| Удаление только веток на `origin` | отклонён | решено удалять и локальную ветку того же имени |
| Выбор веток по шаблону имени вместо списка слитых pull request от форжа | отклонён | D1: ветки выбираются по слитым pull request; причина не указана |
| Удаление ветки без сравнения вершины со слитым коммитом | отклонён | D3; причина не указана |
| Удаление веток при `--session` | отклонён | D6: журнал `SessionEnd` сохраняет пять видов |
| Другой путь удаления после отказа форжа | отклонён | D5: отказ выводится как оставленная ветка |

## Итоги

| Результат | Подтверждение | Источник |
| --- | --- | --- |
| Четыре дочерних pull request слиты в `release/364-leftovers-branch-cleanup` | головная фиксация `9523d46` | `git log --merges` сводной ветки |
| На настоящем форже `--check --task release/346-research-workflow-skills` выводит 15 веток частей [#347](https://github.com/PvtKaefsky/my-harness-wrapper/pull/347) видом `remote-branch` и не выводит `release/346-research-workflow-skills` | 15 строк `leftover -> remote-branch` | `bash scripts/leftovers.sh --check --task release/346-research-workflow-skills` на `9523d46` |
| `scripts/test-leftovers.sh` и `scripts/test-cleanup-rules.sh` проходят | строка `fail -> 0` у каждого | запуск во временном рабочем дереве `9523d46` под `env -i`, без Docker |

## Риски и непроверенное

- Заглушка `gh` в `scripts/test-leftovers.sh` возвращает уже отфильтрованные строки, поэтому фильтры `--jq` проверены только одним запуском `--check` на настоящем форже.
- Удаление на настоящем форже, повторный запуск, все `scripts/test-*.sh`, запуск в Git Bash на Windows и проба A/B на этой фиксации не выполнялись; их результаты записываются в описание [#365](https://github.com/PvtKaefsky/my-harness-wrapper/pull/365).

## Развёртывание

1. `PvtKaefsky` одобряет этот ADR и сливает [#365](https://github.com/PvtKaefsky/my-harness-wrapper/pull/365) в `main`.
2. `PvtKaefsky` вставляет `env/setup.sh` из `main` в облачную среду и читает журнал сборки.
3. `PvtKaefsky` запускает `bash scripts/install-local.sh` в Git Bash на каждом компьютере.
4. `PvtKaefsky` загружает и принимает `my-harness.plugin`, собранный на фиксации слияния, потому что изменился `plugins/my-harness/`.
5. По желанию `PvtKaefsky` удаляет ветки частей более ранней задачи, например [#347](https://github.com/PvtKaefsky/my-harness-wrapper/pull/347): запускает `scripts/leftovers.sh --check --task <её объединённая ветка>`, затем удаление из развёрнутой копии в клоне этого репозитория.

## Дочерние решения

| Решение | Pull request | О чём |
| --- | --- | --- |
| [ADR-MHW-366](nested/ADR-MHW-366-leftovers-branch-spec.md) | [#366](https://github.com/PvtKaefsky/my-harness-wrapper/pull/366) | Строки требований к удалению веток слитых частей |
| [ADR-MHW-367](nested/ADR-MHW-367-leftovers-branch-deletion.md) | [#367](https://github.com/PvtKaefsky/my-harness-wrapper/pull/367) | Удаление веток в `scripts/leftovers.sh --task` и его проверки |
| [ADR-MHW-368](nested/ADR-MHW-368-cleanup-rules-merged-branches.md) | [#368](https://github.com/PvtKaefsky/my-harness-wrapper/pull/368) | Ветки слитых частей в правилах очистки навыка и полезной нагрузки |
| [ADR-MHW-369](nested/ADR-MHW-369-leftovers-branch-docs.md) | [#369](https://github.com/PvtKaefsky/my-harness-wrapper/pull/369) | Описание удаления веток в `docs/scripts.md`, `docs/runbook.md` и `README.md` |

## Связанные решения

- [ADR-MHW-320](../ADR-MHW-320-claude-code-projects/ADR-MHW-320-claude-code-projects.md): комбинатор проектного пути запускает очистку в конце задачи.

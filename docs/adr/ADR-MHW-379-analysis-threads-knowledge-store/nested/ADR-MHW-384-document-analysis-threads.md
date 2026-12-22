# ADR-MHW-384: документация потока анализа, хука роли, правила B6 и хранилища знаний

- Статус: Принято
- Дата: 2026-12-21
- Pull request: [#384](https://github.com/PvtKaefsky/my-harness-wrapper/pull/384)
- Задачи: #377, #378
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-379](../ADR-MHW-379-analysis-threads-knowledge-store.md)

## Контекст

- На `7c304fe` комбинированная ветка `release/analysis-threads-knowledge-store` уже содержит навык `my-harness:analysis-work` со справочником `references/knowledge-store.md` (#381), хук `plugins/my-harness/hooks/thread-role.sh` и правило B6 стража (#382), маршрутизацию координатора и согласие `PvtKaefsky` на запуск комбинатора (#383).
- Спецификация `docs/requirements.md` на `7c304fe` расходится с этим поведением:
  - строка о запуске комбинатора называет «задачу, которая меняет файлы», а проверка `the combinator starts first` в `scripts/test-project-rules.sh` требует промпт задачи с согласием;
  - у проверок `a refused xhigh stops the coordinator`, `decisions and history outlive their folders` и `when an analysis ends` нет строк спецификации;
  - хук роли, запрет записи в файлы ролей и разбор вывода `jq` с CRLF проверяет `scripts/test-governance-guard.sh`, а в спецификации их нет.
- `docs/scripts.md`, `docs/environment.md`, `docs/runbook.md`, `README.md` и `plugins/my-harness/README.md` на `7c304fe` не описывают поток анализа, хук роли, B6 и хранилище знаний.
- `docs/environment-changes.md` требует запись о каждом новом контроле в `docs/environment.md`.

## Ограничения

- Решения о потоке анализа и хранилище знаний в #377 и #378 приняты `PvtKaefsky`, и это изменение не меняет их смысла.
- Изменение не трогает `plugins/my-harness/.claude-plugin/plugin.json`, `scripts/test-plugin-inventory.sh`, `env/setup.sh` и номера версий: они относятся к другой части.

## Решение

- Строки спецификации исправляет отдельный коммит `docs`, до остальной документации:
  - комбинатор стартует первым для промпта задачи с согласием;
  - добавлена строка об отказе инструмента потоков в `xhigh`;
  - проход курирования перестраивает `kb/INDEX.md` и обновляет сводки `kb-*`;
  - добавлены строки о сохранении решений и истории и о том, когда заканчивается папка анализа;
  - добавлены строки о записи роли один раз за сессию, о запрете B6 на запись в файлы ролей и о CRLF в выводе `jq`.
- `docs/scripts.md` описывает матчер стража с `mcp__.*github.*`, таблицу решений B6, раздел `thread-role.sh`, раздел `scripts/test-analysis-rules.sh`, новые проверки `scripts/test-project-rules.sh` и новые случаи тестов стража и журнала отказов. Строка `scripts/test-plugin-inventory.sh` называет четырнадцать навыков, как строка спецификации на `7c304fe`.
- `docs/environment.md` получает запись о контроле B6 по `docs/environment-changes.md` с известными ограничениями из ADR-MHW-382. Раздел «Claude Code Projects» получает подраздел о потоке анализа и восемь вопросов живого испытания в таблице «Not established».
- `docs/runbook.md` добавляет в настройку проекта включённую память и загруженный `project-instruction.md`, строку отказа B6 и строки «Before every commit» для `thread-role.sh` и навыка `analysis-work`.
- `README.md` и `plugins/my-harness/README.md` называют четырнадцатый навык, хук роли, поток анализа, `scripts/test-analysis-rules.sh` и два новых случая набора оценок.

## Последствия

- Каждая проверка, которую добавили #381, #382 и #383, имеет строку спецификации или описание в `docs/scripts.md`.
- По записи о B6 `PvtKaefsky` решает, оставлять ли контроль, с учётом его ложных запретов, обходов и задержки.
- Строка `scripts/test-plugin-inventory.sh` в `docs/scripts.md` расходится с самим тестом, пока не сольётся часть, которая меняет `plugin.json` и этот тест.

## Изменения в ходе работы

| Изменение | Что оно поменяло в решении |
| --- | --- |
| Живое испытание 2026-12-22 показало, что хук роли записал `none` для потока анализа ([ADR-MHW-382](ADR-MHW-382-analysis-thread-guard.md)) | Хук `thread-role.sh` удалён, роль определяет страж `governance-guard.sh` по стенограмме. `docs/scripts.md` описывает это в разделе «The session's role» вместо раздела `thread-role.sh`, а `docs/runbook.md`, `README.md` и `plugins/my-harness/README.md` больше не называют отдельный хук роли |

## Проверка

Запись о B6 опирается на прогон в облачном контейнере: Linux 6.18.44 x86_64, GNU bash 5.2.21, jq 1.7, страж на `7c304fe`, 2026-12-21.

| Вход | Сессия `analysis-thread` | Сессия `task-thread` |
| --- | --- | --- |
| `git push origin HEAD` | код 2, строка журнала `B6-analysis-write` | код 0 |
| `gh api repos/o/r/issues -f title=t` | код 2, строка журнала `B6-analysis-write` | код 0 |
| `git log --oneline -1` | код 0 | код 0 |
| `ls -la src`, медиана 30 вызовов | 22,5 мс | 6,1 мс |

## Риски и непроверенное

- На вопросы живого испытания с первого по пятый и на восьмой ответ получен, на пятый после исправления и повтора; на шестой и седьмой он получен частично. Ответы лежат в `docs/environment.md`, «Trial results», а открытые вопросы в «Not established».
- Не проверены координатор с плагином этой ветки, слияние, которое выполняет сама `PvtKaefsky`, и доставка промпта задачи около 30 КБ.
- Работа B6 в живом потоке анализа показана только для `git tag`: в повторе 2026-12-22 на `0.18.0-trial.2` (`2b0d1c2`) страж определил роль `analysis-thread` и запретил эту команду. Точное время записи файла роли и наличие записи ассистента в стенограмме при первом вызове не установлены.

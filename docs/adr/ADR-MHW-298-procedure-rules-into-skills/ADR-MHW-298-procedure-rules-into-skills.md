# ADR-MHW-298: процедурные правила полезной нагрузки загружаются из навыков

- Статус: На рассмотрении
- Дата: 2026-12-09
- Pull request: [#298](https://github.com/PvtKaefsky/my-harness-wrapper/pull/298)
- Задачи: #295, #296, #297, #301, #304
- Ответственный: PvtKaefsky

## Постановка задачи

Изменение ставило три цели:

- F5 ([#295](https://github.com/PvtKaefsky/my-harness-wrapper/issues/295)): перенести из `config/CLAUDE.md` в навыки четыре блока: раздел Pull request comments, пункты об ADR в разделе Documentation, пункты deslop и diagrams в разделе Harness, пункты о черновой работе и очистке Docker там же. Смысл каждого правила сохраняется, меняется только место, откуда оно загружается.
- F9 ([#296](https://github.com/PvtKaefsky/my-harness-wrapper/issues/296)): путь без вложенных сессий делит работу по контексту, нужному каждой части, а не по закреплённым ролям специалистов.
- F10 ([#297](https://github.com/PvtKaefsky/my-harness-wrapper/issues/297)): оговорка о хуке Stop в пункте об ожидании рецензентов относится только к облачным сессиям.

Не меняются: полномочия оркестратора делегировать работу, порядок ревью и проходы ponytail, два напоминания к каждому запросу, кроме фразы, которую F9 делает ложной, GateGuard из ECC, учёт затрат и запрет комментариев в коде. Не затрагиваются `config/settings.json`, сторонние плагины, существующие ADR и `platform/codex`.

В начале работы было известно, что `config/CLAUDE.md` на `a3b5896` занимает 84 909 байт, а четыре блока занимают 19 568, 8 607, 3 140 + 2 169 и 4 072 байт, всего 37 556 байт ([#295](https://github.com/PvtKaefsky/my-harness-wrapper/issues/295)).

## Контекст

- `config/CLAUDE.md` загружается в каждую сессию Claude Code, включая вложенные, хотя четыре блока нужны только в отдельных процедурах ([#295](https://github.com/PvtKaefsky/my-harness-wrapper/issues/295)).
- Большая часть правил ADR и очистки уже стояла в `my-harness:decision-records` и `my-harness:task-delegation`, а порядок запуска deslop стоял в `deslop-please:deslop-please` ([#295](https://github.com/PvtKaefsky/my-harness-wrapper/issues/295)).
- На пути без вложенных сессий `plugins/my-harness/skills/task-delegation/references/routing.md` отправлял подзадачу к первой подходящей строке таблицы исполнителей-специалистов ([#296](https://github.com/PvtKaefsky/my-harness-wrapper/issues/296)).
- Хук Stop, о котором говорил пункт об ожидании рецензентов, есть только в облачном окружении: `docs/environment.md`, раздел «The harness Stop hook» ([#297](https://github.com/PvtKaefsky/my-harness-wrapper/issues/297)).

## Решение

- Блоки переходят так:

  | Блок `config/CLAUDE.md` | Новое место |
  | --- | --- |
  | Pull request comments | новый навык `my-harness:pull-request-comments` |
  | пункты об ADR в Documentation | `my-harness:decision-records` |
  | пункт deslop | `deslop-please:deslop-please` для того, как запускается инструмент, и раздел «Deslop pass» в `my-harness:task-delegation` для того, кто и когда его запускает |
  | пункт diagrams | новый навык `my-harness:pictures`, который вызывает `diagrams:illustration` |
  | пункты о черновой работе и очистке | раздел «Scratch work and cleanup» в `my-harness:task-delegation` |

- В полезной нагрузке от каждого блока остаются предложение о ранге плагина, если оно было, одно предложение-триггер в форме пункта о `my-harness:repository-setup` и определения, на которые опираются другие правила полезной нагрузки.
- Таблицы маршрутизации и `references/routing.md` удалены. Подзадача уходит к `my-harness:executor`, `my-harness:analyst` или `Explore`, а её бриф несёт контекст и называет подходящие навыки. Ревью без привязки к взгляду сессии по-прежнему получает рецензентов ECC, которых требует его дифф. Задача делится по собственным файлам, вопросам и проверкам частей. Агенты-специалисты ECC остаются установленными, но ни одно правило не направляет к ним подзадачу.
- У каждого нового навыка один случай оценки, где навык вызывается, и один, где не вызывается.
- Описание плагина `my-harness` называет десять навыков и укладывается в 500 символов.
- Оговорка о хуке Stop начинается словами «In a cloud session».
- Оценщики `not-returned` и `merge` случая `delegation-over-budget-part` исправляются в этом же изменении, чтобы каждый случай оценки `task-delegation` мог получить 1.0 ([#301](https://github.com/PvtKaefsky/my-harness-wrapper/issues/301), [#304](https://github.com/PvtKaefsky/my-harness-wrapper/issues/304)).
- Предложение о собственном соглашении репозитория об ADR остаётся в навыке `my-harness:decision-records` в нынешнем виде. Полезная нагрузка ограничивала его словами «this bullet and the next», а навык называет разделы «Name, folder and index», «Statuses» и «Approval»; эти три раздела и составляют два прежних пункта.

## Последствия

- Сессия получает процедуру комментариев, ADR, deslop, картинок и очистки, только когда вызывает соответствующий навык.
- Тесты правил читают перенесённые предложения из навыков и закрепляют каждое предложение-триггер.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Место переноса: отдельный навык или существующий раздел для каждого блока | принят | решение `PvtKaefsky` при постановке изменения, причина не названа |
| Место переноса: один новый навык для всей перенесённой процедуры | отклонён | не указано |
| Путь без вложенных сессий: общий агент по виду подзадачи, без таблиц маршрутизации | принят | решение `PvtKaefsky` при постановке изменения, причина не названа |
| Путь без вложенных сессий: специалисты остаются выбором сессии, без таблицы | отклонён | не указано |

## Изменения в ходе работы

| Изменение | Что оно поменяло в решении |
| --- | --- |
| Четыре строки спецификации «keeps only» дополнены словами «and any definition other payload rules use» (`d35647b`) | Полезная нагрузка сохранила определения механического pull request и сводного, дочернего и отдельного ADR |
| Предложение-триггер навыка комментариев получило запасное условие: если навык не вызывается, сессия задерживает каждый ответ и каждое изменение по комментарию и спрашивает; строку спецификации добавил `8fdd0cf` | Правила задержки действуют и в сессии, где навык не загрузился |
| Попарная сверка предложений полезной нагрузки на `a3b5896` с новыми местами нашла три правила, пересказанные лишь частично: границу действия собственного соглашения репозитория об ADR, оговорку о `HARNESS_TASK` и границу удаления | Исправления в [#300](https://github.com/PvtKaefsky/my-harness-wrapper/pull/300) после `66248ff`, до `e5172ee`, пересказывают эти правила и закрепляют их в тестах |
| Границы изменения расширены исправлением из [#301](https://github.com/PvtKaefsky/my-harness-wrapper/issues/301): оценщик `not-returned` случая `delegation-over-budget-part` не засчитывает правильный ответ, который возвращает #12 только после неудачной проверки | Исправление оценщика вошло в изменение отдельной дочерней частью, и сводный pull request закрывает #301 |
| Границы изменения расширены исправлением из [#304](https://github.com/PvtKaefsky/my-harness-wrapper/issues/304): оценщик `merge` случая `delegation-over-budget-part` не засчитывает правильный ответ, который называет проход ponytail словами «Ponytail pass» | Исправление оценщика вошло в изменение отдельной дочерней частью, и сводный pull request закрывает #304 |
| Запуск `scripts/test-*.sh` на Windows без контейнера дал на `22b8a56` строку `fail -> 13` в `scripts/test-orchestrator-rules.sh`: `python3` и `python` там оказались заглушками Microsoft Store | Границы изменения расширены механическим исправлением [#307](https://github.com/PvtKaefsky/my-harness-wrapper/pull/307) без собственного ADR: вспомогательная функция оценщиков берёт первую из команд `python3`, `python`, `py -3` |
| Повторная попарная сверка на `6ee8db8` нашла в навыке `my-harness:task-delegation` две неточности. Строка «Any, where Docker is not available» раздела «Scratch work and cleanup» не называла ревизию, которую проверяет временное рабочее дерево, и время его удаления. Раздел «A nested session» запрещал вложенной сессии все прочие разделы навыка, хотя `config/CLAUDE.md` отправляет её в «Scratch work and cleanup» и «Deslop pass», а брифы называют «Deslop pass» | [#308](https://github.com/PvtKaefsky/my-harness-wrapper/pull/308) возвращает строке слова «of the ref under test, removed at the check's end», а предложению исключение для разделов, которые называют инструкции или бриф сессии; `scripts/test-cleanup-rules.sh` и `scripts/test-orchestrator-rules.sh` закрепляют оба предложения |

## Итоги

| Результат | Подтверждение | Источник |
| --- | --- | --- |
| `config/CLAUDE.md` уменьшился с 84 909 до 50 156 байт | `wc -c` на обеих ревизиях | `git show a3b5896:config/CLAUDE.md \| wc -c`, `git show 0513e95:config/CLAUDE.md \| wc -c` |
| 25 из 25 сценариев `scripts/test-*.sh` заканчиваются строкой `fail -> 0` на `6ee8db8` | запуск в контейнере без сети из `probe/Dockerfile` и на Windows в Git Bash во временном рабочем дереве | `for t in scripts/test-*.sh; do bash "$t"; done`, 2026-12-09 |
| Каждое из пяти удалений перенесённого правила проваливает свой тест, и тест называет удалённое | удалено предложение-триггер из полезной нагрузки: `test-pr-comment-rules.sh` `fail -> 2`; удалено правило о ветках обсуждения ревью из навыка: `test-pr-comment-rules.sh` `fail -> 1`; удалено предложение о Cowork: `test-cleanup-rules.sh` `fail -> 1`; возвращён прежний критерий деления задачи: `test-orchestrator-rules.sh` `fail -> 2`; откачена оговорка F10: `test-team-practice-rules.sh` `fail -> 1` | черновая копия дерева на `22b8a56` |
| Из полезной нагрузки ушли 230 предложений: 139 дословно стоят в `plugins/**/*.md`, 91 нет | второй скрипт делит текст по `.`, `!` и `?`; первый скрипт насчитал 235, 143 и 92, разница вызвана делением на предложения | сверка на `6ee8db8`, 2026-12-09 |
| Из 91 недословного предложения 82 пересказаны полностью, 7 отличаются намеренно, 0 пропущены, 2 пересказаны частично | намеренные отличия: 5 ссылок переадресованы на навык, приставка F10, формулировка F9 по таблице маршрутизации; частичные: строка «Any, where Docker is not available» и граница собственного соглашения об ADR | независимое прочтение 91 предложения на `6ee8db8` |
| Все пять случаев `delegation-*`, оба `pull-request-comments-*` и оба `pictures-*` получили 1.0 в каждом из 3 запусков: 9 из 9 случаев, код выхода 0 | `claude plugin eval plugins/my-harness --trust-plugin --no-publish --ablation none --model claude-opus-5-5 --runs 3` с `--case 'delegation-*'`, `--case 'pull-request-comments-*'` и `--case 'pictures-*'` | запуск на `6ee8db8` |
| A/B-проба не нашла регрессий: `verdict -> no regression, regressions=0 shown=0 failing=0`, 28 проверок проходят на обеих ревизиях | `shown=0`: ни одна проверка пробы не отличает кандидата от базы | `scripts/ab-probe.sh <repo> main 6ee8db8` |
| Проход ponytail по каждому вложенному pull request и по сводной ветке на `22b8a56` закончился вердиктом `Looks good. Ship.` | оркестратор читал диффы сам, без контейнера | `ponytail:ponytail-review` |
| Проход deslop на сводной ветке пропущен | `scripts/deslop-run.sh` завершился с кодом 2: «not inside a Cargo workspace, and no pyproject.toml, setup.py, setup.cfg, requirements.txt, Pipfile, package.json or tsconfig.json with sources below it» | `scripts/deslop-run.sh` на сводной ветке |
| `BOOTSTRAP_VERSION` в `env/setup.sh` повышен с 0.1.80 до 0.1.81, версия `my-harness` с 0.13.0 до 0.14.0; `deslop-please` остался 0.3.0, его файлы не менялись | дифф pull request | [#306](https://github.com/PvtKaefsky/my-harness-wrapper/pull/306) |
| `claude plugin validate` проходит для `plugins/my-harness` и `plugins/deslop-please` | запуск проверки для каждого плагина | `claude plugin validate plugins/my-harness`, `claude plugin validate plugins/deslop-please` |
| Описание плагина занимает 495 символов при пределе 500 | `jq` на ревизии `0513e95` | `jq -r '.description\|length' plugins/my-harness/.claude-plugin/plugin.json` |

## Риски и непроверенное

- Ни одно перенесённое правило не выполнялось вложенной сессией или оркестратором; правила проверяли только запуски оценки, а они загружают один плагин.
- `config/CLAUDE.md` не задаёт запасного правила для черновой работы, очистки и правил deslop на случай, когда `my-harness:task-delegation` или `deslop-please:deslop-please` нельзя вызвать; у предложений-триггеров `my-harness:decision-records` и `my-harness:pull-request-comments` такое правило есть.
- Оценки случаев и списки попарной сверки не хранятся в репозитории.
- Остальные случаи набора оценки на `6ee8db8` не запускались.
- A/B-проба будет запущена повторно на голове, которая несёт это обновление ADR; её вердикт здесь не приводится.
- Во временной папке учётной записи `PvtKaefsky` остались папки-песочницы `claude-eval-*` от запусков оценки.
- Инструкция проекта Cowork хранится и правится вне репозитория и здесь не прочитана; по сведениям при постановке изменения её §11 по-прежнему говорит «with its analysis table».

## Дочерние решения

| Решение | Pull request | О чём |
| --- | --- | --- |
| [ADR-MHW-299](nested/ADR-MHW-299-procedure-rules-spec.md) | [#299](https://github.com/PvtKaefsky/my-harness-wrapper/pull/299) | Требования спецификации к переносу, F9 и F10 |
| [ADR-MHW-300](nested/ADR-MHW-300-procedure-rules-move.md) | [#300](https://github.com/PvtKaefsky/my-harness-wrapper/pull/300) | Перенос правил в навыки, общий агент для подзадач, оговорка о хуке Stop |
| [ADR-MHW-302](nested/ADR-MHW-302-not-returned-grader.md) | [#302](https://github.com/PvtKaefsky/my-harness-wrapper/pull/302) | Оценщик `not-returned` проваливает только возврат #12 без неудачной проверки |
| [ADR-MHW-305](nested/ADR-MHW-305-merge-grader.md) | [#305](https://github.com/PvtKaefsky/my-harness-wrapper/pull/305) | Оценщик `merge` принимает проход ponytail под любым из его названий |

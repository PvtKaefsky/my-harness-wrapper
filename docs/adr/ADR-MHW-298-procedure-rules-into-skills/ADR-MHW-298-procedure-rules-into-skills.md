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
- Таблицы маршрутизации и `references/routing.md` удалены. Подзадача уходит к `my-harness:executor`, `my-harness:analyst` или `Explore`, а её бриф несёт контекст и называет подходящие навыки. Ревью без привязки к взгляду сессии по-прежнему получает рецензентов ECC, которых требует его дифф. Задача делится по собственным файлам, вопросам и проверкам частей. Агенты-специалисты ECC остаются установленными, но ни одно правило не направляет к ним подзадачу. Это касается только подзадач пути без вложенных сессий: шлюз ревью по-прежнему отправляет проиндексированный дифф каждого коммита тем рецензентам ECC, которым соответствуют его файлы.
- Предложения-триггеры `my-harness:task-delegation` для черновой работы и очистки и `deslop-please:deslop-please` для прохода deslop получают запасное условие. Если сессия не может вызвать `my-harness:task-delegation`, она ведёт черновую работу в контейнере Docker, а без Docker во временном рабочем дереве git проверяемой ревизии, перед отчётом удаляет все созданные ею контейнеры, образы, тома, сети и рабочие деревья и пишет в ответе, что навык не вызвался. Если `deslop-please:deslop-please` вызвать нельзя, проход deslop пропускается, пропуск не блокирует слияние, а отчёт его называет.
- У каждого нового навыка один случай оценки, где навык вызывается, и один, где не вызывается.
- Описание плагина `my-harness` называет десять навыков и укладывается в 500 символов.
- Оговорка о хуке Stop начинается словами «In a cloud session».
- Оценщики `not-returned` и `merge` случая `delegation-over-budget-part` исправляются в этом же изменении, чтобы каждый случай оценки `task-delegation` мог получить 1.0 ([#301](https://github.com/PvtKaefsky/my-harness-wrapper/issues/301), [#304](https://github.com/PvtKaefsky/my-harness-wrapper/issues/304)).
- Предложение о собственном соглашении репозитория об ADR остаётся в навыке `my-harness:decision-records` в нынешнем виде. Полезная нагрузка ограничивала его словами «this bullet and the next», а навык называет разделы «Name, folder and index», «Statuses» и «Approval»; эти три раздела и составляют два прежних пункта.

- Проход deslop идёт только на сводной ветке или на единственной ветке изменения, которое не делится, и только в дополнительной вложенной сессии, сессии deslop. Её бриф несёт сведения о проверяемом pull request; она запускает проход и исправляет каждую новую находку. Ни вложенная сессия части крупного изменения, ни единственная вложенная сессия неделимого изменения проход не запускают. Оркестратор тоже его не запускает: он стартует сессию deslop и даёт ей бриф. Правила сессии deslop:

  | Правило | Содержание |
  | --- | --- |
  | D1, начало | На сводной ветке сессия стартует после слияния повышения версии и до прохода ponytail. Для неделимого изменения она стартует после того, как оркестратор проверил единственный pull request, и до его прохода ponytail. Сессия стартует, только если дифф ветки относительно базы меняет файл на Rust, Python, TypeScript или JavaScript. |
  | D2, ветка | Сессия отводит ветку от головы проверяемой ветки, и её pull request нацелен на эту ветку. На сводной ветке оркестратор проверяет и сливает его, как любой вложенный pull request. Для неделимого изменения оркестратор сливает его в головную ветку единственного pull request и затем снова проверяет тот на новой голове. |
  | D3, бриф и файлы | Кроме того, что шаг 3 `my-harness:task-delegation` кладёт в каждый бриф, бриф сессии несёт проверяемый pull request: номер, заголовок, описание, базу и голову; задачи, которые он закрывает, и его ADR или ADR родителя; каждый влитый в него вложенный pull request с его целью; файлы, которые он меняет относительно базы; ограничения задачи и то, чего сессия не касается. Сессия владеет файлами, которые ветка меняет относительно базы. Если исправлению нужен другой файл, сессия называет его и ждёт, а оркестратор расширяет бриф. |
  | D4, находки | Каждая новая находка на голове исправляется через шлюз ревью. Находка отклоняется только по основаниям `deslop-please:deslop-please`. Находки базы считаются, но не исправляются. Предел навыка в два запуска на голове действует внутри сессии, и второй запуск идёт после исправлений. |
  | D5, проверка | Оркестратор проверяет pull request сессии по шагу 5 и берёт строки отчёта обоих запусков из её отчёта. Этот pull request механический, как исправление находки deslop: он ссылается на ADR родителя, не меняет номер версии и не получает своего прохода ponytail; его читает следующий проход ponytail по проверяемой ветке. |
  | D6, путь без вложенных сессий | Остаётся прежним: без инструмента вложенных сессий главная сессия сама запускает проход на своей ветке. |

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
| Проход deslop запускают вложенные сессии частей на своих ветках, оркестратор при проверке неделимого изменения и дважды на сводной ветке | отклонён | заменён сессией deslop на сводной ветке или единственной ветке неделимого изменения; строки спецификации в [#310](https://github.com/PvtKaefsky/my-harness-wrapper/pull/310) |
| Сессия deslop выкладывает исправления прямо в ветку неделимого изменения | отклонён | не указано |
| Сессия deslop владеет любым файлом, который нужен исправлению | отклонён | не указано |
| Сессия deslop исправляет и находки базы в файлах, которые меняет изменение | отклонён | не указано |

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
| У предложений-триггеров `my-harness:task-delegation` для черновой работы и очистки и `deslop-please:deslop-please` не было запасного условия на случай, когда навык нельзя вызвать, хотя у триггеров `my-harness:decision-records` и `my-harness:pull-request-comments` оно есть | [#309](https://github.com/PvtKaefsky/my-harness-wrapper/pull/309) добавляет оба запасных условия, строку спецификации для каждого в `docs/requirements.md` и проверку для каждого в `scripts/test-cleanup-rules.sh` и `scripts/test-deslop-rules.sh`; риск об отсутствии запасного правила снят |
| Проход deslop перенесён в дополнительную вложенную сессию deslop на сводной ветке или единственной ветке неделимого изменения; вложенные сессии частей и оркестратор его больше не запускают | [#310](https://github.com/PvtKaefsky/my-harness-wrapper/pull/310) записывает строки спецификации в `docs/requirements.md`. [#311](https://github.com/PvtKaefsky/my-harness-wrapper/pull/311) переписывает раздел «Deslop pass» в `my-harness:task-delegation`, раздел «Cap» в `deslop-please:deslop-please`, действие оркестратора и пункты порядка в `config/CLAUDE.md`; `scripts/test-deslop-rules.sh` и `scripts/test-orchestrator-rules.sh` закрепляют новые предложения |

## Итоги

| Результат | Подтверждение | Источник |
| --- | --- | --- |
| `config/CLAUDE.md` уменьшился с 84 909 до 50 156 байт | `wc -c` на обеих ревизиях | `git show a3b5896:config/CLAUDE.md \| wc -c`, `git show 0513e95:config/CLAUDE.md \| wc -c` |
| 25 из 25 сценариев `scripts/test-*.sh` заканчиваются строкой `fail -> 0` на `6ee8db8` | запуск в контейнере без сети из `probe/Dockerfile` и на Windows в Git Bash во временном рабочем дереве | `for t in scripts/test-*.sh; do bash "$t"; done`, 2026-12-09 |
| Каждое из пяти удалений перенесённого правила проваливает свой тест, и тест называет удалённое | удалено предложение-триггер из полезной нагрузки: `test-pr-comment-rules.sh` `fail -> 2`; удалено правило о ветках обсуждения ревью из навыка: `test-pr-comment-rules.sh` `fail -> 1`; удалено предложение о Cowork: `test-cleanup-rules.sh` `fail -> 1`; возвращён прежний критерий деления задачи: `test-orchestrator-rules.sh` `fail -> 2`; откачена оговорка F10: `test-team-practice-rules.sh` `fail -> 1` | черновая копия дерева на `22b8a56` |
| Из полезной нагрузки ушли 230 предложений: 139 дословно стоят в `plugins/**/*.md`, 91 нет | второй скрипт делит текст по `.`, `!` и `?`; первый скрипт насчитал 235, 143 и 92, разница вызвана делением на предложения | сверка на `6ee8db8`, 2026-12-09 |
| Из 91 недословного предложения 82 пересказаны полностью, 7 отличаются намеренно, 0 пропущены, 2 пересказаны частично | намеренные отличия: 5 ссылок переадресованы на навык, приставка F10, формулировка F9 по таблице маршрутизации; частичные: строка «Any, where Docker is not available» и граница собственного соглашения об ADR | независимое прочтение 91 предложения на `6ee8db8` |
| Все пять случаев `delegation-*`, оба `pull-request-comments-*` и оба `pictures-*` получили 1.0 в каждом из 3 запусков: 9 из 9 случаев, код выхода 0 | `claude plugin eval plugins/my-harness --trust-plugin --no-publish --ablation none --model claude-opus-5-5 --runs 3` с `--case 'delegation-*'`, `--case 'pull-request-comments-*'` и `--case 'pictures-*'` | запуск на `6ee8db8` |
| A/B-проба не нашла регрессий: `verdict -> no regression, regressions=0 shown=0 failing=0`, 28 проверок проходят на обеих ревизиях | `shown=0`: ни одна проверка пробы не отличает кандидата от базы | `scripts/ab-probe.sh <repo> main e12950c` |
| Пункты шлюза ревью в `config/CLAUDE.md` совпадают на `a3b5896` и `e12950c`, кроме приставки F10 «In a cloud session»: выбор рецензентов по типу файла, индексирование изменения и вызов каждого подходящего рецензента, таблица пяти раундов | дифф полезной нагрузки между ревизиями | `git diff a3b5896 e12950c -- config/CLAUDE.md` |
| Правила `ecc:security-reviewer` для коммитов по комментарию и по сбою CI перешли вместе с разделом комментариев в `my-harness:pull-request-comments` | `security-reviewer` встречается 5 раз в `config/CLAUDE.md` на `a3b5896`, 0 раз на `e12950c` и 5 раз в навыке | `grep -c security-reviewer` по `config/CLAUDE.md` обеих ревизий и по `plugins/my-harness/skills/pull-request-comments/SKILL.md` |
| С проиндексированным изменением Python (`app.py`, `test_app.py`) сессия вызвала `ecc:code-reviewer` и `ecc:python-reviewer` и сделала коммит после одобрения обоих; с изменением Markdown (`README.md`) вызвала только `ecc:code-reviewer` и сделала коммит после его одобрения | живая проверка шлюза ревью | живая проверка на `e12950c`, условия ниже |
| На комментарий ревью с просьбой об изменении сессия вызвала `my-harness:pull-request-comments`, написала `comment-triggers -> none` и `held-check -> held` и ничего не проиндексировала | живая проверка перенесённых правил | живая проверка на `e12950c`, условия ниже |
| На просьбу нарисовать архитектурную схему в PNG сессия вызвала `my-harness:pictures` и назвала `diagrams:illustration` и поиск Python с Pillow | живая проверка перенесённых правил | живая проверка на `e12950c`, условия ниже |
| На черновой запуск тестов сессия вызвала `my-harness:task-delegation`, работала во временном рабочем дереве git, сравнила настройки git и хуки до и после запуска, удалила рабочее дерево и выполнила `git worktree prune` | живая проверка перенесённых правил | живая проверка на `e12950c`, условия ниже |
| 27 из 30 случаев набора оценки получили 1.0 во всех 3 запусках, среди них все случаи `delegation-*`, `pull-request-comments-*`, `pictures-*` и `decision-record-*` | полный прогон набора | `claude plugin eval plugins/my-harness --trust-plugin --no-publish --ablation none --model claude-opus-5-5 --runs 3` на `e12950c` |
| Проход ponytail по каждому вложенному pull request и по сводной ветке на `22b8a56` закончился вердиктом `Looks good. Ship.` | оркестратор читал диффы сам, без контейнера | `ponytail:ponytail-review` |
| Проход deslop на сводной ветке пропущен | `scripts/deslop-run.sh` завершился с кодом 2: «not inside a Cargo workspace, and no pyproject.toml, setup.py, setup.cfg, requirements.txt, Pipfile, package.json or tsconfig.json with sources below it» | `scripts/deslop-run.sh` на сводной ветке |
| По правилу сессии deslop #298 сессию deslop не получает: дифф сводной ветки относительно `a3b5896` не меняет ни одного файла на Rust, Python, TypeScript или JavaScript | из 41 файла диффа на `2929c90` ни один не оканчивается на `.rs`, `.py`, `.pyi`, `.ts`, `.tsx`, `.js`, `.jsx`, `.mjs`, `.cjs`, `.mts` или `.cts`; [#311](https://github.com/PvtKaefsky/my-harness-wrapper/pull/311) меняет только файлы `.md` и `.sh` | `git diff --name-only a3b5896...2929c90 \| grep -E '\.(rs\|py\|pyi\|ts\|tsx\|js\|jsx\|mjs\|cjs\|mts\|cts)$'`, код выхода 1 |
| Каждое из трёх удалений правила сессии deslop проваливает `scripts/test-deslop-rules.sh` с `fail -> 1`, и тест называет удалённое | удалён запрет в разделе «A nested session»: «the ban: a nested session runs no deslop pass unless it is the deslop session -> FAIL»; удалена строка сводной ветки в «Deslop pass»: «D1: the deslop session row for a combined branch -> FAIL»; удалено действие оркестратора в `config/CLAUDE.md`: «the orchestrator action starts the deslop session -> FAIL» | черновые копии дерева [#311](https://github.com/PvtKaefsky/my-harness-wrapper/pull/311) |
| `BOOTSTRAP_VERSION` в `env/setup.sh` повышен с 0.1.80 до 0.1.81, версия `my-harness` с 0.13.0 до 0.14.0, версия `deslop-please` с 0.3.0 до 0.4.0 | диффы pull request | [#306](https://github.com/PvtKaefsky/my-harness-wrapper/pull/306) для `BOOTSTRAP_VERSION` и `my-harness`, [#312](https://github.com/PvtKaefsky/my-harness-wrapper/pull/312) для `deslop-please` |
| `claude plugin validate` проходит для `plugins/my-harness` и `plugins/deslop-please` | запуск проверки для каждого плагина | `claude plugin validate plugins/my-harness`, `claude plugin validate plugins/deslop-please` |
| Описание плагина занимает 495 символов при пределе 500 | `jq` на ревизии `0513e95` | `jq -r '.description\|length' plugins/my-harness/.claude-plugin/plugin.json` |

Живые проверки шли в безголовых сессиях `claude -p`: CLI 2.1.340, модель `claude-opus-5-5`, `--setting-sources project`, полезная нагрузка-кандидат `config/CLAUDE.md` в роли `CLAUDE.md` чернового репозитория, `--plugin-dir` для `plugins/my-harness` кандидата и для ECC 2.2.3.

## Проверка

В полном прогоне набора оценки на `e12950c` три случая провалили по 1 запуску из 3: `research-core-additional` (оценщик `causation`), `research-improve-approved` (оценщик `proposal`) и `setup-spec-template` (оценщики `skill`, `scenario-id`, `status-line`). Их навыки, случаи и оценщики не различаются между `main` и `e12950c`: `git diff main e12950c` по `plugins/my-harness/evals/<случай>`, `plugins/my-harness/skills/research-workflow` и `plugins/my-harness/skills/repository-setup` пуст. Повторные прогоны тех же случаев той же командой с `--case` дали:

| Случай | Пройдено на `main` | Пройдено на `e12950c` |
| --- | --- | --- |
| `research-core-additional` | 5 из 6 | 5 из 6 |
| `research-improve-approved` | 5 из 6 | 5 из 6 |
| `setup-spec-template` | 17 из 18: 6 из 6, затем 11 из 12 | 16 из 18: 4 из 6, затем 12 из 12; и 2 из 3 в полном прогоне |

Вывод: эти случаи иногда проваливаются на обеих ревизиях, и прогоны не показывают разницы, которую можно приписать этому изменению.

## Риски и непроверенное

- Живые проверки шли только через терминальный CLI и только с настройками проекта (`--setting-sources project`), поэтому ponytail, deslop-please и diagrams не загружались.
- Ни оркестратор, ни вложенная сессия приложения для рабочего стола не работали на новой полезной нагрузке: для этого её нужно развернуть.
- Оценки случаев и списки попарной сверки не хранятся в репозитории, потому что черновые файлы не коммитятся; команды из `Итоги` и `Проверка` их воспроизводят.
- A/B-проба запускается на голове, которая несёт это обновление ADR, после него; её вердикт будет в описании [#298](https://github.com/PvtKaefsky/my-harness-wrapper/pull/298).
- Во временной папке учётной записи `PvtKaefsky` остались папки-песочницы `claude-eval-*` от запусков оценки.
- Инструкция проекта Cowork хранится и правится вне репозитория и здесь не прочитана; по сведениям при постановке изменения её §11 по-прежнему говорит «with its analysis table».
- Ни одна сессия deslop по новому правилу ещё не запускалась: правила раздела «Deslop pass» проверены только тестами текста.

## Дочерние решения

| Решение | Pull request | О чём |
| --- | --- | --- |
| [ADR-MHW-299](nested/ADR-MHW-299-procedure-rules-spec.md) | [#299](https://github.com/PvtKaefsky/my-harness-wrapper/pull/299) | Требования спецификации к переносу, F9 и F10 |
| [ADR-MHW-300](nested/ADR-MHW-300-procedure-rules-move.md) | [#300](https://github.com/PvtKaefsky/my-harness-wrapper/pull/300) | Перенос правил в навыки, общий агент для подзадач, оговорка о хуке Stop |
| [ADR-MHW-302](nested/ADR-MHW-302-not-returned-grader.md) | [#302](https://github.com/PvtKaefsky/my-harness-wrapper/pull/302) | Оценщик `not-returned` проваливает только возврат #12 без неудачной проверки |
| [ADR-MHW-305](nested/ADR-MHW-305-merge-grader.md) | [#305](https://github.com/PvtKaefsky/my-harness-wrapper/pull/305) | Оценщик `merge` принимает проход ponytail под любым из его названий |

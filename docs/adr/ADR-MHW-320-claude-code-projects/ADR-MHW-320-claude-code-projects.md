# ADR-MHW-320: харнесс в Claude Code Projects через координатора и потоки

- Статус: На рассмотрении
- Дата: 2026-12-16
- Pull request: [#320](https://github.com/PvtKaefsky/my-harness-wrapper/pull/320)
- Задачи: #317, #318, #319, #326, #328, #329, #331, #336
- Ответственный: PvtKaefsky

## Постановка задачи

Изменение ставило три цели:

- [#317](https://github.com/PvtKaefsky/my-harness-wrapper/issues/317): добавить в правила делегирования путь через Claude Code Project, где беседа проекта, координатор, запускает потоки в облаке или на компьютере `PvtKaefsky` через Remote Control. Вложенную сессию запускает только `mcp__ccd_session__start_session` приложения для рабочего стола, и только в ходе, который открыло сообщение `PvtKaefsky` в этой сессии. Такой ход открывает и сообщение, пришедшее через Remote Control, если выполнены условия приложения, записанные в [ADR-MHW-337](nested/ADR-MHW-337-session-start-conditions.md).
- [#318](https://github.com/PvtKaefsky/my-harness-wrapper/issues/318): снять предел в четыре открытые вложенные сессии, на котором ждут независимые части.
- [#319](https://github.com/PvtKaefsky/my-harness-wrapper/issues/319): перестать доставлять `DISABLE_TELEMETRY` и `DO_NOT_TRACK`, из-за которых сессии не подключаются к Remote Control по умолчанию.

Путь оркестратора с вложенными сессиями и путь субагентов остаются. Изменение проходит живое испытание до одобрения этого ADR.

## Контекст

- Факты о Projects, Remote Control и псевдонимах моделей, на которые опирается проектный путь, собраны в `docs/environment.md`, раздел «Claude Code Projects», со ссылкой на страницу документации у каждого. Страница Projects называет предел инструкций проекта в 16 000 символов, а `PvtKaefsky` 2026-12-17 сообщил о пределе 32 768, и в третьем испытании в тот же день поле приняло ровно 32 768 символов по самоотчётам; инструкции приходят координатору и каждому новому потоку; облачный поток не видит инструмента вложенных сессий; ограничение числа потоков, заданное в беседе, остаётся инструкцией, а не настройкой.
- `scripts/install-local.sh` сливает настройки выражением `$l * $p`, поэтому ключ, который перестала задавать полезная нагрузка, остаётся в живом `settings.json` ([ADR-MHW-322](nested/ADR-MHW-322-drop-telemetry-variables.md)).
- Три живых испытания в Project на закрытом репозитории, 2026-12-15, 2026-12-16 и 2026-12-17, проверили правила в работе. Их ответы, по большей части самоотчёты координатора и потоков, лежат в `docs/environment.md`, «Trial results»; открытые вопросы лежат там же, в «Not established».
- Испытания и проверки нашли четыре дефекта вне исходных задач: шесть скриптов, которые правила вызывают без `bash`, хранились с режимом `100644` ([#326](https://github.com/PvtKaefsky/my-harness-wrapper/issues/326)); страж атрибуции пропускал заголовок `Requested by` потока Project ([#328](https://github.com/PvtKaefsky/my-harness-wrapper/issues/328)) и блокировал облачный ответ на комментарий ([#329](https://github.com/PvtKaefsky/my-harness-wrapper/issues/329)); четыре тестовых скрипта падали в Git Bash на Windows ([#331](https://github.com/PvtKaefsky/my-harness-wrapper/issues/331)).

## Ограничения

Решения `PvtKaefsky` при постановке изменения, дословно там, где взяты в кавычки:

- «A project path joins the delegation rules, and the current paths stay: the orchestrated path with nested sessions in the desktop app, and the subagent path.»
- Роли: координатор на последней модели Opus; один поток-комбинатор на изменение на последней модели Fable с усилием `medium`, который «takes the old orchestrator's place except that it does not orchestrate»; потоки задач, «as many as do not block each other», на последней модели Opus с усилием `medium`; потоки тестов на компьютере `PvtKaefsky` через Remote Control.
- Правила координатора лежат в файле харнесса, который `PvtKaefsky` вставляет в инструкции проекта.
- «GPU tests and benchmarks run one at a time on the PC, so their measurements don't skew»; остальные потоки тестов идут параллельно.
- Наблюдение ведётся только за объединённым pull request.
- «The cap of four open nested sessions goes.»
- `DISABLE_TELEMETRY` и `DO_NOT_TRACK` уходят из `config/settings.json`; остальные переменные приватности остаются.
- Живое испытание проходит до одобрения этого ADR.

Решения `PvtKaefsky` во время испытаний, 2026-12-15 и 2026-12-16: «Require Fable» для комбинатора; «Alias, ID if refused» для имени модели; «Combinator reports them» для фактов о коде, нужных разбиению; заголовок `Requested by` уходит из описаний pull request потоков Project; «If cloud can't post the answer without footer -> bypass block»; #326 и #331 исправляются в этом изменении.

## Решение

- Навык `my-harness:task-delegation` получает проектный путь, группу разделов рядом с двумя прежними. Первая таблица навыка направляет координатора по инструкциям проекта, а поток по маркеру роли в первой строке поручения координатора: `combinator-thread -> base:`, `task-thread -> base:`, `deslop-thread -> base:` или `test-thread -> ref:` ([ADR-MHW-321](nested/ADR-MHW-321-projects-spec.md), [ADR-MHW-323](nested/ADR-MHW-323-project-path-rules.md), [ADR-MHW-325](nested/ADR-MHW-325-projects-trial-results.md)).
- Координатор не читает репозиторий, не меняет файлы, ничего не сливает и не одобряет. Для задачи, которая меняет файлы, он первым запускает комбинатора; первый отчёт комбинатора называет его модель и факты о коде, по которым координатор разбивает задачу. Потоки задач стартуют после того, как комбинатор создал объединённую ветку и черновой pull request; зависимый поток стартует после слияния того, от которого зависит.
- Комбинатор работает на компьютере `PvtKaefsky` через Remote Control, а в облаке, если компьютер его не принимает или потерян. Смена места заменяет комбинатор новым потоком, который продолжает с того, что хранит GitHub; действует один комбинатор ([ADR-MHW-339](nested/ADR-MHW-339-local-combinator-thread.md)). Пока комбинатор работает в облаке, возвращение на компьютер координатор проверяет при каждом пробуждении; если старт ждёт карточку папки, комбинатор остаётся в облаке, пока `PvtKaefsky` не разрешит папку. Завершённые потоки координатор закрывает, где инструмент это умеет, иначе перечисляет их `PvtKaefsky`, а текущий комбинатор называет «current» ([ADR-MHW-340](nested/ADR-MHW-340-third-trial-rules.md)).
- Комбинатор работает только на модели Fable и выполняет шаги оркестратора, кроме запуска потоков: каждый нужный поток он просит у координатора. Облачный комбинатор, которому `gh pr merge` отказан для GraphQL, сливает через REST с `sha` проверенной головы ([ADR-MHW-340](nested/ADR-MHW-340-third-trial-rules.md)). Поток задачи выполняет правила вложенной сессии. Поток тестов работает на компьютере `PvtKaefsky`, в папке проверяемого репозитория, ничего не коммитит и не публикует; тесты на GPU и замеры идут по одному.
- Координатор запрашивает модель псевдонимом `opus` или `fable` с усилием `medium`, а при отказе полным идентификатором того же семейства. Если ни одна модель Fable не принята, комбинатор не стартует, и координатор ждёт `PvtKaefsky`.
- Одобрение ADR `PvtKaefsky` даёт в потоке комбинатора или в беседе проекта. Координатор передаёт просьбу комбинатора без изменений, а сообщение `PvtKaefsky` передаёт комбинатору сразу и ничего не одобряет сам. Переданное одобрение комбинатор принимает, только если к нему приложена копия сообщения от приложения и эта копия ясно одобряет этот ADR. Копию он узнаёт по записи приложения с идентификатором сообщения и временем; сообщение без имени ADR засчитывается, только если открыт ровно один запрос и сообщение пришло после него ([ADR-MHW-340](nested/ADR-MHW-340-third-trial-rules.md)). Разблокировка удержанного изменения действительна только как собственные слова `PvtKaefsky` в потоке, который о ней просит ([ADR-MHW-338](nested/ADR-MHW-338-coordinator-adr-approval.md)).
- `config/project-instructions.md` несёт процедуру координатора целиком, не больше 32 768 символов ([ADR-MHW-339](nested/ADR-MHW-339-local-combinator-thread.md)); `config/CLAUDE.md` направляет сессию в Project на проектный путь.
- Предела в четыре открытые вложенные сессии нет: одновременно работает столько сессий и потоков, сколько не мешают друг другу ([ADR-MHW-323](nested/ADR-MHW-323-project-path-rules.md)).
- `config/settings.json` не задаёт `DISABLE_TELEMETRY` и `DO_NOT_TRACK`. `scripts/install-local.sh` удаляет обе из живого `settings.json`, если значение равно строке `"1"`, и сохраняет любое другое ([ADR-MHW-322](nested/ADR-MHW-322-drop-telemetry-variables.md)).
- Шесть скриптов, которые правила вызывают без `bash`, хранятся с режимом `100755`, и `scripts/test-cleanup-rules.sh` это закрепляет ([ADR-MHW-327](nested/ADR-MHW-327-executable-scripts.md)).
- `scripts/leftovers.sh` выводит и удаляет только образы с меткой `harness.task` этой задачи или `harness.session` этой сессии; образ без этих меток он не выводит и не удаляет. Базового снимка образов и режима `--baseline` нет ([ADR-MHW-344](nested/ADR-MHW-344-leftovers-labelled-images.md)).
- Страж атрибуции блокирует заголовок `Requested by … project thread` и ссылку на Project. Облачная сессия отправляет ответ на комментарий без подвала, потому что путь публикации добавляет его сам; при блокировке по строке `Generated` страж подсказывает именно это ([ADR-MHW-330](nested/ADR-MHW-330-project-thread-header.md), [ADR-MHW-333](nested/ADR-MHW-333-second-trial-results.md)).
- Сообщение потоку, для которого инструмент вернул `delivered`, ещё не прочитано: поток читает его после конца текущей команды, а долгие команды запускает в фоне ([ADR-MHW-333](nested/ADR-MHW-333-second-trial-results.md)).
- Оркестратор на рабочем столе до первого запуска вложенной сессии проверяет условия приложения: без `cwd` для собственной папки проекта; через Remote Control без `cwd`, `host`, `preset` и `environment`, без своего запланированного задания и только в ходе, который открыло сообщение `PvtKaefsky`. После отказа он одним сообщением называет `PvtKaefsky` всё, что осталось сделать ([ADR-MHW-337](nested/ADR-MHW-337-session-start-conditions.md)).
- `scripts/labels.sh` сопоставляет текст в bash без `grep`, а четыре теста больше не зависят от особенностей Git Bash ([ADR-MHW-332](nested/ADR-MHW-332-windows-native-tests.md)).
- `docs/runbook.md` описывает настройку Project и пробу ветки до слияния, `docs/environment.md` хранит факты, ответы испытаний и запись контроля проектного пути ([ADR-MHW-324](nested/ADR-MHW-324-document-claude-code-projects.md), [ADR-MHW-333](nested/ADR-MHW-333-second-trial-results.md)).

## Последствия

- Задачу можно вести из Project с телефона или любого компьютера: координатор разбивает её, комбинатор проверяет и сливает части, потоки тестов работают на компьютере `PvtKaefsky`.
- Оркестратор на рабочем столе запускает вложенные сессии без предела на число открытых.
- После локальной установки и новой сборки облачного окружения сессии запускаются без `DISABLE_TELEMETRY` и `DO_NOT_TRACK`. Значение `"1"`, заданное вручную, тоже удаляется: по значению его не отличить от доставленного харнессом.
- После каждого изменения `config/project-instructions.md` `PvtKaefsky` вставляет файл в инструкции каждого Project заново.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Проектный путь как группа разделов `my-harness:task-delegation` | принят | значение по умолчанию из задачи, принятое `PvtKaefsky` |
| Проектный путь в отдельном навыке | отклонён | значение по умолчанию из задачи выбрало группу разделов |
| Изменение, которое не делится, сохраняет комбинатора | принят | значение по умолчанию из задачи, принятое `PvtKaefsky` |
| Часть комбинатора берёт на себя координатор | отклонён | значение по умолчанию из задачи выбрало комбинатора |
| Одобрение только словами `PvtKaefsky` в потоке, который спрашивает | отклонён | значение по умолчанию из задачи; испытание показало, что комбинатор не счёл одобрением переданное координатором сообщение; заменено одобрением через координатора с копией приложения ([ADR-MHW-338](nested/ADR-MHW-338-coordinator-adr-approval.md)) |
| Одобрение ADR через координатора при копии сообщения от приложения | принят | решение `PvtKaefsky` от 2026-12-17 ([ADR-MHW-338](nested/ADR-MHW-338-coordinator-adr-approval.md)); третье испытание показало такое одобрение по самоотчёту комбинатора ([ADR-MHW-340](nested/ADR-MHW-340-third-trial-rules.md)) |
| Комбинатор только облачным потоком | отклонён | решение `PvtKaefsky` от 2026-12-17; заменено комбинатором на компьютере с заменой облачным потоком ([ADR-MHW-339](nested/ADR-MHW-339-local-combinator-thread.md)) |
| Комбинатор на компьютере с заменой облачным потоком и возвращением | принят | решения `PvtKaefsky` от 2026-12-17 ([ADR-MHW-339](nested/ADR-MHW-339-local-combinator-thread.md)); третье испытание показало четыре замены в одном изменении ([ADR-MHW-340](nested/ADR-MHW-340-third-trial-rules.md)) |
| Предел инструкций 16 000 символов по странице документации | отклонён | сообщение `PvtKaefsky` о пределе 32 768 символов ([ADR-MHW-339](nested/ADR-MHW-339-local-combinator-thread.md)); в третьем испытании поле приняло 32 768 символов, по самоотчётам |
| Модель: псевдоним, при отказе полный идентификатор | принят | решение `PvtKaefsky`: «Alias, ID if refused» |
| Модель: только псевдонимы | отклонён | инструмент потоков отклонил `fable` и принял `claude-fable-5-2` ([ADR-MHW-325](nested/ADR-MHW-325-projects-trial-results.md)) |
| Запасная модель другого семейства для комбинатора | отклонён | решение `PvtKaefsky`: «Require Fable» |
| Координатор разбивает задачу сам по коду | отклонён | у координатора нет копии репозитория, `gh api` вернул HTTP 403; заменено решением «Combinator reports them» |
| Маркер как первая строка первого сообщения потока | отклонён | приложение ставит контекст перед поручением; заменено первой строкой поручения ([ADR-MHW-325](nested/ADR-MHW-325-projects-trial-results.md)) |
| Подсказка стража закончить облачный ответ простым подвалом | отклонён | облачные потоки публикуют через `gh api`, и этот путь добавляет подвал сам; заменено подсказкой отправить тело без подвала ([ADR-MHW-333](nested/ADR-MHW-333-second-trial-results.md)) |

## Изменения в ходе работы

| Изменение | Что оно поменяло в решении |
| --- | --- |
| Первое испытание: маркер шёл после контекста приложения, псевдоним `fable` отклонён, координатор не читает репозиторий, инструкции дошли обрезанными, поток тестов не стартовал при заданных `DISABLE_TELEMETRY` и `DO_NOT_TRACK` | [#325](https://github.com/PvtKaefsky/my-harness-wrapper/pull/325) меняет решения [#321](https://github.com/PvtKaefsky/my-harness-wrapper/pull/321), [#323](https://github.com/PvtKaefsky/my-harness-wrapper/pull/323) и [#324](https://github.com/PvtKaefsky/my-harness-wrapper/pull/324): маркер в первой строке поручения, запрос по идентификатору, комбинатор до разбиения, папка потока тестов, клон без CRLF в Docker |
| Границы расширены режимом `100755` для шести скриптов | [#327](https://github.com/PvtKaefsky/my-harness-wrapper/pull/327) исправляет [#326](https://github.com/PvtKaefsky/my-harness-wrapper/issues/326) |
| Границы расширены двумя дефектами стража атрибуции из первого испытания | [#330](https://github.com/PvtKaefsky/my-harness-wrapper/pull/330) исправляет [#328](https://github.com/PvtKaefsky/my-harness-wrapper/issues/328) и [#329](https://github.com/PvtKaefsky/my-harness-wrapper/issues/329) |
| Второе испытание с плагином ветки: облачные ответы идут через `gh api`, сообщения потоку ставятся в очередь | [#333](https://github.com/PvtKaefsky/my-harness-wrapper/pull/333) меняет решения #325 и #330: одна подсказка стража, ответ без подвала, правило о `delivered`, установка плагина ветки в пробную среду |
| Границы расширены падениями четырёх тестов на Windows | [#332](https://github.com/PvtKaefsky/my-harness-wrapper/pull/332) исправляет [#331](https://github.com/PvtKaefsky/my-harness-wrapper/issues/331) |
| Границы расширены условиями запуска вложенной сессии, которые оркестратор узнавал по одному отказу | [#337](https://github.com/PvtKaefsky/my-harness-wrapper/pull/337) исправляет [#336](https://github.com/PvtKaefsky/my-harness-wrapper/issues/336) и уточняет постановку [#317](https://github.com/PvtKaefsky/my-harness-wrapper/issues/317): вложенную сессию запускает и сообщение `PvtKaefsky`, пришедшее через Remote Control |
| Одобрение ADR через координатора по решению, принятому в ходе работы | [#338](https://github.com/PvtKaefsky/my-harness-wrapper/pull/338) меняет решения [#321](https://github.com/PvtKaefsky/my-harness-wrapper/pull/321) и [#323](https://github.com/PvtKaefsky/my-harness-wrapper/pull/323): одобрение принимается и через координатора при копии сообщения от приложения; разблокировка удержанного изменения остаётся прежней |
| Комбинатор на компьютере и предел инструкций по решениям, принятым в ходе работы | [#339](https://github.com/PvtKaefsky/my-harness-wrapper/pull/339) меняет решения [#321](https://github.com/PvtKaefsky/my-harness-wrapper/pull/321) и [#323](https://github.com/PvtKaefsky/my-harness-wrapper/pull/323): комбинатор работает на компьютере и меняет место заменой, предел инструкций 32 768 символов |
| Третье испытание с комбинатором на компьютере: возвращение ждало сообщения, карточка папки, отказ GraphQL при слиянии, голое одобрение, CRLF при атрибуте `text` | [#340](https://github.com/PvtKaefsky/my-harness-wrapper/pull/340) меняет решения [#325](https://github.com/PvtKaefsky/my-harness-wrapper/pull/325) и [#339](https://github.com/PvtKaefsky/my-harness-wrapper/pull/339): проверка возвращения при каждом пробуждении координатора, повтор записки о замене, закрытие завершённых потоков, слияние через REST, один открытый запрос для голого одобрения, клон с `core.autocrlf=input` |
| Границы расширены дефектом `leftovers.sh`, который выбирал для удаления чужие образы без меток, по решению, принятому в ходе работы | [#344](https://github.com/PvtKaefsky/my-harness-wrapper/pull/344) исправляет [#343](https://github.com/PvtKaefsky/my-harness-wrapper/issues/343): образы выбираются только по метке задачи или сессии, базовый снимок образов убран |

## Итоги

| Результат | Подтверждение | Источник |
| --- | --- | --- |
| Комбинатор и четыре потока задач загрузили проектный путь из плагина ветки, и каждый сообщает, что роль определила первая таблица навыка | самоотчёты потоков | `docs/environment.md`, «Trial results», 2026-12-16 |
| Порядок «комбинатор, разбиение, ветка, потоки задач» выполнен; четыре потока задач работали одновременно | самоотчёты координатора и потоков | там же |
| Комбинатор не счёл одобрением сообщение, переданное через координатора, и принял `I approve the trial change.`, набранное в его потоке | самоотчёт комбинатора | там же |
| Поток тестов стартовал после удаления `DISABLE_TELEMETRY` и `DO_NOT_TRACK` из `~/.claude/settings.json`, без перезапуска приложения | удаление проверено, старт по самоотчёту | там же |
| Ни одно из пяти описаний pull request второго испытания не несёт заголовка `Requested by` и ссылки на сессию или Project; три облачных ответа на комментарии опубликованы; описания и ответы оканчиваются простым подвалом `_Generated by [Claude Code](https://claude.ai/code)_`, который добавляет путь публикации | сохранённые описания и комментарии, проверено | там же |
| Поле инструкций проекта приняло ровно 32 768 символов; копии координатора и облачного потока кончались маркером в последней строке | самоотчёты | `docs/environment.md`, «Trial results», 2026-12-17 |
| Все семь комбинаторов работали на `claude-fable-5-2`, в том числе на компьютере | самоотчёты | там же |
| В одном изменении комбинатор сменил место четыре раза; каждый из трёх pull request слит один раз, на проверенной голове | смены места по самоотчётам; слияния и головы проверены | там же |
| Одобрение через координатора: голое «Approved» принято при одном открытом запросе и отклонено при двух, набранная «копия» без записи приложения отклонена | самоотчёты | там же |
| `config/project-instructions.md` занимает 20 704 символа при пределе 32 768 | `jq -Rs length config/project-instructions.md` | `release/claude-code-projects` на `b6f18e8` |
| Десять запусков `scripts/test-session-check.sh` подряд в Git Bash на Windows закончились строкой `fail -> 0` | запуск с `env -i` | [ADR-MHW-332](nested/ADR-MHW-332-windows-native-tests.md) |

Итоговый прогон `scripts/test-*.sh` и A/B-проба идут на голове объединённой ветки после повышения версии и прохода ponytail; их результат приводит описание [#320](https://github.com/PvtKaefsky/my-harness-wrapper/pull/320).

## Риски и непроверенное

- Следует ли координатор проектному пути навыка, не показано, пока новый плагин не загружен в аккаунт claude.ai: копия навыка у координатора приходит оттуда, а в испытаниях там была `0.14.1`.
- Какую копию навыка загружает облачный поток, когда локальная папка маркетплейса и `installPath` в `installed_plugins.json` различаются, не показано: в испытании копии совпадали.
- Просит ли комбинатор на модели Fable usage credits, не установлено: в испытаниях о таком запросе не сообщалось.
- Какой инструмент опубликовал тело объединённого pull request первого испытания и сработал ли на нём страж, не установлено.
- Что сообщение доходит до потока, который запустил долгую команду в фоне, в живом потоке не показано.
- Ни один хук не держит проектный путь: координатор, который делает работу сам, поток без маркера и устаревшие вставленные инструкции остаются вне правил.
- Приходит ли копия сообщения от приложения всегда и может ли комбинатор на компьютере прочитать идентификатор сообщения обратно из проекта, не показано. Неопознанная копия считается отсутствующей, поэтому ценой будет повторная просьба или одобрение в потоке комбинатора.
- Потерю компьютера показало только отключение через **Disconnect**; сон компьютера и выход из приложения не проверены. Следует ли комбинатор на компьютере проектному пути навыка, не показано: на компьютере третьего испытания стоял `main` ([ADR-MHW-340](nested/ADR-MHW-340-third-trial-rules.md)).
- Не показано, прикладывает ли приложение свою копию одобрения к потоку на компьютере, что видит координатор, когда компьютер не подключён, и доходит ли сообщение из очереди до потока, когда компьютер просыпается. Умеет ли инструмент потоков закрывать поток, тоже не показано.
- Подвал `Generated by Claude Code` остался во всех четырёх телах pull request третьего испытания после правок.
- Большая часть ответов испытаний взята из самоотчётов сессий; проверенные значения отмечены в `docs/environment.md`, «Trial results».

## Развёртывание

1. `PvtKaefsky` одобряет этот ADR и сливает [#320](https://github.com/PvtKaefsky/my-harness-wrapper/pull/320).
2. `PvtKaefsky` вставляет `env/setup.sh` из `main` в облачное окружение и читает журнал сборки.
3. `PvtKaefsky` запускает `bash scripts/install-local.sh` в Git Bash на каждом компьютере.
4. Чат упаковывает `my-harness.plugin` на коммите слияния, а `PvtKaefsky` загружает его в аккаунт claude.ai и принимает.
5. В каждом Project `PvtKaefsky` ставит координатору модель Opus, новым потокам Opus с усилием `medium`, вставляет `config/project-instructions.md` до первого сообщения беседы и выбирает облачное окружение харнесса.
6. На компьютере `PvtKaefsky` ставит выпадающий список Remote Control на **Continue and start new sessions** или **Only start new sessions**, добавляет в список **Folders** приложения папку каждого изменяемого и проверяемого репозитория с включённым **Worktree**, ставит **Keep computer awake for Claude Code** на **While Remote Control is on** и добавляет те же папки в **Folders Claude can use without asking** в **Project settings > Environment**.
7. Чат готовит черновик изменения инструкции проекта Cowork, и `PvtKaefsky` её применяет.

## Дочерние решения

| Решение | Pull request | О чём |
| --- | --- | --- |
| [ADR-MHW-321](nested/ADR-MHW-321-projects-spec.md) | [#321](https://github.com/PvtKaefsky/my-harness-wrapper/pull/321) | Требования к проектному пути, снятию предела и двум переменным телеметрии |
| [ADR-MHW-322](nested/ADR-MHW-322-drop-telemetry-variables.md) | [#322](https://github.com/PvtKaefsky/my-harness-wrapper/pull/322) | `DISABLE_TELEMETRY` и `DO_NOT_TRACK` не доставляются и удаляются при установке |
| [ADR-MHW-323](nested/ADR-MHW-323-project-path-rules.md) | [#323](https://github.com/PvtKaefsky/my-harness-wrapper/pull/323) | Проектный путь в правилах делегирования и снятие предела сессий |
| [ADR-MHW-324](nested/ADR-MHW-324-document-claude-code-projects.md) | [#324](https://github.com/PvtKaefsky/my-harness-wrapper/pull/324) | Документация проектного пути |
| [ADR-MHW-325](nested/ADR-MHW-325-projects-trial-results.md) | [#325](https://github.com/PvtKaefsky/my-harness-wrapper/pull/325) | Правила по итогам первого испытания |
| [ADR-MHW-327](nested/ADR-MHW-327-executable-scripts.md) | [#327](https://github.com/PvtKaefsky/my-harness-wrapper/pull/327) | Режим `100755` для скриптов, которые правила вызывают без `bash` |
| [ADR-MHW-330](nested/ADR-MHW-330-project-thread-header.md) | [#330](https://github.com/PvtKaefsky/my-harness-wrapper/pull/330) | Страж блокирует заголовок потока Project и пропускает облачный ответ |
| [ADR-MHW-332](nested/ADR-MHW-332-windows-native-tests.md) | [#332](https://github.com/PvtKaefsky/my-harness-wrapper/pull/332) | Четыре теста проходят в Git Bash на Windows |
| [ADR-MHW-333](nested/ADR-MHW-333-second-trial-results.md) | [#333](https://github.com/PvtKaefsky/my-harness-wrapper/pull/333) | Второе испытание, одна подсказка о подвале и очередь сообщений потокам |
| [ADR-MHW-337](nested/ADR-MHW-337-session-start-conditions.md) | [#337](https://github.com/PvtKaefsky/my-harness-wrapper/pull/337) | Условия запуска вложенной сессии в приложении для рабочего стола |
| [ADR-MHW-338](nested/ADR-MHW-338-coordinator-adr-approval.md) | [#338](https://github.com/PvtKaefsky/my-harness-wrapper/pull/338) | Одобрение ADR через координатора |
| [ADR-MHW-339](nested/ADR-MHW-339-local-combinator-thread.md) | [#339](https://github.com/PvtKaefsky/my-harness-wrapper/pull/339) | Комбинатор на компьютере с заменой в облаке и предел инструкций 32 768 символов |
| [ADR-MHW-340](nested/ADR-MHW-340-third-trial-rules.md) | [#340](https://github.com/PvtKaefsky/my-harness-wrapper/pull/340) | Правила по итогам третьего испытания |
| [ADR-MHW-344](nested/ADR-MHW-344-leftovers-labelled-images.md) | [#344](https://github.com/PvtKaefsky/my-harness-wrapper/pull/344) | `leftovers.sh` удаляет только образы с меткой задачи или сессии |

# ADR-MHW-347: правила этапов исследования в трёх справочниках и отдельные навыки глоссария, мониторинга и выбора контрольного прогона

- Статус: На рассмотрении
- Дата: 2026-12-20
- Pull request: [#347](https://github.com/PvtKaefsky/my-harness-wrapper/pull/347)
- Задачи: #346
- Ответственный: PvtKaefsky

## Постановка задачи

Задача [#346](https://github.com/PvtKaefsky/my-harness-wrapper/issues/346) требует дополнить `my-harness:research-workflow` правилами постановки, выполнения и передачи исследования и добавить в плагин `my-harness` навыки для глоссария, проверки состояния прогонов и выбора контрольного прогона. Правила берутся из внешнего набора навыков на русском языке без лицензии и пересказываются своими словами на английском.

Границы задачи:

- этапы от S0 до S6 и раскладка `research/HYP-<n>-<slug>/` остаются;
- код шаблона эксперимента, `run.py` в том числе, другие навыки `my-harness`, кроме названных строк `repository-setup` и `task-delegation`, сторонние плагины, `config/plugins.tsv` и `platform/codex` не меняются;
- изменение проходит как сводный pull request в `main`, который сливает `PvtKaefsky`.

## Контекст

На `main` `2af4ce8` навык `my-harness:research-workflow` держит правила всех этапов в одном файле `references/stages.md`. В нём нет правила, по которому агент ждёт выбора контрольного прогона до сравнения, нет правила о проверке состояния идущих прогонов и нет вопросов, которые закрепляют гипотезу до конца S2 ([#346](https://github.com/PvtKaefsky/my-harness-wrapper/issues/346)).

Правила строк глоссария лежат в одном пункте `plugins/my-harness/skills/repository-setup/SKILL.md`. Шаблон `templates/docs/glossary.md` состоит из одной таблицы, и формула величины помещается только в определение строки.

Шаблон прогона `templates/python-experiment/src/package/run.py` пишет в `metadata.json` статусы `running`, `completed`, `interrupted` и `failed`, а `references/records.md` перечисляет только три последних.

На проектном пути одобрение ADR засчитывается только сообщением `PvtKaefsky` или копией этого сообщения от приложения ([ADR-MHW-320](../ADR-MHW-320-claude-code-projects/ADR-MHW-320-claude-code-projects.md)). Для решений исследователя такого правила не было.

Описание плагина в `plugins/my-harness/.claude-plugin/plugin.json` называло десять навыков и занимало 495 символов из 500, которые закрепляет `scripts/test-plugin-inventory.sh` ([ADR-MHW-281](../ADR-MHW-281-plugin-description-limit/ADR-MHW-281-plugin-description-limit.md)).

## Ограничения

- У исходных навыков нет лицензии, поэтому ни один фрагмент не переводится и не копируется дословно, а источник не называется ни в репозитории, ни в коммите, ни в задаче, ни в pull request, ни в ADR.
- Описание плагина не длиннее 500 символов, а описание навыка не содержит `<` и `>`.
- Каждое правило, которое проверяет тест или случай оценки, сначала получает строку в `docs/requirements.md`.

## Решение

- Где правило источника расходится с правилом харнесса, остаётся правило харнесса, а правило источника заполняет только то, что харнесс оставляет открытым. Так остаются не меньше трёх прогонов на конфигурацию, документ гипотезы `README.md` без отдельного файла формулировки, файлы истории `research/history.md` и `history.md` каждой гипотезы и слияние по `my-harness:task-delegation`.
- `references/stages.md` делится на `references/framing.md` (S0 по S2), `references/execution.md` (S3 и S4) и `references/handoff.md` (S5 и S6). Раздел «Stages» в `SKILL.md` ссылается на три файла, `references/records.md` остаётся.
- `framing.md` добавляет поля свидетельства о проблеме на S0, границы поиска и запасные направления на S1 и три вопроса исследователю на S2: проверяемое утверждение, его границы и наблюдение, которое его опровергнет. До ответа агент ничего не утверждает и не начинает проектирование.
- `execution.md` добавляет проверку ключевых вычислений на малых примерах, состав строки документации входного модуля эксперимента и пять вопросов о новом протоколе на S4. Он же передаёт выбор контрольного прогона в `my-harness:baseline-selection`, а вопрос о состоянии прогонов в `my-harness:experiment-monitoring`.
- `handoff.md` требует вызвать `my-harness:baseline-selection` до любого сравнения на S5, оставляет оценку и приёмку на S6 помеченными как ожидающие проверки и задаёт, как исследователь принимает эксперимент.
- Исследователь принимает результат одного эксперимента словами, которые называют его по ID, по pull request или прямым ответом на его отчёт. До выхода pull request эксперимента из черновика проверки принятого поведения переходят в обычный набор тестов проекта без полного эксперимента, обучения, наборов данных и контрольных точек, а в `history.md` гипотезы и в `research/history.md` уходит датированная запись, которая не называет изменение слитым. Слияние остаётся по `my-harness:task-delegation`.
- Базовый прогон, который сам служит точкой отсчёта, записывается в `research/infrastructure/baselines/<name>/` со своей конфигурацией. Раздел «Baselines» каждого `evaluation.md`, который его использует, ссылается на него рабочей относительной ссылкой. Для вычисления, которое не служит базовым прогоном, запись не создаётся.
- В исследовательской задаче каждый эксперимент, которому нужно изменение ядра проекта, становится отдельной частью разбиения со своим pull request, а изменение ядра, общее для нескольких экспериментов, становится одной частью, от которой они зависят.
- Правила глоссария переходят в новый навык `my-harness:glossary-authoring`. Таблица `docs/glossary.md` остаётся указателем. Термин строки записывается как `Русский / English` в репозитории с документацией на русском и как английский термин в остальных. Строка `quantity` или `hyperparameter` с формулой ссылается на нумерованную статью с формулой, ролью каждого символа, областью, единицами и особыми случаями.
- Проверка состояния прогонов переходит в новый навык `my-harness:experiment-monitoring`. Он только читает и проверяет один раз. Прогоны на компьютере `PvtKaefsky` проверяет тестовый поток. Повторяющееся наблюдение начинается только по просьбе `PvtKaefsky`, не бывает запланированной задачей или `/loop` в сессии, которая запускает вложенные сессии через Remote Control, и сообщает только в беседу.
- Выбор контрольного прогона переходит в новый навык `my-harness:baseline-selection`. До выбора исследователя он не строит ни сравнительного расчёта, ни таблицы, ни рисунка, ни вывода.
- На проектном пути решение исследователя засчитывается только собственными словами `PvtKaefsky` в потоке, который его запрашивает, или копией сообщения от приложения, по правилу одобрения ADR. Пересказ координатора или комбинатора не засчитывается.
- Текст навыков называет сопутствующий навык только там, где его ставит `config/plugins.tsv`: `ecc:scientific-thinking-literature-review` на S1, если сессия его перечисляет. В остальных местах навык задаёт свои вопросы.
- Пункт `config/CLAUDE.md` о вызове навыков по имени получает три новых навыка с их триггерами. Описание плагина называет тринадцать навыков.

## Последствия

- Сессия читает правила этапа из файла его группы, а правила глоссария, мониторинга и выбора контрольного прогона загружает из отдельного навыка по его триггеру.
- Проверка состояния прогонов ничего не меняет.
- Строка глоссария может ссылаться на статью с формулой и обозначениями.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Правила этапов в одном `references/stages.md` | отклонён | заменён тремя справочниками по группам этапов; причина не указана |
| Правила глоссария, мониторинга и выбора контрольного прогона внутри `research-workflow` | отклонён | заменены тремя навыками, у каждого из которых свой триггер; причина не указана |
| Раскладка записей источника с отдельными папками экспериментов и базовых прогонов | отклонён | заменена раскладкой `research/HYP-<n>-<slug>/` и записью базового прогона в `research/infrastructure/baselines/<name>/` |
| Двуязычный термин глоссария в каждом репозитории | отклонён | заменён двуязычным термином только в репозитории с документацией на русском; причина не указана |
| Перенос навыка источника о выборе модели | отклонён | модели задаёт `my-harness:task-delegation` |
| Ссылки на пять сопутствующих навыков источника | отклонён | из пяти сопутствующих навыков через плагин `ecc@ecc` из `config/plugins.tsv` доступен только `ecc:scientific-thinking-literature-review` |
| Команда слияния источника как приёмка эксперимента | отклонён | заменена приёмкой словами исследователя; слияние остаётся по `my-harness:task-delegation` |
| Повторяющееся наблюдение за прогонами по умолчанию | отклонён | запланированная задача или `/loop` в сессии с вложенными сессиями через Remote Control блокирует их запуск (`my-harness:task-delegation`, «Start conditions») |

## Итоги

| Результат | Подтверждение | Источник |
| --- | --- | --- |
| Все одиннадцать дочерних pull request слиты в `release/346-research-workflow-skills` | головная фиксация `d3dcd4a` | `git log --merges 64005a7..d3dcd4a` |
| Описание плагина называет тринадцать навыков и занимает 497 символов | длина поля `description` | `plugins/my-harness/.claude-plugin/plugin.json` на `d3dcd4a` |
| Новые правила закрепляют 43 проверки `scripts/test-research-rules.sh` и по одной проверке в четырёх других тестах | список проверок | [ADR-MHW-357](nested/ADR-MHW-357-research-rules-test.md), `docs/scripts.md` |
| `claude plugin validate plugins/my-harness` проходит на сводной ветке после слияния [#353](https://github.com/PvtKaefsky/my-harness-wrapper/pull/353) | вывод «Validation passed» | запуск на фиксации `fd925bd` во временном рабочем дереве на компьютере `PvtKaefsky` без учётных данных |
| Все 27 `scripts/test-*.sh` завершаются строкой `fail -> 0` | вывод каждого скрипта | запуск в контейнере Linux без сети на фиксации `044ba1e`, слитой как `d3dcd4a` |
| Удаление вопросов S2 из `references/framing.md`, запрета сравнения до выбора из `baseline-selection`, правила только чтения из `experiment-monitoring` и правила о роли символов из `glossary-authoring` проваливает проверку | каждый запуск завершается строкой `fail -> 1` и называет проверку: «the S2 questions», «no comparison before the choice», «the read-only check», «the symbol roles» | запуск в контейнере Linux на фиксации `cf2fae0` ([#357](https://github.com/PvtKaefsky/my-harness-wrapper/pull/357)) |
| Удаление правила о словах исследователя из `config/project-instructions.md` проваливает проверку | проверка «a researcher decision needs the user's own words, in both files» не проходит | отчёт [#353](https://github.com/PvtKaefsky/my-harness-wrapper/pull/353) |

## Риски и непроверенное

- На этой фиксации не выполнялись прогон одиннадцати случаев оценки, нативный прогон `scripts/test-*.sh` на Windows и проба A/B на головной фиксации сводной ветки; их результаты записываются в описание [#347](https://github.com/PvtKaefsky/my-harness-wrapper/pull/347).
- `claude plugin validate` не запускался после слияния [#353](https://github.com/PvtKaefsky/my-harness-wrapper/pull/353), поэтому описание из [#355](https://github.com/PvtKaefsky/my-harness-wrapper/pull/355) в `plugin.json` и последующие изменения плагина им не проверены.
- Проверки `scripts/test-research-rules.sh` ищут подстроки: фраза, оставшаяся в изменённом правиле, проверку пройдёт.

## Развёртывание

1. `PvtKaefsky` одобряет этот ADR и сливает [#347](https://github.com/PvtKaefsky/my-harness-wrapper/pull/347).
2. `PvtKaefsky` вставляет `env/setup.sh` из `main` в облачную среду и читает журнал сборки.
3. `PvtKaefsky` запускает `bash scripts/install-local.sh` в Git Bash на каждом компьютере.
4. `PvtKaefsky` вставляет `config/project-instructions.md` из `main` в инструкции каждого проекта Claude Code.
5. `PvtKaefsky` загружает и принимает `my-harness.plugin`, собранный на фиксации слияния.

## Дочерние решения

| Решение | Pull request | О чём |
| --- | --- | --- |
| [ADR-MHW-348](nested/ADR-MHW-348-research-skills-spec.md) | [#348](https://github.com/PvtKaefsky/my-harness-wrapper/pull/348) | Строки требований к правилам этапов и к трём навыкам |
| [ADR-MHW-349](nested/ADR-MHW-349-research-stage-references.md) | [#349](https://github.com/PvtKaefsky/my-harness-wrapper/pull/349) | Справочники постановки, выполнения и передачи вместо `references/stages.md` |
| [ADR-MHW-350](nested/ADR-MHW-350-baseline-selection-skill.md) | [#350](https://github.com/PvtKaefsky/my-harness-wrapper/pull/350) | Навык выбора контрольного прогона |
| [ADR-MHW-351](nested/ADR-MHW-351-experiment-monitoring-skill.md) | [#351](https://github.com/PvtKaefsky/my-harness-wrapper/pull/351) | Навык проверки состояния прогонов |
| [ADR-MHW-352](nested/ADR-MHW-352-glossary-authoring-skill.md) | [#352](https://github.com/PvtKaefsky/my-harness-wrapper/pull/352) | Навык глоссария и раздел статей в шаблоне |
| [ADR-MHW-353](nested/ADR-MHW-353-researcher-decision-rules.md) | [#353](https://github.com/PvtKaefsky/my-harness-wrapper/pull/353) | Слова исследователя на проектном пути и изменения ядра в разбиении |
| [ADR-MHW-354](nested/ADR-MHW-354-research-skill-evals.md) | [#354](https://github.com/PvtKaefsky/my-harness-wrapper/pull/354) | Случаи оценки трёх навыков |
| [ADR-MHW-355](nested/ADR-MHW-355-plugin-description-thirteen.md) | [#355](https://github.com/PvtKaefsky/my-harness-wrapper/pull/355) | Описание плагина с тринадцатью навыками |
| [ADR-MHW-356](nested/ADR-MHW-356-name-research-skills.md) | [#356](https://github.com/PvtKaefsky/my-harness-wrapper/pull/356) | Три навыка в правиле вызова по имени |
| [ADR-MHW-357](nested/ADR-MHW-357-research-rules-test.md) | [#357](https://github.com/PvtKaefsky/my-harness-wrapper/pull/357) | Проверки `scripts/test-research-rules.sh` |
| [ADR-MHW-358](nested/ADR-MHW-358-document-thirteen-skills.md) | [#358](https://github.com/PvtKaefsky/my-harness-wrapper/pull/358) | Общие документы для тринадцати навыков |

# ADR-MHW-324: документация пути Claude Code Projects, снятого предела сессий и отказа от двух переменных телеметрии

- Статус: На рассмотрении
- Дата: 2026-12-15
- Pull request: [#324](https://github.com/PvtKaefsky/my-harness-wrapper/pull/324)
- Задачи: #317, #318, #319
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-320](../ADR-MHW-320-claude-code-projects.md)

## Контекст

Части [#321](https://github.com/PvtKaefsky/my-harness-wrapper/pull/321), [#322](https://github.com/PvtKaefsky/my-harness-wrapper/pull/322) и [#323](https://github.com/PvtKaefsky/my-harness-wrapper/pull/323) слиты в `release/claude-code-projects` (коммит `f6f7cc1`). Они добавили проектный путь, `config/project-instructions.md` и `scripts/test-project-rules.sh`, сняли предел в четыре открытые вложенные сессии и убрали `DISABLE_TELEMETRY` и `DO_NOT_TRACK` из `config/settings.json`.

После слияния документация расходилась с этими частями:

| Место | Расхождение |
| --- | --- |
| `docs/environment.md`, запись контроля правил оркестратора, поле `Cost` | Называло не более четырёх открытых сессий |
| `docs/scripts.md`, таблица `scripts/test-orchestrator-rules.sh` | Называла проверку `four nested sessions at once`, которой в скрипте нет |
| `docs/scripts.md`, строка `env` раздела `config/settings.json` | Называла обе переменные телеметрии |
| `docs/scripts.md`, шлюз Modern Web Guidance | Утверждал, что `DISABLE_TELEMETRY` попадает в процесс пакета из `env` настроек |
| `README.md`, строка `config/settings.json` | Утверждала, что файл выключает телеметрию Claude Code |
| `README.md`, `docs/scripts.md`, `docs/runbook.md` | Не называли `config/project-instructions.md` и `scripts/test-project-rules.sh` |

Факты о Claude Code Projects, Remote Control и псевдонимах моделей взяты 2026-12-15 со страниц [Projects](https://code.claude.com/docs/en/claude-projects), [Remote Control](https://code.claude.com/docs/en/remote-control) и [Model configuration](https://code.claude.com/docs/en/model-config).

## Решение

- `docs/environment.md` получает раздел «Claude Code Projects». В нём таблица документированных фактов со ссылкой на страницу у каждого факта, таблица «Not established» из восьми вопросов живого испытания с состоянием `not yet probed` и запись контроля проектного пути по форме `docs/environment-changes.md`.
- В записи контроля поля `Blocked input` и `Permitted neighbour` указывают, что в живой сессии они не показаны, а `scripts/test-project-rules.sh` показывает только то, что правило есть в тексте. Эти поля заполняет живое испытание.
- Поле `Cost` записи правил оркестратора называет столько открытых сессий, сколько не мешают друг другу.
- `docs/runbook.md` получает раздел «Setting up a Claude Code Project» из пронумерованных шагов для `PvtKaefsky` и подраздел о пробе ветки до слияния. Для пробы создаётся отдельная облачная среда, в чьём скрипте настройки строка `HARNESS_REF` указывает на ветку, а в проект вставляется `config/project-instructions.md` из этой ветки. Обычная среда не меняется, пробная среда удаляется после испытания, `env/setup.sh` в репозитории не меняется.
- `docs/runbook.md` называет `scripts/test-project-rules.sh` в таблице тестов перед коммитом. Раздел «Merging a combined branch» называет роли проектного пути, которые занимают место оркестратора и вложенной сессии.
- `docs/scripts.md` получает раздел `scripts/test-project-rules.sh`, чья таблица называет ровно те проверки, которые печатает скрипт. Таблица `scripts/test-orchestrator-rules.sh`, шаг 5 `scripts/install-local.sh` со строкой журнала `removed=[...]`, проверки `scripts/test-install-settings.sh`, строка `env` раздела `config/settings.json` и описание шлюза Modern Web Guidance совпадают со скриптами.
- `README.md` и `docs/README.md` называют новый файл и новый тест и обновляют строки, чьё содержимое изменилось.
- То, что может показать только живое испытание, документация не записывает как установленное.

## Последствия

- Документация на `release/claude-code-projects` описывает три слитые части.
- `PvtKaefsky` проводит живое испытание по разделу «Setting up a Claude Code Project», а следующая сессия заменяет состояния в таблице «Not established» ответами.

## Риски и непроверенное

- Страница [Projects](https://code.claude.com/docs/en/claude-projects) показывает переключатель **Worktree** в параметрах папки на карточке разрешения. Где он стоит для папок под переключателем Remote Control, проверит живое испытание.
- Страницы не называют модель координатора и новых потоков по умолчанию, поэтому шаг 2 раздела настройки задаёт их явно.

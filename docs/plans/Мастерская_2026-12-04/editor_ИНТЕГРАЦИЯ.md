# Редактор → Каталог: как подключить

Редактор — отдельный модуль. В этой папке он уже подключён к копии Каталога (её можно запускать как есть: `каталог.sh` / `Каталог.command` / `Каталог.bat`).
Чтобы подключить его к «боевому» Каталогу, нужно **добавить 4 файла + 1 папку и вставить 2 строки**.

## 1. Скопировать файлы

| Откуда (эта папка) | Куда (в Каталоге) | Что это |
|---|---|---|
| `app/editor_api.py` | `app/` | маршруты `/api/editor/…` (`routes(ctx)`), очередь задач Blender, версии, журнал, пакетный режим |
| `app/editor_recipe.py` | `app/` | рецепты: описания правок, порядок, правила имён костей, поворот, чтение/запись glb (только стандартная библиотека) |
| `app/editor_blender.py` | `app/` | скрипт для `blender -b`: применяет рецепт к glb, экспорт по профилю |
| `app/ui/editor/` (вся папка) | `app/ui/editor/` | интерфейс: `editor.js`, `ed_preview.js`, `ed_media.js`, `editor.css`, `index.html` (отдельная страница), `lib/meshopt_simplifier.module.js` (MIT, meshoptimizer) |
| `selftest.py` | `selftest_editor.py` | самопроверка Редактора (по желанию) |

Остальные файлы Каталога Редактор **не меняет**. Он использует то, что уже есть: `viewer.js` (просмотр), `vendor/three`, `catalog_core` (объекты, `raw_url`, `online`, путь к Blender), `glbinfo.py`.

## 2. Вставить две строки

**`app/server.py`**, в `main()`, сразу после `PREFIX = API.prefix_routes(ctx)`:

```python
    ROUTES.update(__import__("editor_api").routes(ctx))  # Редактор (ui/editor/, /api/editor/…)
```

**`app/ui/index.html`**, после строки `<script type="module" src="app.js"></script>`:

```html
<script type="module" src="editor/editor.js"></script>
```

Всё. На странице модели появляется кнопка **«✎ Редактор»**; редактор открывается поверх просмотра и закрывается обратно в каталог.
Отдельно редактор открывается по адресу `/catalog/editor/index.html#<id объекта>`.

## Для «Мастерской» (сращивание с генератором)

- `editor_api.routes(ctx)` — словарь `"МЕТОД /api/editor/…" → обработчик(params)`, как у модулей Мастерской. Нужен `ctx["catalog"]` (объект `catalog_core.Catalog`); `ctx["editor"]` создаётся сам.
- Путь к Blender берётся у Каталога (`catalog.blender`), можно переопределить переменной `EDITOR_BLENDER`.
- В JS: `import { openEditor } from './editor/editor.js'; openEditor(idОбъекта, { onClose })`.

## Маршруты

| | |
|---|---|
| `GET /api/editor/open?id=` | исходник, версии, образцы, профили экспорта, есть ли Blender |
| `GET /api/editor/versions?id=` | версии из всех `Попытки/Редактор_*/журнал.json` |
| `GET /api/editor/recipe?id=&file=` | полный рецепт версии (от исходника) |
| `GET /api/editor/same_skeleton?id=` | модели/LOD/версии с тем же скелетом (≥80% костей) и их клипы |
| `GET /api/editor/targets` | модели для пакетного применения |
| `GET /api/editor/job?id=`, `/jobs` | состояние задач Blender |
| `POST /api/editor/save` | `{id, base, ops, assets}` → новая версия (задача) |
| `POST /api/editor/export` | `{id, file, profile, settings, dest}` → glb (+LOD) по профилю |
| `POST /api/editor/media` | `{id, file, kind: png|gif|webm, data}` → превью/облёт рядом с версией |
| `POST /api/editor/batch` | `{id, file}` или `{recipe}` + `targets`, `include_local` → по задаче на модель |
| `POST /api/editor/describe` | описания правок по-русски |

## Что Редактор пишет на диск

Только в `<объект>/Попытки/Редактор_<дата>/`: `<имя>_v001.glb`, `<имя>_v001.рецепт.json`, `журнал.json`, картинки кисти/маски,
текстуры вариантов окраса, превью/гифка/видео, папка `Экспорт_<профиль>/` (или папка, которую указали при экспорте).
Исходный файл не перезаписывается никогда (сервер проверяет путь; основа для правки — только исходник или версия Редактора).

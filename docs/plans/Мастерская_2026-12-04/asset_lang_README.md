# Язык ассета и архетипы — общий фундамент «Мастерской»

Один файл **`ассет.json`** на модель — и любая игра (острова, посёлок, зомби-шутер, следующие) берёт её одинаково:
«клип движения», «голова», «точка хвата», «из чего сделано», «сколько весит». Данные своей игры — в `ext.<проект>`.
**Архетипы** — 60 наследуемых заготовок (рыба, хищная рифовая рыба, пальма, нож, стена, плот, песок…): новый ассет =
архетип + отличия.

## Описать новый ассет за 5 строк

```json
{
 "format": "masterskaya.asset", "version": "1.0", "extends": "fish.reef_predator",
 "what": {"names": {"ru": "Каменный окунь", "la": "Epinephelus marginatus"}},
 "dimensions": {"length_m": 0.9, "mass_kg": 12}
}
```

1. `extends` — ближайший архетип (список: `python3 -m assetlang archetypes --tree` или `АРХЕТИПЫ.md`).
2. `what.names` — как называется (ru/en/la).
3. Что отличается от архетипа: размеры, материал (`"materials": {"main": {"ref": "mat:metal.rusty"}}`), убрать часть
   (`"parts": [{"id": "mast", "removed": true}]`), добавить тег (`"tags+": ["редкий"]`), данные игры (`"ext": {"ostrova": {…}}`).

Дальше:

```bash
python3 -m assetlang validate каменный_окунь.json             # проверка, понятные сообщения
python3 -m assetlang expand   каменный_окунь.json -o ассет.json  # полный ассет (части, кости, клипы по ролям, состояния…)
```

Загрузчик Godot читает краткую запись и сам (если задана папка архетипов). Ещё 6 примеров — `examples/short/`:
кокосовая пальма, мачете, стена из брёвен, плот, УАЗ, песчаная тропа.

## Готовая модель → ассет

```bash
python3 -m assetlang from-glb Игра/animal_fish_barracuda.glb --ru Барракуда --en barracuda -o ассет.json
python3 -m assetlang from-passport "…/Чайка/Модель"          # паспорт.json + ДНК.json + glb → Модель/ассет.json
python3 -m assetlang to-passport ассет.json -o папка          # обратно, без потерь
python3 -m assetlang suggest ассет.json -o отличия.json      # ближайший архетип и список отличий
```

Модуль Мастерской: `modules/asset_lang.json` (+ `run_module.py`): включается галочкой, пишет
`Модель/Модули/asset_lang/ассет.json`.

## В игре (Godot 4)

```gdscript
var A = preload("res://addons/asset_lang/asset_lang.gd")   # скопировать godot/addons/asset_lang в проект
var a = A.load_file("res://animals/barracuda/ассет.json")
var model = a.instantiate_model(); add_child(model)
a.play(model, "move")            # swim / walk / hop — по роли, с запасными ролями
a.bone_for_role("head"); a.sockets_by_role("eye"); a.dim("mass_kg"); a.ext("ostrova")
```

Unity и Unreal — заметки в `СХЕМА.md`, раздел «Загрузка в движках».

## Что где

| | |
|---|---|
| `СХЕМА.md` | язык ассета: разделы, роли, материалы, состояния, краткая запись, версии и миграции, расширения, конвертеры, движки |
| `АРХЕТИПЫ.md` | справочник 60 архетипов (части, скелет, клипы, материалы, размеры, состояния, модули) |
| `ОТЧЁТ.md` | что сделано и чем проверено, цифры |
| `schema/` | `asset.schema.json` (JSON Schema), `vocab.json` (роли частей/клипов/точек), `materials_fallback.json` |
| `archetypes/` | архетипы по группам (`tools/build_archetypes.py` — их исходник) |
| `assetlang/` | библиотека Python (только стандартная): валидатор, наложение отличий, архетипы, конвертеры, чтение glb, покрытие, CLI |
| `godot/` | загрузчик `addons/asset_lang/asset_lang.gd` и проверка без редактора `tests/test_runner.gd` |
| `examples/real/` | 23 реальные модели → ассет.json (+ отличия от архетипа, `СВОДКА.json`) |
| `examples/short/` | краткие записи «архетип + отличия» |
| `examples/покрытие_таблицы.json` | какие виды сводной таблицы покрыты архетипами |
| `modules/asset_lang.json`, `run_module.py` | подключение к Мастерской как модуль |
| `tests.py` | самопроверка: `python3 tests.py` (всё) или `--fast` |

Связи с соседями: шаблоны скелета — `../rig/autorig/templates` (12 классов тел), графы состояний — `../states`
(`lib:animal`, `lib:tree`…), библиотека материалов — `../materials` (пока нет — работает запасной список; ссылки
`mat:<id>` останутся теми же). Пути можно переопределить переменными `MASTERSKAYA_RIG_TEMPLATES`, `MASTERSKAYA_STATES`,
`MASTERSKAYA_MATERIALS`.

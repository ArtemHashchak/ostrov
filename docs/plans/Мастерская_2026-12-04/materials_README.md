# «Материалы» — система материалов для Мастерской

Поведение задаётся между **свойствами**, а не между предметами. Модель получает поведение, как только её частям
назначены материалы: доска горит, потому что у дуба есть горючесть и температура воспламенения, а не потому, что
кто-то написал правило «доска + огонь».

Что внутри:

| Часть | Файл | Что делает |
|---|---|---|
| Паспорт материала (88) | `data/properties.json`, `data/materials.json` | 26 числовых свойств с единицами и диапазонами + 7 производных; 95 материалов |
| Правила «свойство × воздействие» (89) | `data/rules.json`, `data/impacts.json`, `matlib/core.py`, `godot/materials_core.gd` | 119 правил, 10 видов воздействий, движок на Python (эталон) и порт на GDScript |
| Проверка правил | `matlib/check.py` | схема, ссылки, конфликты, покрытие «материал × воздействие», 30 многошаговых процедур |
| Таблица контактов (90) | `matlib/contacts.py`, `data/contact_overrides.json` | трение, звук (данные), частицы, след для любой пары — выводится; исключения — отдельным слоем |
| Автоматериал (92) | `matlib/autoassign.py`, `data/autoassign.json` | по классу, названию, частям сетки и цвету текстуры → материалы частей + строка подтверждения |
| Родословная (93) | `data/lineage.json` | 26 цепочек превращений; свойства ступени вычисляются из предка; у ступени — внешний вид |
| Физика из паспорта (94) | `matlib/physics.py` | масса, центр масс, инерция, плавучесть, тепло, прочность тонких частей |
| Сборка слоёв | `matlib/assembly.py` | часть = слои снаружи внутрь; воздействие доходит внутрь ослабленным |
| Связь с «Состояниями» | `matlib/states_adapter.py` | граф `states.json` (формат Мастерская_10/states) из правил, с калибровкой порогов |
| Модуль Мастерской | `run_module.py`, `modules/materials.json` | id `matsys`; пишет блок `modules.matsys` в паспорт |
| Питание прежних модулей | `feeds/apply_feeds.py` | acoustics (плотность, громкость шага), yield (выход по материалам) |
| Проверки | `run_checks.py`, `godot_compare.py`, `tests.py` | 12 тестовых ассетов, контакты 10×10, сверка Godot ↔ Python |

Основной источник данных — JSON в `data/`; правьте их напрямую. `_разработка/build_library.py` и `build_rules.py` — генераторы,
которыми JSON был собран впервые: после ручных правок JSON их не запускать (перезапишут).

Ядро — Python 3 (стандартная библиотека + numpy; Pillow ускоряет чтение текстур, но не обязателен). Blender не нужен
(он использовался только для генерации четырёх процедурных тестовых ассетов: `_разработка/make_procedural.py`).

## Быстрый старт

```bash
python3 -m matlib.check                     # проверка данных и правил (ошибки, конфликты, покрытие, 30 процедур)
python3 run_checks.py                       # 12 ассетов → results/ (паспорта, сценарии, states.json, контакты 10×10)
python3 godot_compare.py                    # тот же набор в Godot без редактора → results/godot/сверка.md
python3 tests.py                            # тесты
python3 run_module.py --in модель.glb --out папка --name Имя --cls crab --opts '{"confirm": "ок"}'
```

В коде игры (Python-эталон):

```python
from matlib import core, contacts
lib = core.Library()
plank = core.Instance(lib, "wood_oak", stage="plank", size=0.025)      # size — характерная толщина, м
rep = core.apply(plank, "fire", {"temperature": 800, "dt_s": 10})      # один шаг воздействия
rep["events"], rep["particles"], rep["sounds"], rep["spawn"], rep["traces"]
plank.look()        # {"color", "gloss", "layers": {"soot": .., "ash": ..}, "shader": {"char": ..}} — имена как в states.json
contacts.contact(lib, "steel", "flint", "impact", energy=5)            # трение, звук, частицы, след
```

В Godot 4 (`godot/materials_core.gd`, данные — та же папка `data/`):

```gdscript
var M = preload("res://materials_core.gd").new()
M.load_data("res://materials_data")
var inst = M.new_instance("wood_oak", "plank", 0.025, {})
var rep = M.apply(inst, "fire", {"temperature": 800, "dt_s": 10})
var look = M.look(inst)           # слои масок и параметры шейдера для states.gdshader
var c = M.contact("steel", "flint", "impact", 5.0, 0.0)
```

## Как добавить материал

1. Откройте `data/materials.json` и добавьте строку (поля `props` — все 26 из `fields`, порядок не важен):

```json
{"id": "wood_teak", "ru": "тик", "group": "wood", "phase": "solid", "tags": ["wood", "plant", "organic", "fibrous", "fuel", "hardwood"],
 "color": "#8b5a2b", "props": {"density": 650, "hardness": 2.5, "toughness": 3.5, "modulus": 12, "strength": 100, "flexibility": 0.25,
  "flammability": 0.45, "ignition_c": 300, "combustion_mj": 19, "melt_c": null, "boil_c": null, "absorption": 60, "porosity": 0.5,
  "thermal_k": 0.16, "specific_heat": 1700, "roughness": 0.4, "friction": 0.45, "gloss": 0.2, "metallic": 0, "nutrition": 0, "edibility": 0,
  "toxicity": 0, "rot_rate": 0.0005, "elec_cond": 1e-12, "damping": 0.02, "water_content": 0.12},
 "confidence": "оценка", "rough": ["toughness"], "source": "USDA Wood Handbook (табл. 5-3b)"}
```

2. **Теги решают, какие правила и какая цепочка родословной применяются.** Тег `wood` даёт цепочку «живое → бревно →
   выдержанное → доска → обугленное → уголь → зола» и все правила древесины; `organic` — гниение и обугливание; `flesh`/`meat` —
   готовку и порчу; `mineral`/`stone` — копоть, сколы, мох; `ferrous` — ржавчину и искры. Список тегов, которые читают правила, —
   `python3 -m matlib.check` подскажет, если тег нигде не встречается.
3. Запустите `python3 -m matlib.check`: проверит диапазоны, найдёт цепочку, прогонит материал через все воздействия
   (пробелы покрытия — в отчёте) и 30 процедур.
4. Числа: плотность и прочность — по справочнику; где оценка грубая — `confidence: "грубо"` и поле в `rough`.
   Для слоёв с воздухом (мех, перо, сыпучее) `density` — эффективная плотность слоя/насыпи.

Ничего больше делать не нужно: поведение, контакты, физика и состояния появятся сами.

## Как добавить правило

Правило — запись в `data/rules.json`:

```json
{"id": "fire.resin_drip", "ru": "Смола течёт и капает в огне", "on": ["fire", "heat"], "priority": 70,
 "when": {"tags_any": ["resinous"], "test": [[">=", "@v.temp", 120], ["<", "@v.char", 0.3]]},
 "do": [{"particles": {"drips": 0.6}}, {"masks": {"dirt": 0.2}}, {"sound": {"kind": "hiss", "db": 38}}],
 "note": "основание: живица размягчается ~120 °C"}
```

* `on` — виды воздействий (`fire, heat, cold, water, rain, impact, cut, pressure, time, sun`, `*` — любые).
* `when` — условия: `phase`, `tags_any/all/none`, `materials`, `chain`, `stage`, `stage_not`, `test` (список выражений — все истинны).
* Выражения: число, `"@пространство.имя"` (`p` — свойства с правками, `b` — свойства ступени, `v` — переменные экземпляра,
  `a` — параметры воздействия, `i` — ударник/лезвие, `m` — маски, `s` — шейдер; `@dt`, `@days`, `@mid`, `@chain`, `@stage`, `@cs`),
  списки `[оп, …]`: `+ - * / min max clamp exp log10 sqrt pow abs lerp step approach if and or not ? pick has_tag < <= > >= == !=`.
  `null` распространяется; `["!=", "@p.ignition_c", null]` — «задано».
* `do` — действия по порядку: `set`, `add` (переменные), `prop` (временные правки свойств от ступени), `masks`/`masks_add`/`masks_set`,
  `shader`/`shader_set` (имена слоёв и параметров — как в `states.json`), `particles`, `sound`, `trace`, `spawn`, `stage`
  (строка, таблица «цепочка → ступень» или выражение), `event`, `destroy`.
* `priority` — порядок (больше — раньше). `exclusive` — в группе срабатывает только первое подходящее. `once` — один раз за жизнь экземпляра.
* После правки — `python3 -m matlib.check` (ссылки, имена, недостижимые ступени, конфликт двух правил, пишущих одно свойство в одном шаге,
  покрытие и правила, которые ни разу не сработали) и `python3 godot_compare.py` (порт исполняет те же JSON — менять GDScript не нужно).

## Как добавить ступень родословной

`data/lineage.json` → цепочка → `stages`: `{"from": "предок", "ops": {"свойство": выражение от @p.}, "look": {...}}` или
`{"becomes": "другой_материал"}`; добавьте ребро в `edges` и правило, которое переводит в эту ступень (проверка предупредит,
если ступень недостижима).

## Привязка модели к материалам

`привязка.json` (делает автоматериал, подтверждает рецензент):

```json
{"asset": "Пальмовый вор", "glb": ".../animal_crab_coconut.glb", "parts": [
  {"id": "клешни", "select": {"bones": "chel|claw"}, "layers": [{"material": "crustacean_shell", "shell_m": 0.0026}, {"material": "crab_meat", "rest": true}]},
  {"id": "тело", "select": {"rest": true}, "layers": [{"material": "crustacean_shell", "shell_m": 0.0032}, {"material": "crab_meat", "rest": true},
                                                      {"material": "viscera", "frac": 0.3}, {"material": "air", "frac": 0.08}]}]}
```

`select`: `node` (имя узла glb, рег. выражение), `material_slot` (имя слоя материала glb), `bones` (главная кость вершины),
`box` (доля габарита по оси), `rest` (всё остальное). Слои — снаружи внутрь: `shell_m` (оболочка толщиной, м), `frac` (доля
внутреннего объёма), `rest` (остаток); `stage` — ступень родословной; `sheet_m` у части — тонкая поверхность (крыло, плавник).

Строка подтверждения: `ок` | `ок; часть=материал[@ступень][:доля]; часть+=материал:доля; -часть` | `?` (отложить).

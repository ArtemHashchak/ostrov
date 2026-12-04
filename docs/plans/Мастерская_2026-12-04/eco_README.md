# Экосвязи — модуль Мастерской

Данные о том, как ассеты связаны в живом мире: **кто кого ест, где живёт, когда активен, чего боится, как реагирует
на человека, что оставляет после себя**, роль в экосистеме, симбиозы и конкуренты. Только данные, без игровой
логики. Связи общие для всех игр; **состав мира конкретной игры** — в файле мира проекта (`worlds/<проект>.world.json`)
или в `ext.<проект>.eco` у ассета.

Записано в формате языка ассета (`../asset_lang`): у каждого вида — блок **`ext.eco`** в его ассет.json (или в краткой
записи «архетип + отличия»), плюс общие файлы `data/*.json`. Каждая запись проходит валидатор языка ассета, схему
`schema/ext_schemas/eco.schema.json`, словари и проверку ссылок.

Python 3.8+ (только стандартная библиотека; numpy — по желанию, для уменьшения превью). Запуск — из папки `eco`.

```bash
python3 -m ecolib validate                         # записи: язык ассета + схема ext.eco + словари + ссылки
python3 -m ecolib resolve animal.fish_barracuda    # развёрнутые экосвязи вида (с наследованием)
python3 -m ecolib prey animal.fish_barracuda --biome reef
python3 -m ecolib threats animal.fish_clownfish
python3 -m ecolib web --json сеть.json --html сеть.html --previews-index results/превью.json
python3 -m ecolib populate --biome reef --area 40000 --seed 7 -o риф.json
python3 -m ecolib traces --composition риф.json --width 200 --seed 7 --month 6 -o следы.json
python3 -m ecolib check --world worlds/ostrova.world.json -o проверка.md
python3 -m ecolib infer путь/к/ассет.json -o предложения.txt --json предложения.json
python3 -m ecolib review предложения.txt --json предложения.json --out принято/
python3 -m ecolib bundle --world worlds/ostrova.world.json -o eco_bundle.json   # для игры (Godot)
python3 -m ecolib build-all                        # всё в results/
python3 tests.py                                   # самопроверка (--fast — без Godot и браузера)
```

## Что где

| | |
|---|---|
| `species/<биом>/*.json` | 157 записей видов и объектов из Сводной таблицы, по биомам (риф, открытое_море, пляж, мангры, джунгли, скалы, река_болото, прочие). Папка — только для удобства: где вид живёт, решает `habitat.biomes` |
| `traces/*.json` | 44 ассета-следа (отпечатки, помёт, перья, выползок, линька, объедки, гнёзда, норы, паутина…) — заготовки ассетов, на которые ссылаются виды |
| `data/eco_classes.json` | эко-классы: умолчания для архетипов языка ассета (`fish`, `crab`, `snake.viper`…) и свои (`fish.grazer`, `amphibian.poison`, `tree.mangrove`…) |
| `data/nodes.json` | фоновые ресурсы без моделей: планктон, обрастания, детрит, падаль, насекомые-мелочь, грызуны, нектар, опавшие плоды, отходы, человек |
| `data/biomes.json` | биомы, их среда и производство фоновых ресурсов (кг/га в год); связь с пресетами перекраски `../states/biomes` |
| `data/food_materials.json` | пищевые свойства материалов `mat:<id>` (съедобность, питательность, ядовитость, твёрдость; при наличии — из `../materials`) |
| `data/vocab.json` | словари: биомы, среды, зоны, укрытия, способы питания, гильдии, роли, отношения, виды следов, реакции… |
| `data/csv_map.json` | строки Сводной таблицы → записи (и что сознательно вне экосвязей) |
| `schema/` | `ext_schemas/eco.schema.json` (блок ext.eco), `world.schema.json` (мир проекта) |
| `worlds/` | миры проектов: `ostrova` (тропический архипелаг), `zombie_fps` (окружной городок США) |
| `ecolib/` | библиотека: наследование, сеть, проверки, вывод по правилам, рецензия, заселение, следы, страница, сборник |
| `godot/addons/eco/eco.gd` | чтение в Godot 4; `godot/examples/example.gd` — пример; `tools/godot_check.py` — сверка с Python |
| `modules/eco.json`, `run_module.py` | подключение к Мастерской как модуль (галочка «Экосвязи» на карточке вида) |
| `results/` | собранное: `пищевая_сеть.html/.json`, проверки, покрытие таблицы, миры (сеть, проверка, сборник, заселение, следы), вывод по правилам для готовых ассетов, скриншоты |

## Модель данных: блок `ext.eco`

Все поля необязательны — недостающее берётся по цепочке наследования
**архетип языка ассета → эко-класс → вид → проект** (те же правила наложения, что в языке ассета: объекты сливаются,
списки заменяются, `"ключ+": […]` дописывает к унаследованному).

```json
"ext": {"eco": {
  "class": "fish.grazer",                     // эко-класс; по умолчанию = архетип ассета
  "guild": "grazer",                          // гильдия: producer, herbivore, carnivore, filter, scavenger…
  "diet": {"eats": [                          // ЧТО ЕСТ (доли ≈ 1 в сумме)
      {"ref": "id:animal.fish_sardine", "share": 0.3, "method": "hunt"},            // конкретный вид
      {"ref": "arch:fish", "share": 0.4, "method": "ambush", "size_rel": [0.04, 0.4]}, // архетип; добыча 4–40 % своей длины
      {"ref": "eco:mollusc", "share": 0.1, "method": "crush"},                       // эко-класс
      {"ref": "tag:хищник", "share": 0.05},                                         // тег ассета
      {"ref": "food:fruit", "share": 0.1},                                          // пищевой класс (по материалам)
      {"select": {"origin": "plant", "soft": true, "toxicity_max": 0.3}, "share": 0.05}, // «мягкое растительное»
      {"ref": "node:carrion", "share": 0.0, "method": "scavenge"}],                 // фоновый ресурс
    "exclude": ["id:…"], "tolerates_toxin": false},
  "threats": [{"ref": "id:…", "kind": "predator"}], // явные угрозы (хищники считаются из сети сами)
  "habitat": {"biomes": ["reef", "mangrove"], "realms": ["indo_pacific"], "media": ["water"],
              "zones": ["reef"], "depth_m": [0, 30], "reach_depth_m": 1.0, "salinity": "sea",
              "shelters": ["coral", "rock_crevice"], "temp_c": [24, 30], "humidity": [0.6, 1]},
  "activity": {"daily": "nocturnal", "seasonal": {"active_months": [...], "dormancy": "hibernation", "migrates": false}},
  "social": {"mode": "school", "group_size": [1, 10, 60]},          // [мин, обычно, макс]
  "territory": {"density_per_ha": [5, 20, 60], "by_biome": {"open_sea": [0, 1, 5]}, "range_m": 60, "territorial": true},
  "reproduction": {"site": "beach_clutch", "where": ["beach"], "season_months": [5, 6, 7], "clutch": [70, 110, 200]},
  "human": {"reaction": "defend", "notice_m": 4, "flee_m": 0, "defend_m": 1.2, "attack_m": 0,
            "danger": 2, "danger_kinds": ["bite", "venom"], "attack_if": ["provoked", "cornered"]},
  "traces": [{"ref": "id:trace.shed_skin_snake", "kind": "shed_skin", "where": "ground", "rate_per_day": 0.02, "persist_days": 20}],
  "roles": ["grazer", "bioeroder"],
  "relations": [{"type": "symbiosis", "with": "node:sea_anemone", "note": "…"}],
  "as_food": {"toxicity": 0.6},                // чем вид является как еда (остальное — по материалам)
  "energetics": {"pb": 1.2, "qb": 6},          // прирост и потребление в год / биомасса — для заселения
  "provides": {"shelters": ["rock_crevice"]},  // неживое: что даёт среде
  "notes": "…",
  "confidence": {"level": "справочник | оценка | вывод | рецензия", "density": "оценка", "source": "…"}
}}
```

Ссылки: `id:` вид/ассет · `arch:` архетип языка ассета · `eco:` эко-класс · `tag:` тег ассета · `node:` фон ·
`food:` пищевой класс. Еда по материалам: слоты `materials.*.ref` ассета → `data/food_materials.json`
(и числа из библиотеки материалов `../materials`, если она есть) → `as_food` (классы, мягкость, съедобность, ядовитость).
Ядовитое (≥ 0.5) не едят, если не указано по id или нет `tolerates_toxin`.

Пищевая сеть строится в каждом биоме отдельно: ребро есть, если оба вида живут в биоме, у них общая среда
(вода/суша/воздух), пересекаются глубины (или добыча не глубже `reach_depth_m` у ловящих с поверхности), подходит
размер и — в справочной сети — общая биогеографическая область (`habitat.realms`). В мирах игр области по умолчанию
не учитываются (`"realms": false`): там виды смешаны намеренно.

## Как добавить вид

1. Положите файл `species/<биом>/<id>.json` — краткую запись ассета с блоком ext.eco. Достаточно:
   ```json
   {"format": "masterskaya.asset", "version": "1.0", "id": "animal.fish_damsel", "extends": "fish",
    "what": {"names": {"ru": "Рыба-ласточка", "la": "Chromis viridis"}},
    "dimensions": {"length_m": 0.08, "mass_kg": 0.01},
    "ext": {"eco": {"class": "fish.planktivore", "habitat": {"biomes": ["reef"]}, "territory": {"density_per_ha": [50, 300, 2000]},
            "confidence": {"level": "справочник"}}}}
   ```
   Всё остальное (рацион планктофага, среда, следы, реакция) придёт из эко-класса. Если у вида уже есть готовый
   ассет.json — либо впишите ext.eco прямо в него, либо держите запись здесь с тем же id: `EcoLib(asset_dirs=[…])`
   возьмёт тело (размеры, материалы) из готового ассета, а экосвязи — из записи.
2. Не знаете, что писать? `python3 -m ecolib infer путь/к/ассет.json -o предложения.txt --json п.json` — правила
   предложат ext.eco и строку рецензии; поправьте строку и выполните `review` (см. ниже).
3. `python3 -m ecolib validate` и `python3 -m ecolib check` — ошибок быть не должно; новый вид появится в сети,
   заселении и сборнике.
4. Строку Сводной таблицы свяжите с записью в `data/csv_map.json` (для отчёта покрытия).

## Как добавить связь

* **Новая добыча** — пункт в `diet.eats` (по id, архетипу, эко-классу, тегу, пищевому классу или `select` по
  свойствам материала). Дописать к рациону класса, не заменяя: `"diet": {"eats+": [...]}`.
* **Новый хищник** — не нужно править жертву: добавьте её в рацион хищника. Явная угроза без поедания — `threats`.
* **Симбиоз, паразит, конкурент, «живёт в раковине», эпифит…** — `relations+: [{"type": …, "with": …}]` (типы — `vocab.relations`).
* **След** — ассет в `traces/` + ссылка в `traces+` вида. **Новый фоновый ресурс** — `data/nodes.json` и его
  производство в `data/biomes.json → nodes`. **Новый биом** — `data/biomes.json`.
* Своё значение словаря проекта — с пространством имён (`ostrova:рой`), проверка его пропустит.

## Рецензия одной строкой на вид

```
animal.fish_barracuda: ok                                    # принять предложенное
animal.bat_brown: ok?                                         # принять как «оценку»
plant.korall: нет                                             # отклонить
animal.x: ест=arch:fish,node:carrion; биом+mangrove; активность=nocturnal; плотность=0.1/1/5; реакция=defend; опасность=2
```
`=` заменить, `+`/`-` добавить/убрать; поля: ест, исключить, угрозы, биом, среда, зона, укрытие, активность,
группа (`school:1/10/60`), плотность, реакция, опасность, роль, гильдия, след, класс (и англ. синонимы).

## Мир проекта

`worlds/<проект>.world.json`: какие биомы есть в игре, их площадь, состав (`"all"` — все виды с этим биомом, или
явный список — так можно поселить вид в «чужой» биом), исключения, правка производства фона и `overrides` —
правка ext.eco только для этой игры (например, одичавшие собаки нападают в зомби-шутере). То же можно писать в
ассет как `ext.<проект>.eco`.

## Заселение и баланс

`populate`: по биому, площади, набору доступных видов и seed — численность каждого вида. Плотность из
`territory.density_per_ha` (×0.7…1.3), редкие виды на малой площади появляются с вероятностью. Затем баланс:
каждый потребитель съедает `qb × биомасса` в год, ресурсу можно отдать не больше половины годового прироста
(`pb × биомасса × съедобная доля`, у фона — производство биома × га); потребитель переключается на то, чего больше;
не хватает — численность урезается, пока всем не хватит. Итог всегда устойчив (проверяется независимо:
`check_balance`). Генератор случайных чисел (xorshift32 от FNV-1a) и арифметика повторены в GDScript — в Godot
результат совпадает до особи.

`traces`: следы по составу — особей × частота × срок жизни следа, вокруг центров групп; гнёзда и кладки — только в
сезон размножения, останки — по смертности.

## В Godot 4

```gdscript
var Eco = preload("res://addons/eco/eco.gd")        # скопировать godot/addons/eco в проект
var eco = Eco.load_file("res://data/eco_bundle.json") # python3 -m ecolib bundle --world worlds/ostrova.world.json -o …
eco.prey("animal.fish_barracuda", "reef")    # [{id, name, w, method}] — доля рациона в этом биоме
eco.threats("animal.fish_clownfish")         # хищники + человек, если вид его боится (notice_m, flee_m)
eco.habitat("animal.crab_moon")              # биомы, среда, глубина, укрытия, активность, реакция, следы
eco.is_active("animal.crab_moon", 23.0, 6)   # активен ли в 23:00 в июне
eco.biome_species("reef")                    # состав биома
eco.populate("reef", 40000.0, 7)             # заселение 4 га, как в Python
```
Проверка без редактора: `python3 tools/godot_check.py` (или `godot --headless --path godot -s examples/example.gd`).

## Модуль Мастерской

`modules/eco.json` (+ `run_module.py`): по задача.json берёт `Модули/asset_lang/ассет.json` модели (или паспорт +
ДНК через язык ассета), пишет в `Модули/eco/`: `экосвязи.json` (ext.eco — ручная запись библиотеки, если вид в ней
есть, иначе вывод по правилам), `предложение.txt` (строка рецензии), `проверка.txt`, `результат.json`.

## Связи с соседями

Язык ассета — `../asset_lang` (или `MASTERSKAYA_ASSET_LANG`); материалы — `../materials` (или `MASTERSKAYA_MATERIALS`;
без библиотеки работает запасной список); состояния — `../states`: падаль (`node:carrion`) — это состояния
`dead`/`rotting` графа `lib:animal`, у биомов указан пресет перекраски; восприятие — дистанция, с которой вид замечает
человека, при выводе берётся из `perception.vision.range_by_target` модуля зрения, подсказки «ночной/насекомые» — из
справочника модулей мира (`MASTERSKAYA_WORLD_SPECIES`).

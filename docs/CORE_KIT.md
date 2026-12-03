# Ядро «конструктора» (Core Kit)

Принцип пользователя (03.12.2026): игра — это не «остров», а **движок-конструктор**. В базе — хорошая
недорогая физика, свет, тени и сотни продуманных мелочей взаимодействия. Сеттинг (остров, тайга, город…),
мир, история, часть механик и новые анимации под новые предметы **подключаются данными и моделями**,
база не переписывается.

## Правила для любой новой работы
1. **Типы, а не модели.** Поведение задаётся типом/подтипом в данных: тип поверхности (`sand_dry`, `mud`,
   `moss_rock`…), класс растения (`grass`, `shrub`, `sapling`, `tree`…), вид штампа поля (`step`, `drag`…),
   класс существа. Код никогда не пишется «под модель X».
2. **Данные — в таблицах** `assets/data/*.json` и `assets/data/kit/*.json`; модели — в каталоге
   `assets/catalog/*.json` (см. `scripts/core/asset_catalog.gd`). Новый сеттинг = новые таблицы + модели.
3. **Дёшево по памяти, нагрузка — на видеокарту:** шейдеры, маленькие текстуры-поля, пулы частиц,
   MultiMesh; никаких тяжёлых узлов на каждую травинку.
4. **Общие глобальные параметры шейдеров** (`project.godot [shader_globals]`) — единый «язык» между
   системами: ветер, погода, поле взаимодействия, следы.

## Сервисы ядра

| Сервис | Где | Что даёт |
|---|---|---|
| **InteractionField** | `scripts/core/kit/interaction_field.gd`, `shaders/kit/interaction_field.gdshaderinc`, данные `assets/data/kit/interaction_kinds.json` | Поле взаимодействия ~64 м вокруг камеры: нажим, примятость (тропа), вода, жар, скорость давящего. Любой шейдер реагирует на игрока/зверей/предметы. |
| **Surfaces** | `scripts/mech/surfaces.gd`, `assets/data/surfaces.json` | Тип поверхности под ногой/в точке → скорость, громкость шагов, глубина следа, эффекты поверхности (`fx`). |
| **Materials** | `scripts/mech/materials.gd`, `assets/data/materials.json` | Свойства материалов предметов (плавучесть, горючесть, звук, пробиваемость…). |
| **Perception** | `scripts/mech/perception.gd` | Раздражители (звук, свет, запах, кровь) → реакции животных и ботов. |
| **ShowBus** | `scripts/mech/show_bus.gd` | События с тегами → очки, реплики, рейтинг (шоу-обвязка; заменяемая). |
| **SandTracks** (деформация грунта) | `scripts/world/sand_tracks.gd` | Отпечатки, вмятины, борозды, отпечаток тела; карта следов для шейдера рельефа. Реакция — по типу поверхности. |
| **GroundFx** | `scripts/core/kit/ground_fx.gd`, `assets/data/kit/ground_fx.json` | Мелочи поверхности по типам: пыль, грязь, ручейки песка, катящиеся камешки, норки. |
| **Wounds / DamageMask** | `scripts/fauna/wounds.gd`, `damage_mask.gd` | Раны и кровь на любой коже по UV. |
| **Каталог ассетов** | `scripts/core/asset_catalog.gd`, `assets/catalog/*.json` | Все модели с зонами, размерами, классом коллизии, хитбоксом. |
| **WaterKit** (водные мелочи) | `scripts/core/kit/water/water_kit.gd` (+ `water_fx_pool.gd`, `water_critters.gd`), шейдеры `shaders/kit/water/*`, данные `assets/data/kit/water.json` | По ТИПАМ водоёмов (ocean, lagoon, tide_pool, mangrove, pond, puddle, river) и классам размера (tiny…huge): всплески, блинчики, пузыри (выдох, дно, шаги), мокрые пятна капель, капли с листьев, мальки/водомерки, отражения на глади. |
| **WindFx / погода** | `scripts/world/weather/*`, глобальные `wind_*`, `weather_*` | Единый ветер и погода для всех шейдеров. |

## InteractionField — API

```gdscript
InteractionField.stamp(pos: Vector3, radius := -1.0, kind := &"step", strength := 1.0, vel := Vector3.ZERO)
InteractionField.stamp_line(a: Vector3, b: Vector3, radius := -1.0, kind := &"drag", strength := 1.0)
InteractionField.sample(pos) -> Vector4   # (нажим, примятость, вода, жар), CPU — для логики
InteractionField.kinds() -> Array[StringName]
```
Автоматически пишут узлы групп из таблицы `auto` (по умолчанию `characters` → `step`, `animals` → `small`,
`kit_field_source` → `step`). Узел может задать `meta field_kind` и `meta field_radius`. Радиус зверя
берётся по габариту модели.

Шейдер:
```glsl
#include "res://shaders/kit/interaction_field.gdshaderinc"
vec3 f = kit_field(wpos.xz);        // x нажим, y примятость, z вода
vec2 v = kit_field_v(wpos.xz);      // скорость давящего, м/с
vec2 g = kit_field_grad(wpos.xz);   // градиент нажима: отталкивать в −g
float heat = kit_field_heat(wpos.xz);
```
Текстуры: `kit_field_map` (RGB = нажим, примятость, вода) и `kit_field_vel` (RG = скорость 0.5 + v/8,
B = жар), окно `kit_field_rect` (x0, z0, размер, вкл). 256² на 64 м — ~25 см на пиксель.

## WaterKit — API

```gdscript
WaterKit.type_at(pos) -> StringName          # тип водоёма по зоне мира (zone_to_type), &"" — суша
WaterKit.splash(pos, size_m, speed := 3.0, source := null) -> StringName   # класс; кольца (WaterWakes),
        # корона капель, столб, пузыри, штамп поля "splash", шум Perception, испуг мальков
WaterKit.bubbles(pos, n, size_min, size_max, spread)   # всплывают, лопаются у поверхности
WaterKit.droplets(pos, n, speed, up, col, spot, spread, size)   # на суше оставляют мокрые пятна
WaterKit.wet_spot(pos, size, nrm)            # тёмное пятно капли, сохнет (солнце быстрее, в дождь нет)
WaterKit.skim_bounce(vel, item, calm) -> {skip, vel}   # физика блинчика (чистая функция)
WaterKit.leaf_touch(pos, radius, wet := -1)  # касание мокрой листвы → капли (сырость из погоды/росы)
WaterKit.scare(pos, radius)                  # мальки/водомерки разбегаются
```
Сам следит: узлы групп `watch_groups` (pickups, supply_crates, characters, animals, water_entry…) — вход
в воду сверху → всплеск по габариту (или `meta water_size` / `water_size_class`); персонажи у камеры —
капли-пятна с мокрого тела (`meta wetness` от WetBody), пузыри выдоха (`is_underwater()` или голова
под водой), пузырьки из песка от шагов на мелководье, капли с листьев по `world.vegetation_drag`.
Снаряды (`CombatProjectile`) при входе в воду зовут `on_projectile_water` — плоский предмет на глади
прыгает. Бросок любого лёгкого предмета — удержать «Выбросить» (G) дольше `throw.hold_s`.
Отражения: `water_ssr_steps` (глобальный параметр) — экранные отражения прозрачной воды в
ocean.gdshader, шаги по пресету графики (`reflect_steps`); лужи/мокрый камень — SSR окружения на
Высоком/Ультра. Новый водоём (река, болото, бассейн) — строка в `types` и `zone_to_type`.

## Как подключить новый сеттинг
1. Модели → `assets/catalog/<сеттинг>_*.json` (категория, зоны, размер, collision, hitbox).
2. Поверхности → строки в `assets/data/surfaces.json` (`surfaces`, `zone_to_surface`, `fx`).
3. Виды штампов поля, если нужны новые (снег, болото) → `assets/data/kit/interaction_kinds.json`.
4. Эффекты поверхностей → `assets/data/kit/ground_fx.json` (пресеты частиц, цвета).
5. Материалы предметов → `assets/data/materials.json`.
6. Водоёмы, классы всплесков, мелкие обитатели, блинчики → `assets/data/kit/water.json`.
Код ядра не меняется.

## AmbientLife — «живность рядом» (агент R, v5.3)

`scripts/core/kit/ambient_life.gd` (автозагрузка `AmbientLife`), данные `assets/data/ambient_life.json`,
мир — только через `scripts/core/kit/ambient_env.gd` (`AmbientEnv`: час, дождь, ветер, зона, земля, актёры;
`AmbientEnv.override` — подмена для тестов/полигона). Рисуется одним MultiMesh на тип
(`shaders/kit/ambient_insect.gdshader`: точка-билборд / объёмное тельце / бабочка с крыльями на шарнире).

**Типы роёв** (поведение задаётся полем `behaviour`, всё остальное — данными):

| behaviour | trigger | Что делает | Пример в «Островах» |
|---|---|---|---|
| `hop_burst` | `step` | 1–2 прыжка от шагающего по дуге, прячутся в траве | кузнечики |
| `rise_burst` | `step` | столбик поднимается и рассеивается | мошкара |
| `flutter` | `ambient` | перелетают между «цветами», садятся; садятся на долго стоящего персонажа и улетают, когда он двинется, рядом пробежали или выстрел | бабочки |
| `glow_drift` | `ambient` | дрейфуют, мигают, разлетаются от проходящего и гаснут | светлячки |
| `orbit` | `attract` | кружат вокруг цели: раненый (здоровье ниже доли / недавно ранен), грязный (`meta dirt` или свойство `dirt`), окровавленный (`meta blood`), любой узел группы `fly_attractor` (`meta flies`, `flies_h`) | мухи |

Поля типа: `zones` (имена зон мира; пусто — любая суша), `hours` [с, до] (через полночь — [19, 5]),
`max_rain`, `max_wind`, `colors`, `size`, `mesh` (`dot` / `dot_wing` / `hopper` / `butterfly`), `pool`,
плюс параметры поведения (`per_step`, `chance`, `count`, `spawn_radius`, `flee_radius`, `scared_by_shots`…).
Новый сеттинг (тайга: комары, мотыльки, слепни) — новые строки в JSON, код не меняется.

**Шаги** определяются сами по актёрам (`characters`, `animals`, или `InteractionField.actors_near`, если
появится); можно звать `AmbientLife.on_step(pos, speed, vel)` из своего кода. Выстрелы приходят из
`Perception` (сигнал `stimulus`, вид `shot`); вручную — `AmbientLife.scare(pos, r)`. Точки посадки: узлы
группы `ambient_perch` (если есть), иначе случайная точка над растительностью своей зоны.

**Пружина опоры** — `AmbientLife.perch_kick(pos, mass, perch_type, landing)`; срабатывает сама, когда
у существа из группы `animals` свойство `state` меняется на/с `&"perch"` выше `min_height` над землёй
(`meta mass`, `meta perch_type` — по желанию). Типы опор в `perch_types`: `branch`, `frond`, `leaf`,
`rock` (без пружины). CPU считает затухающую пружину и пишет `perch_spring_a/b` (точка, радиус) и
`perch_spring_da/db` (смещение) — любой шейдер растительности: `#include "res://shaders/kit/perch_spring.gdshaderinc"`,
`perch_spring(world_pos, base)`; уже подключено в `tree_bend.gdshaderinc` (деревья, пальмы, паки растений).

`AmbientLife.density` — множитель плотности (пресеты графики), `AmbientLife.force[id] = true` — тип активен
независимо от часов/погоды/зоны (полигон). Тест: `tests/test_v53_ambient.gd`.

## Грунт как типы поверхностей (v5.3, агент P)

Один путь для всех миров: **зона мира → тип поверхности → `fx` → поведение**. Зона→тип — `surfaces.json/zone_to_surface`; `Surfaces.ground_at(x, z)` уточняет по рельефу (кромка воды → `wet_sand`, пологая каменистая → `gravel`, круча → `stone`, сырость > 0,6 → `wet_sand`/`mud`). Объекты задают тип сами: `node.set_meta(&"surface", "moss_rock")` (так делает `UserRocks.dress` для замшелых камней).

Ключи `fx` (все необязательны; новый тип = новая запись, кода нет):

| ключ | кто читает | что делает |
|---|---|---|
| `crumble` | SandTracks | края отпечатка осыпаются за ~3 мин (×значение), след мягчеет |
| `lighten` | рельеф (поле `kit_field`) | мокрый песок светлеет вокруг стопы (вода отжата) |
| `fill_water`, `fill_rain` | SandTracks → канал B карты следов | вода сочится в след (грязь) / набирается в дождь; без дождя высыхает |
| `fade` | SandTracks | множитель скорости исчезновения (мох отрастает медленно: 0.2) |
| `splash`, `splash_color`, `dirt` | GroundFx | брызги из-под шага; meta `dirt` 0..1 на теле → грязные ноги (оверлей), смывается водой/дождём |
| `sink` | данные для контроллеров | насколько нога проваливается (м) |
| `dust`, `dust_color` | GroundFx | облачко пыли при беге (≥ `puffs.dust.min_speed`), только сухо |
| `trickle_slope`, `trickle_color` | GroundFx | на склоне круче значения (горизонт. часть нормали) песок стекает из-под шага |
| `pebbles`, `pebble_slope`, `pebble_color` | GroundFx | камешки катятся вниз по склону (пул MultiMesh, CPU по `height_at/normal_at`) |
| `scrape` | SandTracks + шейдер камня | шаг по объекту этого типа пишет «сдир» в карту следов; `user_rock.gdshader` снимает мох там |

**GroundFx** (`scripts/core/kit/ground_fx.gd`, autoload, данные `assets/data/kit/ground_fx.json`): слушает `SandTracks.stepped(pos, dir, speed, who)`. API: `puff(kind, pos, vel, color, strength)`, `roll(pos, dir, count, &"pebble"|&"grain", color)`, `burrows_near(pos, r, type="")`, `dirt_of(node)`, `decor_types()`. Наземный декор `decor.<тип>` (норка краба — лишь пример: любое роющее существо = запись с `surfaces`, `cell`, `chance`, размерами лунки и шариков) раскладывается детерминированно хэшем клетки вокруг камеры — хранить нечего, у всех одинаково. Бюджет: 3×4 эмиттера CPUParticles3D, 1 MultiMesh катящихся (64), 2 MultiMesh на тип декора.

# «Материалы» — схема данных

Все данные — JSON без привязки к движку. Числа — СИ (кг, м, с, °C, Дж), если в `unit` не сказано иное.
Python (`matlib/`) и GDScript (`godot/materials_core.gd`) читают одни и те же файлы.

## 1. Свойства — `data/properties.json`

```json
{"format": "workshop.materials.properties", "version": 1,
 "properties": [{"id": "density", "ru": "плотность", "unit": "кг/м³", "min": 0.5, "max": 22000, "about": "…"}, …],
 "derived":    [{"id": "brittleness", "ru": "хрупкость", "unit": "0..1", "formula": "…"}, …],
 "phases": {"solid", "soft", "granular", "liquid", "gas"}, "confidence": {"справочник", "оценка", "грубо"}}
```

26 основных свойств:

| id | что | единица | диапазон |
|---|---|---|---|
| density | плотность (для меха, оперения, сыпучего — эффективная) | кг/м³ | 0.5…22000 |
| hardness | твёрдость | Моос | 0…10 |
| toughness | вязкость разрушения K_IC (null — сыпучее, жидкость, газ) | МПа·√м | 0.001…150 |
| modulus | модуль упругости | ГПа | 0…400 |
| strength | прочность на излом (изгиб/растяжение) | МПа | 0…2000 |
| flexibility | гибкость типичного куска (null — нет формы) | 0..1 | |
| flammability | горючесть | 0..1 | |
| ignition_c | температура воспламенения (null — не горит) | °C | 150…1000 |
| combustion_mj | теплота сгорания | МДж/кг | 0…50 |
| melt_c / boil_c | плавление (замерзание у жидкостей, размягчение у смол) / кипение | °C | |
| absorption | впитывание воды при насыщении | % сухой массы | 0…2000 |
| porosity | пористость | 0..1 | |
| thermal_k | теплопроводность | Вт/(м·К) | 0.01…450 |
| specific_heat | удельная теплоёмкость | Дж/(кг·К) | 100…4300 |
| roughness, friction, gloss, metallic | шероховатость, трение μ, блеск, металличность | 0..1 / μ | |
| nutrition, edibility, toxicity | питательность (ккал/кг), съедобность, токсичность | | |
| rot_rate | скорость гниения при 25 °C и влажности | 1/сут | 0…2 |
| elec_cond | электропроводность | См/м | 1e-16…6e7 |
| damping | демпфирование звука (коэффициент потерь) | 0..1 | |
| water_content | влажность в типичном состоянии | доля массы | |

Производные (считаются, не хранятся): `brittleness` (из E и Gc = K²/E), `fracture_energy` (Дж/м²), `sound_speed` (√(E/ρ)),
`diffusivity` (λ/ρc), `heat_capacity_vol`, `wet_density`, `floats`.

## 2. Материал — `data/materials.json`

```json
{"id": "wood_oak", "ru": "древесина дуба", "group": "wood", "phase": "solid", "tags": ["wood", "plant", "organic", "fibrous", "fuel", "hardwood"],
 "color": "#8a6a45", "props": {…26 полей…}, "confidence": "справочник", "rough": ["toughness", "rot_rate"], "source": "…", "note": "…"}
```

`group`: wood, plant, stone, earth, water, animal, metal, household, gas. `tags` — словарь, который читают правила и цепочки.

## 3. Воздействия и переменные — `data/impacts.json`

`kinds.<вид>.params.<имя> = {unit, default}`. Виды: fire (temperature, oxygen, smoke), heat, cold, water (depth, salinity, flow),
rain (intensity мм/ч), impact (energy Дж, impactor = id материала, speed), cut (force Н, edge = id, sharpness), pressure (kpa),
time (temperature, humidity, buried, salinity, sealed), sun (uv). У всех длительных — `dt_s` (длина шага); `lag_s`, `inner`,
`sealed` задаёт сборка слоёв.

`vars` — переменные экземпляра (имя, диапазон, начальное значение): temp, wet, moist, integrity, char, rot, cook, burning, mass,
dry, frozen, melt, freeze, rust, salt, fade, size, soak, living.

`masks` и `shader` — **те же имена, что в states.json**: слои wet, dirt, wear, moss, salt, blood, soot, ash, fade, dust;
параметры age, erosion, ember, dryness, water_level, puddles, char, rot.

## 4. Правило — `data/rules.json`

```json
{"id": "fire.ignite", "ru": "…", "on": ["fire", "heat"], "priority": 84, "exclusive": "группа?", "once": false,
 "when": {"phase": […], "tags_any": […], "tags_all": […], "tags_none": […], "materials": […], "chain": […],
          "stage": […], "stage_not": […], "test": [выражение, …]},
 "do": [{"set": {"burning": 1}}, {"event": "ignite"}, {"sound": {"kind": "whoosh", "db": выражение}}, {"particles": {"flame": 1}}],
 "note": "основание"}
```

Порядок исполнения: все правила по убыванию `priority` (при равенстве — порядок файла); правило срабатывает, если подходит
`on` и все условия `when`; из группы `exclusive` — только первое; `once` — один раз за жизнь экземпляра. Действия — по порядку,
каждое видит результат предыдущих. Ключи действия: `set`, `add`, `prop`, `masks`, `masks_add`, `masks_set`, `shader`,
`shader_set`, `particles`, `sound {kind, db}`, `trace {kind, size}`, `spawn {material, form, mass_frac, count, consume}`,
`stage` (строка | `{цепочка: ступень, "*": …}` | выражение), `event`, `destroy`.

Выражения: число | `null` | `"@ns.имя"` | `"строка"` | `[оп, аргументы…]`. Пространства: `p` (свойства с правками), `b` (свойства
ступени), `v` (переменные), `a` (воздействие), `i` (ударник/лезвие), `m` (маски), `s` (шейдер); без точки — `dt`, `days`, `mid`,
`chain`, `stage`, `cs` («цепочка:ступень»). Операции: `+ - * / min max clamp exp log10 sqrt pow abs lerp step approach`
(`approach x цель dt τ` = x + (цель−x)(1−e^(−dt/τ))), логика `if and or not ?` (первое не-null), `pick ключ {таблица} по_умолчанию`,
`has_tag тег`, сравнения `< <= > >= == !=`. `null` в арифметике → `null`; сравнение с `null` ложно, кроме `== null` / `!= null`.

Отчёт `apply()`: `{"fired": [id], "events": [{event, from, to, rule}], "spawn": [{material, form, mass_frac, count}], "particles": {имя: интенсивность},
"sounds": [{kind, db1m}], "traces": [{kind, size_m}], "skipped": […], "state": снимок}`.

## 5. Родословная — `data/lineage.json`

```json
{"chains": [{"id": "wood", "applies": {"tags_any": ["wood"]}, "base": "seasoned",
  "stages": {"charred": {"ru": "обугленная", "from": "seasoned", "ops": {"density": ["*", "@p.density", 0.8], …},
                         "look": {"color": "#2a2420", "gloss": 0.15, "layers": {"soot": 0.95}, "shader": {"char": 0.85}}},
             "charcoal": {"ru": "уголь", "becomes": "charcoal"}, "living": {"start": true, …}},
  "edges": [["seasoned", "charred", "огонь"], ["*", "broken", "удар"], …]}],
 "common": {"broken": {…}}}
```

Цепочка выбирается для материала по `applies` (`ids`, `tags_any/all/none`) — первая подходящая. Свойства ступени = `ops` над
свойствами `from` (рекурсивно до базы = паспорт). `becomes` — переход в другой материал библиотеки. `look` — цвет (или
`color_mul`), блеск, шероховатость, слои масок и параметры шейдера в формате states. 26 цепочек, 149 ступеней.

## 6. Исключения контактов — `data/contact_overrides.json`

`{"a": id | "tag:тег" | "*", "b": …, "mode": "impact|step|slide"?, "wet_min": число?, "set": {поле: значение, "sound": {частично}, "particles_add": […]}, "why": "…"}`.
Выведенный контакт (`contacts.contact`):
`{"friction", "sound": {"type", "db1m", "db1m_at_1J", "freq_hz", "decay_s"}, "particles": {"a": […], "b": […]}, "trace": {"a", "b"},
"states_trace": {"a", "b"} (cut|hole|print|chip|null), "smear_mask"?, "source"}` — `a` — первая сторона пары.

## 7. Привязка — `привязка.json` (`workshop.materials.binding`)

`{"asset", "glb", "cls", "template", "length_model_m", "confirmed", "parts": [{"id", "select", "layers": [{"material", "stage"?, "shell_m" | "frac" | "rest"}], "sheet_m"?, "main"?}]}`
(подробно — README). Вершина принадлежит первой части, чей `select` подошёл; `rest` — всё остальное; объём частей — вокселизация
(голосование чётности по трём осям) с распространением меток внутрь; у замкнутого меша объём уточняется по формуле Гаусса.

## 8. Блок паспорта модели — `паспорт.json → modules.matsys` (`workshop.materials.passport`)

```json
{"parts": [{"id", "volume_m3", "area_m2", "mass_kg", "size_m", "thin", "layers": [{"material", "stage", "volume_frac", "mass_kg"}]}],
 "mass_kg", "volume_m3", "center_of_mass": [x,y,z], "inertia_kg_m2": 3×3,
 "buoyancy": {"density_mean_kg_m3", "floats_fresh", "floats_sea", "submerged_frac_fresh", "submerged_frac_sea", "density_wet_kg_m3", "floats_fresh_wet", "center_of_buoyancy", "upright_in_water"},
 "heat": {"heat_capacity_j_k", "specific_heat_mean", "char_thickness_m", "warmup_tau_s", "cooling_tau_air_s"},
 "thin_parts": [{"part", "of", "length_m", "radius_m", "material", "hollow", "break_force_n", "break_energy_j", "breaks_from_weight_kg"}],
 "mass_by_material_kg": {…}, "yield_kg": {"мясо", "жир", "кости", "покров", "внутренности"},
 "comparison": {"old_mass_kg", "new_mass_kg", "real_mass_kg"?, "new_error_pct"?, "old_error_pct"?},
 "confirmed": bool, "review_line": "…",
 "feeds": {"acoustics": {"density_kg_m3", "mass_kg", "foot_material", "step_surf_db": {"sand", "stone", "leaves", "shallow"}, "step_surf_type"},
           "yield": {"mass_kg", "volume_m3", "fractions": {"meat", "fat", "skin", "bones", "waste"}}},
 "coords": "glTF: Y вверх, метры"}
```

## 9. Связь с «Состояниями» (Мастерская_10/states)

1. **Рантайм без графа.** `Instance.look()` / `M.look(inst)` отдают `{"layers": {…}, "shader": {…}}` в именах states — их можно прямо
   подавать в `states.gdshader` (маски влага/грязь/износ/мох/соль/кровь/копоть/пепел/выцветание/пыль; char, rot, ember, dryness,
   erosion, water_level, puddles). Пары материалов дают след в словаре states (`states_trace`: cut/print/chip).
2. **Граф `states.json`** (`matlib/states_adapter.py`): по привязке строится граф для ассета в формате `workshop.states v1`:
   входы `fire` (1 = костёр 800 °C), `rain` (1 = 20 мм/ч), `water` (погружение), `clock` (скорость времени), `hit` (событие, Дж);
   накопители `dose_<вход>` (секунды воздействия / Дж ударов) и `wetness`; состояния — ступени внешнего слоя главной части с `look`
   ступени; переходы — пороги дозы, **откалиброванные прогоном движка материалов**. Проверяется валидатором `stlib.schema.validate`
   и рантаймом `stlib.graph.simulate` из Мастерская_10/states: смены состояний совпадают по времени с движком материалов.
3. Если формат states изменится — правится только `states_adapter.py` (сами правила не знают о states).

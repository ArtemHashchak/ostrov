# Язык ассета Мастерской — схема 1.0

Один файл **`ассет.json`** на ассет (допустимо латинское имя `asset.json`). Он описывает модель так, чтобы любая игра
(острова, посёлок, зомби-шутер, следующие) взяла её без знания того, как модель делалась: «дай клип движения»,
«где голова», «куда вешать нож», «из чего сделано», «сколько весит». Данные конкретной игры лежат отдельно, в
`ext.<проект>`, и общий файл от них не ломается.

* Машинная схема: `schema/asset.schema.json` (JSON Schema 2020-12). Словари ролей: `schema/vocab.json`.
* Валидатор с понятными сообщениями: `python -m assetlang validate ассет.json`.
* Пути в файле — **относительно папки, где лежит ассет.json**. Оси — как в glTF/Godot: +Y вверх, голова/перед в −Z, метры.

## Пример (сокращён)

```json
{
 "format": "masterskaya.asset", "version": "1.0", "id": "animal.fish_barracuda",
 "what": {"kind": "animal", "archetype": "fish.reef_predator",
          "archetype_chain": ["creature", "vertebrate", "fish", "fish.reef_predator"],
          "names": {"ru": "Барракуда"}, "tags": ["живое", "позвоночное", "вода", "хищник", "риф", "море"],
          "taxonomy": {"phylum": "Chordata", "class": "Actinopterygii"}, "body_class": "fish", "workshop_class": "fish"},
 "files": {"model": "../../../../../new25/SEA/Рыбы/Барракуда/Модель/Игра/animal_fish_barracuda.glb"},
 "parts": [
  {"id": "body", "role": "body", "required": true, "material": "skin",
   "bind": {"bones": ["root", "spine_1", "spine_2"], "nodes": ["Barracuda"], "materials": ["Barracuda"]}},
  {"id": "head", "role": "head", "parent": "body", "required": true, "bind": {"bones": ["head"]}},
  {"id": "tail_fin", "role": "tail_fin", "parent": "body", "bind": {"bones": ["caudal", "caudal_tip"]}}
 ],
 "materials": {"skin": {"ref": "mat:skin.scales_fish", "gltf": ["Barracuda"]}, "eye": {"ref": "mat:eye"}},
 "dimensions": {"length_m": 1.3002, "height_m": 0.3871, "width_m": 0.226, "typical": {"length_m": [0.3, 1.2, 2.7]}},
 "physics": {"material": "flesh", "collider": "capsule", "static": false, "buoyant": true},
 "skeleton": {"template": "fish", "rig": "manual", "bones": ["root", "head", "jaw", "…"], "bone_roles": {"head": "head", "jaw": "jaw"}},
 "clips": {"fps": 30, "available": ["idle", "swim", "dash", "turn", "turn_R", "bite", "death"],
           "roles": {"idle": {"clip": "idle", "loop": true}, "move": {"clip": "swim", "loop": true},
                     "move_fast": {"clip": "dash", "loop": true}, "attack": {"clip": "bite", "loop": false},
                     "death": {"clip": "death", "loop": false}, "eat": {"clip": null}}},
 "sockets": {"eye_L": {"role": "eye", "bone": "eye_L"}, "mouth": {"role": "mouth", "bone": "jaw"}},
 "states": {"graph": "lib:animal", "initial": "alive", "clip_map": {"death": "death"}},
 "variants": {"random": {"size": [0.85, 1.15]}},
 "lod": [{"level": 0, "file": "…/animal_fish_barracuda.glb", "tris": 29100}, {"level": 1, "file": "…_LOD1.glb", "tris": 9408}],
 "modules": {"suggested": ["vision", "acoustics", "scent", "layers", "parts", "yield", "cavity"]},
 "provenance": {"samples": ["SEA/Рыбы/Барракуда/sample"], "source": "скачанная модель, доработана по сэмплам",
                "license": "уточнить по исходнику (скачанная модель)", "created": "2026-11-23"},
 "ext": {"ostrova": {"biome": "риф"}}
}
```

Полные настоящие примеры: `examples/real/*/ассет.json` (23 модели), краткие — `examples/short/*.json`.

## Разделы

| раздел | что в нём | обязателен |
|---|---|---|
| `format`, `version`, `id` | метка `masterskaya.asset`; версия `MAJOR.MINOR`; постоянный id (`[a-z0-9_.-]`) | да |
| `revision` | номер правки самого ассета | нет |
| `extends` | **краткая запись**: архетип, от которого остальное — отличия (см. ниже) | нет |
| `what` | что это: `kind` (animal, plant, item, structure, nature, vehicle, surface, character, material, fx, scene), `archetype` и `archetype_chain`, `names` по языкам (`ru`, `en`, `la`, `uk`…), `description`, `tags`, `taxonomy` (kingdom/phylum/class/order/family/genus/species или category), `body_class` (шаблон автоскелета), `workshop_class` (класс Мастерской) | да (`kind`, `names`) |
| `files` | `model` (glb), `source` (.blend), `textures`, `previews`, `dna`, `passport`, `entity`, `other` | нет |
| `parts` | иерархия частей: `id`, `role`, `parent`, `ru`, `required`, `count` (8 или «6-10»), `side` (L/R/pair/center), `material` (слот), `bind` — привязка к glb: `nodes`, `materials`, `bones` (маски `*`, `?`), `vertex_groups` | нет |
| `materials` | слот → `ref` (ссылка на библиотеку материалов `mat:<id>`), `gltf` (имена материалов в glb), `textures`, `params` (переопределения), `physics` | нет |
| `dimensions` | `length_m`, `height_m`, `width_m`, `model_bbox_m`, `mass_kg`, `density_kg_m3`, `scale_to_real`, `typical` ({ключ: [мин, типично, макс]}), `real` (реальные размеры вида и их источники), `axes` | нет |
| `physics` | `material` (flesh, wood, stone, earth, plant, metal, cloth, shell, glass, plastic, water, rubber, rope, bone — совпадает с `states.asset.material`), `collider`, `static`, `buoyant`, `friction`, `bounce`, `hardness`, `walkable`, `swimmable`, `flammable` | нет |
| `skeleton` | `template` (шаблон автоскелета: fish, bird, quadruped…), `rig` (none/procedural/autorig/manual/imported), `root`, `bones`, `bone_roles` (роль → кость или список) | нет |
| `clips` | `fps`, `available` (клипы, которые есть в модели), `roles` (роль → клип), `shared_by_class`, `note` | нет |
| `sockets` | точки привязки: имя → `role`, `bone` или `node`, `part`, `pos`, `local_translation`, `local_rotation_xyzw`, `side` | нет |
| `perception` | `vision`, `sound`, `scent`, `hearing` — как пишут модули мира (данные модуля целиком); `summary` — короткие числа | нет |
| `states` | `graph` (путь к states.json или `lib:<шаблон>`), `initial`, `typical`, `clip_map` (клип графа → роль клипа) | нет |
| `variants` | `random` (разброс особей: size, hue_shift_deg, brightness…), `list` (самец/самка/окрасы: `id`, `scale`, `params`, `materials`, `patch`), `stages` (яйцо, детёныш) | нет |
| `lod` | уровни: `level` (0,1,2… / impostor / billboard), `file`, `tris`, `distance_m`, `texture_px` | нет |
| `modules` | `suggested` — что Мастерская **предлагает** (галочки, сами не включаются), `enabled` — включённые пользователем, `data` — их выход | нет |
| `generator` | данные генератора формы (из ДНК.json): `profile`, `legs`, `colors`, `pattern`, `shape_params` | нет |
| `quality` | метрики (IoU, треугольники, светофор) | нет |
| `provenance` | `samples`, `method`, `tool`, `tool_version`, `created`, `updated`, `status`, `source`, `source_url`, `license`, `authors`, `converted_from`, `history`, `notes` | нет |
| `ext` | расширения проектов: `ext.<пространство_имён>` | нет |

В общих разделах лишние поля — **ошибка** (так ловятся опечатки: «лишнее поле «knd» — опечатка? Похоже на: kind»).
Всё своё — только в `ext`.

## Роли

Игра обращается к ассету по ролям, а не по именам файлов, узлов и клипов. Словари — `schema/vocab.json`.

* **Роли частей** (78): body, head, neck, jaw, tail, tail_fin, fin, flipper, limb, leg, arm, wing, claw, pincer, antenna,
  eye, beak, tooth, tongue, mouth, ear, shell, carapace, tentacle, bell, sting, feathers, hair, eyelid; trunk, branch,
  crown, leaf, frond, root, flower, fruit, stem, cap, stalk; blade, edge, handle, guard, striker, vessel, lid, strand,
  garment, fastener, contents, barrel, stock; wall, beam, roof, door_leaf, frame, hinge, post, base, slab, opening; mass,
  bark; hull, deck, mast, sail, oar, wheel, chassis, cabin, seat, light; surface, detail, decal.
* **Роли клипов** (44) с запасными ролями: `idle`; `move` (→ walk, swim, crawl, fly, hop, idle), `move_fast` (→ run,
  swim_fast, move), `move_slow`; `walk`, `run`, `swim`, `swim_fast`, `crawl`, `fly`, `glide`, `hop`, `jump`, `climb`,
  `takeoff`, `land`; `turn`, `turn_left`, `turn_right`; `attack`, `attack_alt` (→ attack), `threat`, `startle`, `hit`,
  `death`; `eat`, `call`, `rest`, `hide`, `emerge`, `special`; растения `sway`, `wind`, `wind_strong`; `fall`,
  `collapse`, `split`, `break`; `open`, `close`, `use`, `float`, `drive`, `pulse`.
  Игра просит `move` → получает `swim` у рыбы, `walk` у ящерицы, `hop` у попугая; нет клипа ни для роли, ни для
  запасных — пустой ответ (камень не анимируется). `{"clip": null}` — явно «такого клипа нет».
  Особые клипы вида (ink у кальмара, preen у попугая) получают роль `species:<имя>`.
* **Роли точек привязки** (20): eye (−Z = взгляд), mouth, scent_origin, center_of_mass, hand, grip, grip_alt, hit,
  mount, seat, light, fire, spawn, attach, ground, top, hinge, water_line, muzzle, snap.
* Своя роль проекта пишется с пространством имён: `ostrova:totem`. Незнакомая роль без него — предупреждение.

## Материалы

`materials.<слот>.ref = "mat:<id>"` — ссылка на паспорт материала в библиотеке материалов Мастерской
(`Мастерская_10/materials`, пишется параллельно). Пока библиотеки нет, ссылки разрешаются по запасному списку
`schema/materials_fallback.json` (55 материалов: кожа с чешуёй, оперение, хитин, кора, лист, сталь, песок, вода…;
у каждого физический материал). Когда библиотека появится, `assetlang/bridges.py` возьмёт её первой (любой json с
полем `id`, или файл `<id>.json`, или `{"materials": {...}}`) — менять ассеты не придётся. Привязка «часть → материал»:
`parts[].material` = имя слота; «слот → glb» — `materials.<слот>.gltf`.

## Состояния

`states.graph` — путь к `states.json` (формат `workshop.states/1` из `Мастерская_10/states`) или `lib:<шаблон>`:
animal, tree, item, rock, building, path → `Мастерская_10/states/examples/<шаблон>.states.json`.
Клипы, которые граф просит проиграть (`death`, `fall`, `collapse`, `split`), — это **роли клипов** ассета;
`clip_map` переименовывает, если в графе другое слово. Валидатор предупреждает, если граф просит роль, которой у ассета нет.

## Краткая запись: архетип + отличия

```json
{
 "format": "masterskaya.asset", "version": "1.0", "extends": "fish.reef_predator",
 "what": {"names": {"ru": "Каменный окунь", "la": "Epinephelus marginatus"}},
 "dimensions": {"length_m": 0.9, "mass_kg": 12}
}
```

Разворачивает `python -m assetlang expand файл.json -o ассет.json` или сам загрузчик Godot (если задана папка
архетипов). Правила наложения (одни для цепочки архетипов и для отличий вида):

* объект + объект — сливаются по ключам;
* списки с ключом — `parts` (по `id`), `lod` (по `level`), `variants.list` (по `id`): тот же ключ — дополняется,
  новый — добавляется, `{"id": "fin_anal", "removed": true}` — удаляет;
* прочие списки и значения заменяются целиком; `"tags+": [...]` — дописать в список; `"parts!": [...]` — заменить без
  слияния; `"$remove": ["ключ"]` — убрать унаследованное; `null` — значение «пусто», а не удаление.

## Версии и совместимость

* `version = "MAJOR.MINOR"`. Эта библиотека пишет **1.0** и читает **1.x**.
* **Младшая версия** (1.0 → 1.1) только добавляет необязательные поля и новые роли в словари. Старые файлы остаются
  верными без миграции. Читатель 1.0, получив файл 1.1, читает его, незнакомые поля пропускает (валидатор переводит
  «лишнее поле» в предупреждения) и при сохранении **обязан их сохранить**.
* **Старшая версия** (1.x → 2.0) — переименование, удаление, смена смысла. Для каждой ступени пишется функция миграции
  (`assetlang/migrate.py`, `@register(1, 2)`), цепочка 1→2→3 выполняется по шагам: `python -m assetlang migrate`.
  Загрузчики отказываются читать чужую старшую версию с понятной ошибкой, а не читают молча неправильно.
* Удалять или менять смысл поля в 1.x нельзя. Роль, которую разлюбили, остаётся в словаре с пометкой.
* `ext.<ns>` миграция общего языка не трогает: у каждого проекта своя версия внутри своего блока.
* Архетипы версионируются так же (`"format": "masterskaya.archetype", "version": "1.0"`). Ассет хранит
  **развёрнутый** результат, поэтому правка архетипа не меняет уже сохранённые ассеты; пересобрать — `expand` заново.

## Расширения проектов

```json
"ext": {
 "ostrova":    {"drops": ["кокос", "лист пальмы"], "respawn_days": 5},
 "poselok":    {"damage": 18, "durability": 300},
 "zombie_fps": {"slot": "melee", "headshot_mult": 2.5},
 "masterskaya": {"passport_flavor": "workshop", "passport_rest": {"...": "..."}}
}
```

* Имя пространства — латиница (`[a-z][a-z0-9_-]*`, можно через точку: `studio.game`).
* Общая схема проверяет только, что это объект. Своя схема проекта: положите `ext_schemas/<ns>.schema.json` — валидатор
  проверит блок по ней.
* Игра читает только своё пространство (`a.ext("ostrova")`), чужие пропускает.
* `ext.masterskaya` — служебное пространство самой Мастерской (то, что из паспорта не имеет места в общем языке,
  и данные для обратной конвертации без потерь).

## Конвертеры паспорт.json / ДНК.json ↔ ассет.json

`python -m assetlang from-passport <паспорт.json | папка Модель> [--dna ДНК.json]`, обратно — `to-passport`.
Понимаются 4 вида нынешних паспортов: `masterskaya.passport/1` (и прежнее имя `ostrova.passport/1`) вместе с ДНК,
паспорта модулей мира/тела, старые русские («название», «латынь», «рост_м», «анимации»), паспорта пробного прогона.

| паспорт / ДНК | ассет |
|---|---|
| entity, species | what.names.ru |
| cls | what.workshop_class (+ kind, body_class, архетип) |
| length_m, mass_kg, density_kg_m3, real | dimensions.* |
| files.game / lod1 / blend / textures / dna / entity | files.model, lod[1].file, files.source, files.textures… |
| animations.clips / fps / note | clips.available / fps / note (+ роли по именам) |
| materials[] | materials.<слот> (gltf, textures; ref — от архетипа) |
| modules_enabled, modules | modules.enabled, modules.data |
| quality | quality (+ lod[].tris) |
| perception, sockets (модули мира) | perception, sockets (+ роль точки по имени) |
| impostor (модуль) | lod: 2, 3, impostor с дистанциями |
| ДНК: profile, legs, colors, pattern | generator |
| ДНК: variation (size, hue, brightness), dimorphism, stages | variants.random, variants.list (самец/самка), variants.stages |
| всё прочее (mask, check, hints, planned, card, yield, …) | ext.masterskaya.passport_rest |

Без потерь: после сборки конвертер сам делает обратное преобразование и, где оно дало бы другое значение (редкие
случаи: пустой список клипов у попытки без скелета, разные списки модулей в паспорте и ДНК), кладёт точную копию в
`ext.masterskaya.*_override`. Проверено на всех 28 найденных паспортах (+ 6 ДНК): паспорт → ассет → паспорт
совпадает побайтно по смыслу (`tests.py`, t10).

## Загрузка в движках

### Godot 4 (готово)

`godot/addons/asset_lang/asset_lang.gd` — один файл, без зависимостей:

```gdscript
var A = preload("res://addons/asset_lang/asset_lang.gd")
A.archetypes_dir = "res://archetypes"            # чтобы читать и краткую запись (extends)
var a = A.load_file("res://animals/barracuda/ассет.json")
if a.is_ok():
    var model = a.instantiate_model()            # из импорта (res://) или напрямую GLTFDocument
    add_child(model)
    a.play(model, "move")                        # swim у рыбы, walk у ящерицы, hop у попугая
    var head_bone = a.bone_for_role("head")
    var eyes = a.sockets_by_role("eye")
    var my = a.ext("ostrova")
```

Методы: `id, kind, archetype, is_a, get_name, tags, has_tag; parts, part, parts_by_role, part_children,
nodes_for_role, bones_for_role, find_part_nodes; material_slot, material_for_part; dim, physics, skeleton,
bone_for_role; clip_roles, clip_for_role, clip_loops, has_clip_role, play, find_animation_player, resolve_animation;
sockets, socket, sockets_by_role, state_graph_path, ext, perception; resolve_path, model_path, lod_path,
instantiate_model; expand_short, merge`.

### Unity (заметки, без реализации)

* Читать `ассет.json` как `TextAsset` (имя `asset.json`, если сборщик не любит кириллицу) и разбирать
  Newtonsoft.Json в `JObject` — разделы необязательны, строгий класс-модель неудобен; `ext` — `JObject`.
* glb — через glTFast или UnityGLTF; имена узлов, материалов и костей сохраняются, `parts[].bind.nodes` ищутся
  `transform.Find`/обходом, кости — в `SkinnedMeshRenderer.bones`.
* Клипы glTF импортируются как `AnimationClip` с теми же именами; таблица ролей → `AnimatorOverrideController`
  (стейты Animator названы ролями: Idle/Move/Attack/Death, а клипы подставляются из `clips.roles`), запасные роли —
  та же таблица `CLIP_FALLBACK`, что в vocab.json.
* Оси: glTF +Y вверх, вперёд −Z; glTFast сам переводит в Unity (+Z вперёд) — `sockets.*.pos` нужно отразить по Z так же.
* `materials.*.ref` → свой `ScriptableObject`-справочник материалов; `physics.material` → `PhysicMaterial`.
* Краткую запись (`extends`) лучше разворачивать заранее (`python -m assetlang expand`) в шаге сборки (AssetPostprocessor).

### Unreal Engine 5 (заметки, без реализации)

* Импорт glb — встроенный Interchange (UE 5.1+); кости и анимации получают имена из glTF.
* `ассет.json` читать `FJsonSerializer` → `TSharedPtr<FJsonObject>`; удобно завести `UPrimaryDataAsset`
  («Asset Language Data») и заполнять его скриптом импорта (Python Editor Scripting умеет и разбор JSON, и Interchange).
* Роли клипов → `TMap<FName, UAnimSequence*>`; Animation Blueprint берёт клип по роли (`Move`, `Attack`), запасные роли —
  та же таблица.
* Точки привязки → `USkeletalMeshSocket` на костях из `sockets.*.bone` (Unreal: +Z вверх, +X вперёд, сантиметры —
  перевести из glTF: ×100 и поворот осей).
* `physics` → `UPhysicalMaterial` и Physics Asset; `lod[]` → LOD-группы меша; `ext.<проект>` — свой `UStruct`.

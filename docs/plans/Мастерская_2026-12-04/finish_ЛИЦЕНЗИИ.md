# Доводка — лицензии того, на чём она построена

Проверено 3 декабря 2026 года по файлам LICENSE в самих пакетах или репозиториях. Всё из списка разрешает коммерческое использование.

| Что | Откуда | Лицензия | Как используется | Что обязаны делать |
|---|---|---|---|---|
| **AssetFurnace** (image-to-3dlab), коммит `cb3d717` от 03.12.2026 | github.com/Bingeljell/image-to-3dlab | **Apache-2.0** (LICENSE и NOTICE в корне репозитория) | Без изменений лежат в `finish/vendor/assetfurnace/`: `scripts/blender_retopo_bake.py` (ретопология: `decimate_ratio`, `quadriflow_reduced`, `unwrap_islands`), `image_to_3dlab/photo_paint.py` (Pixel Match), `view_align.py`, `outline_check.py`. С изменениями: функция `rasterize` в `finish/raster.py` (растр с z-буфером; изменение отмечено в шапке файла). | Хранить рядом их LICENSE и NOTICE (лежат в `vendor/assetfurnace/`). В изменённых файлах помечать, что они изменены. Их товарный знак не использовать. |
| **xatlas** (ядро, Jonathan Young) | github.com/jpcy/xatlas | **MIT** | Развёртка UV (`finish/uvmap.py`) | Хранить текст MIT |
| **xatlas-python** 0.0.11 (Markus Worchel) | PyPI `xatlas`, github.com/mworchel/xatlas-python | **MIT** (`dist-info/licenses/LICENSE`) | Привязка xatlas к Python. Необязательна: без неё развёртка идёт через Blender Smart UV | Хранить текст MIT |
| **QuadriFlow** (Huang, Zhou, Nießner, Shewchuk, Guibas, 2018) | github.com/hjwdzh/QuadriFlow, встроен в Blender как `quadriflow_remesh` | **BSD-3-Clause** | Вариант ретопологии `quadriflow`, а также внутри варианта `af` | Сохранять копирайт при распространении. Мы распространяем не QuadriFlow, а только вызов его из Blender |
| **meshoptimizer / gltfpack** 1.3 (Arseny Kapoulkine) | github.com/zeux/meshoptimizer; npm `gltfpack` | **MIT** (LICENSE.md в пакете npm) | Необязательное сжатие `*_packed.glb` (`opts.gltfpack`). В `bin/` лежат программа для Linux и npm-версия (WebAssembly, запускается через node на любой системе). Для Mac: `gltfpack-macos.zip` из релизов GitHub или `npx gltfpack` | Хранить текст MIT |
| **Blender** 5.x (bpy) | blender.org | **GPL-2.0-or-later** | Среда выполнения: voxel remesh, Decimate, QuadriFlow, Smart UV, запекание Cycles, импорт и экспорт glTF | Модели, которые делает Blender, программа не заражает: на них GPL не распространяется. Скрипты, вызывающие `bpy`, по позиции Blender Foundation при распространении должны идти под GPL-совместимой лицензией. Наш код можно выпускать под Apache-2.0 или MIT: обе совместимы с GPLv3 |
| numpy, scipy, Pillow, OpenCV | PyPI | BSD-3 / BSD-3 / MIT-CMU (HPND) / Apache-2.0 | numpy и Pillow нужны всегда. scipy (быстрый поиск соседей) и OpenCV (только для Pixel Match из AssetFurnace) необязательны | Хранить тексты лицензий |

## Что НЕ используется

- Модели Hunyuan (территориальные ограничения).
- RMBG-2.0 (некоммерческая лицензия).
- Скелет SkinTokens и анимации Kimodo из AssetFurnace.

Телеметрию AssetFurnace (`assetfurnace.com/api/usage`) мы не переносили: файлы из `vendor/` в сеть не ходят. Это проверено поиском по ним: `grep -n "http\|urlopen\|requests"` находит только ссылки в комментариях.

## Как Доводка работает без необязательных пакетов (Python внутри Blender на Mac)

| Нет пакета | Что делается вместо |
|---|---|
| scipy | поиск соседей идёт через `mathutils.kdtree` (медленнее). Pixel Match из AssetFurnace недоступен (`color_method=own`, это значение и так стоит по умолчанию) |
| xatlas | развёртка через Blender Smart UV с доводкой перекрытий из AssetFurnace |
| OpenCV | Pixel Match из AssetFurnace недоступен |
| gltfpack | сжатие пропускается, в журнал пишется запись |

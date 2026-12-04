# Чужие компоненты внутри Каталога

Всё лежит внутри программы (`app/ui/vendor/`), интернет не нужен. Все лицензии разрешают коммерческое использование.

| Компонент | Версия | Что делает | Лицензия | Файлы |
|---|---|---|---|---|
| three.js | 0.187.0 | 3D-просмотр (WebGL), загрузка glb/gltf, орбита, анимации | MIT | `vendor/three/build/three.module.js`, `three.core.js`, `vendor/three/examples/jsm/{loaders/GLTFLoader.js, loaders/DRACOLoader.js, controls/OrbitControls.js, environments/RoomEnvironment.js, utils/BufferGeometryUtils.js, utils/SkeletonUtils.js}`; полный текст лицензии — `vendor/three/LICENSE` |
| Draco decoder (Google) | из пакета three 0.187.0 | распаковка сжатых Draco-моделей | Apache-2.0 | `vendor/three/examples/jsm/libs/draco/gltf/*` (см. `README.md` там же) |
| meshoptimizer decoder (Arseny Kapoulkine) | из пакета three 0.187.0 | распаковка моделей, сжатых meshopt | MIT | `vendor/three/examples/jsm/libs/meshopt_decoder.module.js` (лицензия в заголовке файла) |

Остальное (сервер на Python, индексация, интерфейс) написано для этой программы и использует только стандартную библиотеку Python.

## Почему three.js, а не готовый веб-компонент `<model-viewer>`

`<model-viewer>` (Google, Apache-2.0) — зрелый и удобный компонент, но в нём нет показа скелета, режима каркаса,
переключения LOD с сохранением камеры, пола с масштабом и подсчёта костей/материалов, а всё это нужно Каталогу.
three.js — тот же движок, на котором построен `<model-viewer>`, только без обёртки, поэтому эти функции
делаются напрямую. Лицензия MIT: можно использовать и в платных продуктах, нужно только сохранить текст лицензии
(он лежит в `vendor/three/LICENSE`).

## Текст лицензии MIT (three.js, meshoptimizer)

```
The MIT License

Copyright © 2010-2026 three.js authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

Apache-2.0 (Draco): https://www.apache.org/licenses/LICENSE-2.0 — разрешает коммерческое использование;
при распространении нужно сохранять уведомления об авторских правах (они в файлах декодера).

## Редактор
- `app/ui/editor/lib/meshopt_simplifier.module.js` — meshoptimizer (Arseny Kapoulkine), лицензия MIT. Взят из пакета three.js 0.187 (examples/jsm/libs).

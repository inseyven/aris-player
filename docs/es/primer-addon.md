# Tu primer add-on

En diez minutos tendrás un catálogo tuyo en Aris, con su ficha y su botón de
reproducir. Solo hace falta un editor de texto. El resultado terminado está en
[`examples/first-addon`](../../examples/first-addon).

## Cómo funciona

Un add-on es una carpeta con dos archivos. `manifest.json` dice qué es y a dónde
se conecta. `main.js` contesta cuando Aris le pregunta:

| Aris pregunta | Tú contestas |
|---|---|
| `catalog`: ¿qué hay? | Una lista de fichas pequeñas |
| `meta`: ¿cómo es esta? | La ficha entera |
| `stream`: ¿desde dónde se ve? | Una o varias direcciones de vídeo |

No dibujas nada: eso lo hace Aris, y así tu add-on se ve bien en todos los
estilos y en la tele.

## 1. Pon tus vídeos a mano

Crea una carpeta con `first.mp4` y `second.mp4`, y una imagen de cada uno con el
mismo nombre: `first.jpg` y `second.jpg`. Para servirla en tu ordenador, abre un
terminal en ella. Con [Python](https://www.python.org) instalado:

```sh
python -m http.server 8000 --bind 127.0.0.1
```

## 2. El manifiesto

En otra carpeta, `mis-cortos`, crea `manifest.json`:

```json
{
  "aris": 1,
  "id": "com.example.shorts",
  "version": "1.0.0",
  "name": { "en": "My Shorts", "es": "Mis cortos" },
  "description": { "es": "Dos películas para aprender." },
  "author": "Tu nombre",
  "resources": ["catalog", "meta", "stream"],
  "types": ["movie"],
  "idPrefixes": ["shorts:"],
  "catalogs": [
    { "type": "movie", "id": "all", "name": { "es": "Mis cortos" }, "extra": [{ "name": "search" }] }
  ],
  "settings": [
    { "key": "folder", "type": "url", "title": { "es": "Dónde están tus películas" },
      "placeholder": "http://127.0.0.1:8000/" }
  ],
  "permissions": { "network": ["setting:folder"], "localNetwork": true }
}
```

- `id` es su nombre para siempre. Cámbialo por uno tuyo y no lo toques más.
- `idPrefixes` le dice a Aris qué fichas son tuyas.
- `permissions` es lo que verá la persona antes de añadirlo. Aquí solo pide la
  dirección que ella misma escriba. **Pide lo mínimo.**

## 3. El script

Al lado, crea `main.js`:

```js
var films = [
    { id: "shorts:first", name: "Primera", year: "2026", file: "first.mp4", about: "De qué va." },
    { id: "shorts:second", name: "Segunda", year: "2025", file: "second.mp4", about: "Otra más." }
];
function folder() {
    var at = aris.settings().folder || "http://127.0.0.1:8000/";
    return at.slice(-1) === "/" ? at : at + "/";
}
function card(f) {
    return { id: f.id, type: "movie", name: f.name, year: f.year, description: f.about,
             poster: folder() + f.file.replace(".mp4", ".jpg") };
}
function find(id) { return films.filter(function (f) { return f.id === id; })[0]; }

aris.catalog(function (q) {
    var words = ((q.extra && q.extra.search) || "").toLowerCase();
    return { metas: films.filter(function (f) { return f.name.toLowerCase().indexOf(words) >= 0; }).map(card) };
});
aris.meta(function (q) {
    var f = find(q.id);
    return { meta: f ? card(f) : null };
});
aris.stream(function (q) {
    var f = find(q.id);
    aris.log("asked for", q.id);
    return { streams: f ? [{ url: folder() + f.file, title: "Mi copia" }] : [] };
});
```

## 4. Pruébalo

![El add-on de ejemplo en Descubrir](../img/es/first.webp)

1. En Aris: *Add-ons › Añadir › Desde una carpeta…* y elige `mis-cortos`.
2. Sale en *En desarrollo*. Añádelo.
3. En su configuración escribe `http://127.0.0.1:8000/`.
4. Ve a *Descubrir*: ahí están tus dos películas.

Cuando cambies el código, pulsa **Leer de nuevo** en su configuración. Allí se ve
también lo que escribas con `aris.log`.

## Si no sale

| Ves | Suele ser |
|---|---|
| El add-on no aparece | Falta una coma en `manifest.json`, o el archivo no está en la raíz de la carpeta |
| Aparece vacío | El script ha fallado: mira su registro |
| Hay fichas, pero sin imagen | La dirección no está en `permissions`, o el nombre del `.jpg` no coincide |
| No se reproduce | Abre la dirección del vídeo en el navegador: si ahí no va, tampoco en Aris |

## 5. Repártelo

Comprime la carpeta en un `.zip` y cámbiale el nombre a `mis-cortos.arise`.
Quien lo reciba lo abre con doble clic. Para actualizarlo, sube el número de
`version` y reparte el archivo nuevo: los ajustes de cada persona se quedan.

Antes de compartirlo:

- Solo contenido tuyo, libre o con permiso. De lo que repartas respondes tú.
- Ninguna clave escrita en el código: pídela en un ajuste de tipo `password`.
- Los permisos justos. «Cualquier web» asusta, y con razón.

## Y después

Este ya sirve en Windows y en Mac. Si el tuyo carga páginas o vídeo protegido, lee
[un add-on para los dos](windows-y-mac.md).

En la [referencia](../addons.md) (en inglés): series y episodios, canales de TV,
subtítulos, manga, filtros, y una pestaña propia con tus colores. Si necesitas
un servidor (cuentas, ventas, un catálogo que cambia para todos), haz un add-on
web. Si quieres vender tus películas, sigue con [Tu cartelera](tu-cartelera.md).

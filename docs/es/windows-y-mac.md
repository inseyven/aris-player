# Un add-on para Windows y Mac

Un add-on es un script y unas imágenes, y Aris lo ejecuta igual en los dos. **Haces un
solo archivo `.arise` y sirve en ambos.** Esta guía cuenta lo poco que sí cambia y cómo
probarlo.

¿Nunca has hecho uno? Empieza por [tu primer add-on](primer-addon.md).

## Lo que es igual

Catálogos, fichas, enlaces, subtítulos, manga, filtros, ajustes, permisos,
almacenamiento y su propia pestaña. Si tu add-on solo usa `aris.http`, no tienes que
cambiar nada.

## Lo que cambia

| | Windows | Mac |
|---|---|---|
| `aris.system` | `"windows"` | `"macos"` |
| `aris.browser.render` carga la página en | Microsoft Edge (WebView2) | WebKit, como Safari |
| Vídeo protegido | PlayReady, Widevine | FairPlay |
| Necesita | Windows 10 u 11, de 64 bits | Chip de Apple, macOS 15 o posterior |

`aris.system` y las páginas en Mac llegaron con **Aris 1.5.0**. Antes, `aris.system` es
`undefined`.

## Páginas que necesitan un navegador

`aris.browser.render` se escribe igual para los dos. Como cada uno usa un navegador
distinto:

- **Espera a algo que necesites**, no a que pase un tiempo: `waitFor: ".player"`.
- **No des por hecho que la página sea idéntica.** Algunas webs mandan otra a Safari.
- **Usa los `headers` que vienen con cada vídeo** y pásalos tal cual. Llevan el nombre
  del navegador que lo pidió, y algunas webs lo comprueban.
- **Escribe el `script` en su sitio**, como `script: function () { … }`. Se ejecuta en
  la página, así que no ve tus variables.

```js
aris.browser.render("https://video.example.com/watch/123", {
    waitFor: ".player",
    capture: "media"
}).then(function (r) {
    var v = r.media[0];
    return { streams: v ? [{ url: v.url,
                             behaviorHints: { proxyHeaders: { request: v.headers } } }] : [] };
});
```

En Windows, un ordenador sin WebView2 no puede cargar páginas, y Aris lo dice. Windows 11
ya lo trae.

## Vídeo protegido

Ninguna protección sirve en los dos, así que tu servicio necesita FairPlay para Mac y
PlayReady o Widevine para Windows. Dale a cada uno la suya:

```js
aris.stream(function (q) {
    var mac = aris.system === "macos";
    return { streams: [{
        title: "HD",
        url: mac ? "https://cdn.example.com/film/master.m3u8"
                 : "https://cdn.example.com/film/manifest.mpd",
        drm: mac ? { system: "fairplay",
                     licenseUrl: "https://licence.example.com/fairplay",
                     certificateUrl: "https://licence.example.com/fairplay.cer" }
                 : { system: "widevine",
                     licenseUrl: "https://licence.example.com/widevine" }
    }] };
});
```

Si solo tienes una, responde `{ streams: [] }` en el otro sistema y di en la descripción
dónde se ve: es mejor que un vídeo que falla. El resto está en
[la referencia](../addons.md#protected-video-in-testing), en inglés.

## Pregunta qué puede hacer, no dónde está

Usa `aris.system` solo para elegir entre dos cosas que existen, como arriba. Para lo
demás, inténtalo y ten una salida:

```js
aris.browser.render(url, { waitFor: "h1" }).catch(function (e) {
    aris.log("sin página:", e.message);
    return null;                       // y sigue con lo que tengas
});
```

## El paquete

1. Escribe los nombres de archivo siempre igual, también las mayúsculas: `Logo.png` no es
   `logo.png`.
2. Comprime la carpeta. En Windows, *Comprimir en archivo ZIP*; en un Mac, *Comprimir*.
   Aris deja fuera lo que Finder añade por su cuenta.
3. Cambia `.zip` por `.arise`. Si Windows no enseña la terminación, activa *Ver › Mostrar ›
   Extensiones de nombre de archivo* en el Explorador.

Es el mismo archivo para los dos: no hagas dos. En ambos se abre con doble clic, o desde
*Add-ons › Añadir › Archivo .arise…*.

## Pruébalo en los dos

[`examples/windows-and-mac`](../../examples/windows-and-mac) es un add-on que prueba todo
lo de esta página y dice qué funciona en el ordenador en el que está. Añádelo desde
*Add-ons › Añadir › Desde una carpeta…*.

¿No tienes Mac, o no tienes Windows? Pide a alguien que añada tu add-on desde su carpeta,
no desde el `.arise`: solo así sus ajustes enseñan lo que escribe tu script, y te lo puede
mandar.

## Cuando falla en uno de los dos

| Aris, o el registro del add-on, dice | Suele ser |
|---|---|
| *El add-on no responde a esta petición* (antes de la 1.5.2, *No se ha encontrado ahí (404)*) | Tu script no tiene nada para eso. El manifest ofrece un catálogo, por ejemplo, y no hay ningún `aris.catalog(…)` |
| *El add-on ha tenido un problema* | Un error en tu script. Su registro dice la línea |
| *La página no estuvo lista a tiempo* | Lo que esperas en `waitFor` no está en esa página. Mira `r.html` con `waitFor: "load"` |
| *Cargar páginas necesita Microsoft Edge WebView2* | Ese Windows no lo tiene |
| Se ve en uno y no en el otro | El `drm` del enlace, o unos `headers` escritos a mano |

**¿Es Aris o tu add-on?** Añade el ejemplo de arriba. Si dice que sí a todo, busca en tu
add-on.

Los avisos de Aris están en:

- Windows: `%APPDATA%\ARIS\ARIS\messages.txt`
- Mac: `~/Library/Application Support/ARIS/ARIS/messages.txt`

Pueden llevar nombres de tus archivos: míralos antes de compartirlos.

## Antes de repartirlo

- [ ] Un solo archivo `.arise`, probado en Windows y en un Mac.
- [ ] Vídeo protegido: un enlace para cada sistema, o ninguno y la descripción lo dice.
- [ ] Ningún `headers` con el nombre de un navegador escrito a mano.
- [ ] Si necesita `aris.system` o páginas en Mac, pon «Aris 1.5.0 o posterior» en su descripción.
- [ ] Solo lo que es tuyo, libre o usado con permiso.

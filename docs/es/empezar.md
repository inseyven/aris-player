# Empezar con Aris Player

Aris Player es un reproductor para Windows y Mac: tus vídeos y tu música, y también
cómics y manga. Es gratis, sin anuncios y de código abierto. No trae
películas, series ni cómics: pones los tuyos, o los de los add-ons que añadas.

## Qué necesitas

- Windows 10 u 11, de 64 bits, o [un Mac](#en-un-mac).
- Para HDR, una pantalla HDR con «Usar HDR» activado en Windows.
- Para RTX Video, una gráfica NVIDIA RTX. Sin ella, el resto funciona igual.

## Instalar

1. Descarga `Aris-Player-Setup` de la página oficial.
2. Ábrelo. **Windows puede avisar de que no reconoce la aplicación**: todavía
   no lleva una firma que Windows conozca. Pulsa *Más información* y después
   *Ejecutar de todas formas*, solo si lo has bajado de la página oficial.
3. Se instala para tu usuario, sin pedir permisos de administrador.

Para asegurarte de que tu copia es la buena, abre *Ajustes › Avanzado*: en
*Esta copia* tiene que poner «Oficial, firmada por Seyven».

### En un Mac

Necesita un Mac con chip de Apple (M1 o
posterior) y macOS 15 o posterior.

1. Abre `Aris-Player-…-mac.dmg` y arrastra Aris a Aplicaciones.
2. Ábrelo. **macOS dirá que no puede comprobarlo**, porque Apple no conoce su
   firma. Cierra ese aviso.
3. Ve a *Ajustes del Sistema › Privacidad y seguridad*, busca Aris abajo del todo y
   pulsa *Abrir igualmente*. Solo si lo has bajado de la página oficial.

RTX Video solo está en Windows: en un Mac, ese trabajo lo hace el reescalado de
Apple. Y un Mac solo reproduce vídeo protegido con FairPlay.

## La primera vez

La introducción te pregunta tres cosas, y todas se pueden cambiar después:

- **Un ambiente**: los colores de la app.
- **Tus carpetas**: Aris busca en ellas y ordena películas, series y álbumes.
  No mueve ni cambia de nombre nada.
- **La imagen**: superresolución y RTX Video HDR, si tu equipo puede.

## Dos lados

![Inicio](../img/es/home.webp)

Junto a la búsqueda hay dos botones:

- **Reproductor**: lo que tienes en tu ordenador. Música, Vídeo, Listas y Fuentes.
- **En línea**: lo que llega por los add-ons. Descubrir, Leer y Calendario.

Inicio está en los dos. Add-ons y Ajustes, siempre abajo a la izquierda.

## Reproducir

![El reproductor](../img/es/player.webp)

| Para | Haz |
|---|---|
| Abrir algo suelto | Arrástralo a la ventana, o `Ctrl+O` |
| Abrir un enlace | Pégalo en la búsqueda, o `Ctrl+U` |
| Pausar | Clic en la imagen, o `Espacio` |
| Pantalla completa | Doble clic |
| Ver todas las opciones | Clic derecho sobre la imagen, o el botón «…» |
| Seguir con otra cosa mientras suena | La flecha de volver: el vídeo queda al pie de la página |

En un Mac, `⌘` hace lo que aquí hace `Ctrl`.

En el menú, la chincheta de cada opción la deja fija en la fila de controles.
Los demás atajos están en *Ajustes › Atajos*.

## Leer

![El lector, con Pepper&Carrot de David Revoy (CC BY 4.0)](../img/es/reader.webp)

En *Leer* están tus cómics: archivos `.cbz` y carpetas de imágenes, o los de un
add-on. Se lee por páginas, a doble página o en una tira. La lámpara cambia la
luz y el sitio donde lees.

*Traducir* lee los bocadillos y los rotula en tu idioma **en tu ordenador**:
ninguna página sale de él. La primera vez descarga el traductor (cerca de 2 GB
el rápido, más el cuidadoso).

- **Un capítulo entero por adelantado**: en la misma nota, este o el siguiente. Puedes
  seguir leyendo o cerrar el lector: continúa mientras Aris esté abierto.
- **Un bocadillo mal traducido**: haz clic derecho en él y escríbelo tú. *Como estaba*
  recupera el del traductor.

## En la tele

![El modo TV](../img/es/tv.webp)

El botón de la pantalla, abajo a la izquierda, abre el modo TV: todo grande y
con mando. También se entra al conectar uno.

## Los torrents y tu VPN

Si usas una VPN, Aris puede mandar los torrents solo por ella: *Ajustes › Red y
streaming › Tu VPN*.

1. Conecta tu VPN en su propia app, como siempre. Aris no trae ninguna.
2. Activa *Torrents solo por tu VPN*. Aris dice cuál ha encontrado; si tienes varias
   (la del trabajo, por ejemplo), elígela ahí.

Si la VPN se desconecta, los torrents se paran al momento y siguen cuando vuelve.
Cubre los torrents: los add-ons y las webs usan la red como la use el ordenador.
Aris no puede saber si una VPN es buena ni si guarda registros.

## Si algo falla

- Mantén pulsada `Mayús` al abrir Aris para arrancar en modo seguro, con los
  add-ons en pausa.
- `%APPDATA%\ARIS\ARIS\messages.txt` (en un Mac,
  `~/Library/Application Support/ARIS/ARIS/messages.txt`) guarda los avisos de la última vez.
  Puede llevar nombres de tus archivos: míralo antes de compartirlo.

La carpeta se llama `ARIS` porque así se llamaba el programa. Es la misma.

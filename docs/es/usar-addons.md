# Usar add-ons

Un add-on le da a Aris catálogos, fichas, enlaces, subtítulos o páginas para
leer. Lo dibuja todo Aris; el add-on solo trae los datos. **Aris no recomienda
ninguno**: tú decides cuáles usas y respondes de lo que ves con ellos.

## Añadir uno

![La página de Add-ons](../img/es/addons.webp)

| Tienes | Haz |
|---|---|
| Una dirección que acaba en `/manifest.json` | *Add-ons › Añadir*, y pégala |
| Un archivo `.arise` | Suéltalo en un puesto, doble clic, o *Añadir › Archivo .arise…* |
| Una carpeta que estás programando | *Añadir › Desde una carpeta…* |
| La copia de tus add-ons | *Añadir › Una lista mía…* |

Antes de añadirlo, Aris te enseña a qué direcciones se conecta un add-on
`.arise`. Si pide «cualquier web» y no entiendes por qué, no lo añadas.

## Vigilante: qué ver

Vigilante viene con Aris y espera en *Add-ons › Añadir*. Trae películas
y series para curiosear, con su ficha, su reparto y cuándo sale cada episodio.
**Es solo información: no tiene vídeos ni enlaces a ellos.**

- Las series funcionan nada más añadirlo, con datos de [TVmaze](https://www.tvmaze.com)
  (CC BY-SA 4.0), en inglés.
- Las películas, y todo en tu idioma, llegan de [TMDB](https://www.themoviedb.org)
  con una clave gratuita tuya. Sus ajustes te llevan en tres pasos: crear tu cuenta,
  conseguir la clave y pegarla. Aris te dice al momento si funciona.

La clave se queda en tu ordenador y solo se envía a TMDB. Es la misma que busca las
fichas de tus propias películas (*Ajustes › Biblioteca*).

Este producto usa la API de TMDB, pero TMDB no lo avala ni lo certifica.

## Los add-ons de Stremio

La mayoría funcionan en Aris, porque hablan el mismo formato.

1. Copia la dirección del add-on. Acaba en `/manifest.json`, por ejemplo
   `https://mi-addon.example/manifest.json`.
2. Si el add-on se configura en su web, hazlo allí primero y copia la dirección
   que te dé: lleva dentro tus ajustes.
3. En Aris, abre *Add-ons › Añadir* y pégala.

Si tienes tu colección exportada en un archivo, *Una lista mía…* la lee entera.

> La dirección de un add-on configurado puede llevar tus claves. Trátala como
> una contraseña: no la publiques ni salga en una captura.

Stremio es una marca de Smart Code OOD. Aris Player no está afiliado a ellos ni
cuenta con su respaldo.

## Tenerlos en orden

- Cada grupo es un puesto. **Arrastra** un add-on dentro de su puesto o a otro, o
  monta uno tuyo. Con el teclado: *Alt* y las flechas.
- El de arriba manda: sus filas salen antes en Descubrir y Aris le pregunta primero.
- El interruptor lo **apaga** sin borrarlo.
- Un clic abre su nota, con sus filas de Descubrir: cada una se ve o no, en el orden
  que quieras. *Ajustes* abre su página.
- **El cajón NSFW** está abajo del todo. Arrastra ahí lo que no quieras a la vista. No
  sale en Descubrir, Inicio ni el buscador hasta que pulses *NSFW*, y se esconde otra
  vez al cerrar Aris.
- *… › Exportar mi lista…* guarda una copia. También puede llevar claves.

## Compartirlos

Pásale a un amigo la **dirección** del add-on o su **archivo `.arise`**. Lo añade igual
que tú, sin cuentas por ninguna de las dos partes.

Mira antes la dirección: si configuraste el add-on en su página, puede llevar una clave
tuya. Comparte entonces esa página, para que tu amigo lo configure con la suya. Lo mismo
vale para una lista exportada, que guarda cada dirección tal cual.

## Qué puede ver un add-on

- **`.arise`**: se ejecuta encerrado dentro de Aris. No ve tus archivos ni otros
  add-ons, y solo llega a las direcciones que enseñó.
- **Por dirección**: es un servicio en internet. Sabe lo que buscas y abres con
  él, y tu dirección IP, como cualquier web.

¿Quieres hacer uno? Sigue con [Tu primer add-on](primer-addon.md).

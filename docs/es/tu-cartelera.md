# Tu cartelera: vende tus películas desde tu add-on

Puedes vender tus películas dentro de Aris con un add-on tuyo: un estreno a una
hora, un alquiler, una compra o una propina. **Aris no cobra ni recibe nada.**
El dinero va de tu público a tu plataforma de pago, y de ahí a ti.

La plantilla está en [`addon-template`](../../addon-template). Es un servicio web
pequeño que pones en tu propia cuenta.

## Quién hace qué

| Parte | Se encarga de |
|---|---|
| Tú | Los derechos, los precios y las condiciones de venta |
| [Cloudflare](https://www.cloudflare.com) | Alojar tu add-on y su página de administración |
| [Paddle](https://www.paddle.com) | Cobrar, el IVA de cada país, los recibos y las devoluciones |
| [Mux](https://www.mux.com) | Guardar y emitir tus vídeos con enlaces que caducan |
| Aris | Enseñar tu cartelera y reproducir. No se queda nada |

Paddle y Mux son los que trae hechos la plantilla. Tienen sus propias comisiones
y condiciones: míralas en sus webs antes de poner precios.

## 1. Pruébalo en tu ordenador, sin dinero

Con [Node.js](https://nodejs.org) 18 o posterior, en la carpeta `addon-template`:

1. Crea un archivo `.dev.vars` con una línea: `ADMIN_PASSWORD=la-que-quieras`.
2. Ejecuta `npm install` y después `npx wrangler dev --port 8787`.
3. Abre `http://127.0.0.1:8787/admin` y entra con esa contraseña.
4. Crea una película con un enlace directo a un vídeo, ponle precio y márcala
   como publicada (*Published*).
5. En Aris, *Add-ons*, añade `http://127.0.0.1:8787/manifest.json`.

Compra una entrada: el pago es de prueba y Aris te lo dice. Hasta aquí no has
abierto ninguna cuenta.

## 2. Ponlo en internet

Crea una cuenta en Cloudflare y sigue el paso 1 de
[la plantilla](../../addon-template/README.md) (en inglés). Son cinco órdenes.

**Usa un dominio tuyo desde el principio**, como `cine.tuestudio.com`. Aris
reconoce tu add-on por su dirección: con tu dominio, un día podrás mudarte sin
que tu público lo note.

## 3. Conecta los cobros y el vídeo

La plantilla explica qué claves crear en Paddle y en Mux y dónde ponerlas.
Empieza con el entorno de pruebas de Paddle. Para el de verdad, Paddle revisa
antes tu actividad y tu web: cuenta con unos días.

## 4. Elige cómo se vende

| Modalidad | Qué es |
|---|---|
| Estreno | Entrada para un día y una hora. Puede verse a la vez, todos en el mismo punto |
| Alquiler | Tantas horas desde que se empieza a ver |
| Compra | Para siempre |
| Propina | Lo que cada cual quiera, también en una película gratis |

Para prensa hay **pases de prensa** (*screeners*): un enlace por persona que
caduca cuando digas.

## 5. Studio

![Studio, con ventas de ejemplo](../img/es/studio.webp)

Studio es tu despacho dentro de Aris: lo que has ganado, cuánta gente ha visto
cada película y hasta dónde, y tus próximos estrenos.

- **Para curiosear**: *Ajustes › General › Mostrar Studio en la barra lateral*, y
  dentro *Ver un ejemplo*, con cifras inventadas.
- **Para el tuyo**: en tu página de administración, *Link a device*, y abre el
  enlace en el ordenador donde usas Aris.

## Lo que ve quien compra

![La ficha de una película en venta](../img/es/box.webp)

Abre tu película, elige la entrada y paga en su navegador. Vuelve a Aris y la
entrada ya está ahí, guardada en su ordenador. Si cambia de equipo, *Recuperar
mis compras* la trae con su correo y el número de pedido.

Tu add-on no guarda nombres, direcciones IP ni tarjetas. El correo se queda solo
como una huella que no se puede leer. Cada persona puede desactivar que sepas
hasta dónde ha visto.

## Antes de vender de verdad

- [ ] Tienes los derechos de todo: música, archivo e intérpretes.
- [ ] Has escrito tus condiciones de venta. En la Unión Europea hay 14 días para
      desistir, salvo que quien compra acepte perderlos al empezar a ver.
- [ ] Cada película lleva su clasificación por edades.
- [ ] Has hecho una compra entera en pruebas: pagar, ver y devolver.
- [ ] Alguien que sepa de impuestos en tu país ha visto cómo vas a cobrar.

Esta guía no es un consejo legal ni fiscal.

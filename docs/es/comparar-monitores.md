# Comparar monitores con el modo VS

El modo VS pone el mismo vídeo en dos monitores a la vez, sincronizado, y le da
a cada uno **la imagen hecha para él**: su HDR, su brillo y su resolución. Es
para quien prueba pantallas, las compara en vídeo o está eligiendo una.

Duplicar la pantalla no sirve para esto: obliga a los dos a compartir
la misma señal.

## Preparar

1. Conecta los dos monitores y, en Windows, elige **Extender** (no Duplicar). En un
   Mac, *Ajustes del Sistema › Pantallas*, sin duplicar ninguna.
2. Pon cada uno en su resolución y frecuencia. Activa el HDR en los que lo tengan.
3. En Aris: *Ajustes › Avanzado › Modo VS*, activa *Botón VS en el reproductor*.
4. Abre un vídeo y pulsa **VS**.

## La nota VS

![La nota VS sobre el reproductor](../img/es/vs.webp)

| Qué | Para qué |
|---|---|
| Las dos fichas | Resolución, frecuencia, HDR o SDR, bits, y el pico, el negro y el blanco SDR que declara cada monitor |
| La flecha de la segunda tarjeta | Con tres monitores o más, pasa al siguiente |
| Ver en los dos | Empieza y termina. Arriba dice cuántos milisegundos los separan |
| Imagen sin tocar | Quita el reescalado, los fotogramas añadidos, RTX HDR y los cambios de color. El HDR sale como se masterizó |
| Imágenes de prueba | Cinco, hechas para esto |

Pausa, saltos, velocidad y subtítulos van a la vez en los dos. El sonido sale del
principal. Doble clic en la imagen del segundo: con o sin barra de tareas.

> **«Declarado» no es «medido».** Son los datos que el monitor le da al ordenador, y
> a veces no son ciertos.

## Las imágenes de prueba

| Imagen | Qué mirar |
|---|---|
| Negros | El primer escalón que distingues del negro. Hazlo a oscuras |
| Brillos | Cada parche tiene dentro un cuadrado algo más oscuro. Donde desaparece, el monitor ya no da más |
| Degradados | Que suban sin escalones y que el gris no tire a ningún color |
| Movimiento | Tres velocidades. Sigue las barras con la vista: cuantas menos estelas, mejor |
| SDR | Los diez pasos más oscuros y los diez más claros. Deberían verse los veinte |

Son vídeos 4K de 10 bits: HDR10 todas menos la última. Las de imagen fija están
guardadas sin pérdida, así que un escalón en un degradado es del monitor o de la
conexión, no del archivo. Los valores de cada parche están en
[`tools/patterns.py`](../../tools/patterns.py).

Las imágenes de prueba se ven siempre como son: sin reescalado, sin fotogramas
creados y sin nitidez añadida, aunque los tengas activados.

## Una comparación justa

1. Deja los dos encendidos media hora.
2. Activa **Imagen sin tocar**.
3. Apaga en los monitores el contraste dinámico, el sensor de luz y el ahorro de
   energía.
4. Empieza por Negros y Brillos; después, una escena que conozcas bien.
5. Si grabas, fija a mano la exposición y el balance de blancos de la cámara.

## Lo que no hace

No mide ni calibra, y no sustituye a una sonda. Con tres monitores compara dos:
el de la ventana y otro. Los dos vídeos se siguen a pocos milisegundos, no al
fotograma exacto, así que no sirve para medir retardo.

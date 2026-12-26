# Álbum: fusionar casillas que comparten el lado entero

Bitácora: `docs/decisiones.md`, bloque «2026-12-26 — Álbum: fusionar casillas que comparten el lado entero».

## Qué entra

- «Fusionar con la de la izquierda / derecha / arriba / abajo» del editor del álbum funciona también cuando la vecina está en otra rama del árbol, si las dos casillas comparten el lado entero.
- Se admite un descuadre de hasta el 3 % del lado del bloque (página o pliego): se mueve el corte que hace de borde de la vecina hasta el de la casilla pulsada (que conserva su tamaño) y luego se fusionan.
- El resultado se vuelve a montar como árbol de cortes rectos; si no se puede (molinillo), no se fusiona.
- Foto que se queda, foto desplazada y candado: como en la fusión de siempre.
- El montaje del árbol desde rectángulos (`CollagePrintFit.split`) pasa a un sitio común del álbum y lo usan los dos.

## Qué no entra

- Fusionar entre las dos páginas de un pliego con páginas separadas.
- Pliegos libres.
- El collage (no tiene «Fusionar»).
- Cambios de interfaz: el menú ya pregunta al núcleo.

## Criterios de aceptación

1. Dos columnas, cada una con vacía arriba y foto abajo: la vacía de la derecha se fusiona con la de la izquierda (y al revés) y queda una casilla arriba de todo el ancho con las dos fotos debajo. → test.
2. Con un descuadre del 2 % se iguala y se fusiona; la casilla pulsada conserva su rectángulo. → test.
3. Con un descuadre del 5 % no se fusiona. → test.
4. Si el resultado sería un molinillo, no se fusiona. → test.
5. Dos fotos: la de la vecina queda desplazada; si la vecina tiene candado, no se fusiona. → test.
6. Los tests del núcleo (incluidos los del collage y sus guías) siguen en verde. → `swift test`.
7. La app compila en Debug. → `xcodebuild`.

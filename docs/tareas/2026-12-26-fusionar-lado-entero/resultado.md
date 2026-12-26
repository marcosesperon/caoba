# Resultado: fusionar casillas que comparten el lado entero

## Comprobaciones

- `cd CaobaCore && swift test` → «Executed 201 tests, with 0 failures» y «Test run with 241 tests in 47 suites passed».
- `xcodebuild … -configuration Debug … build` → BUILD SUCCEEDED.
- Test temporal (borrado) sobre una copia del álbum real, pliego 10, con el corte de la columna derecha igualado: fusiona a la izquierda; la casilla nueva queda en (300, 0, 300, 123) y las demás no se mueven. El álbum real no ha cambiado (`cmp` con la copia).

## Criterios

1–5: tests de la sección «Fusionar con una vecina de otra rama» de `AlbumTests.swift`, en verde. 6 y 7: arriba.

## Revisor

Una vuelta: RECHAZADO (leve).
- Una casilla podía quedar en 2 mm. Corregido: no se fusiona si una casilla que cambia baja de 15 mm o de lo que ya medía. Test `testMergingAcrossRefusesShrinkingACellBelowTheMinimum`.
- Se negaban casos válidos con los bordes en cortes de distinta hondura. Corregido con una segunda pasada al igualar. Test `testMergingAcrossAlignsBothEndsOnDifferentCuts`.
- `canMerge` y `cellAction` trataban distinto la falta de `spec`. Ahora los dos usan `spec(ofPiece:)`.
- La bitácora estaba a medias. Completada.

No se ha repetido el revisor, porque el fallo era leve.

## Auditor

CORREGIR ANTES. Lo corregido, con el visto bueno del usuario:
- La fusión se apagaba si había un corte casi alineado en otra zona. Ahora `guillotine` prueba el otro sentido antes de rendirse. Test `testMergingAcrossIgnoresANearlyAlignedCutElsewhere`.
- El orden de las casillas cambiaba al rehacer la rejilla. Ahora se empieza por el sentido de la raíz que ya tenía el bloque. Test `testMergingAcrossKeepsTheOrderOfTheOtherCells`.

Tras corregir: `swift test` → 201 XCTest sin fallos y 241 de Swift Testing en verde; app en Debug BUILD SUCCEEDED.

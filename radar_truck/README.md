# Renault TRM – Camión Radar (Starfall)

## Instalación
1. Subí **esta carpeta `radar_truck/`** (con `mesh/` y `tex/`) a tu repo de GitHub.
2. En `radar_truck.lua` cambiá `BASE_URL` por
   `https://raw.githubusercontent.com/TU_USUARIO/TU_REPO/main/radar_truck/`
3. Copiá `radar_truck.lua` a `garrysmod/data/starfall/` y subilo con el chip.
4. Ponelo en el suelo (o soldalo/parentalo al chasis del camión). El frente del camión es el **+X del chip**.
   Si queda corrido, ajustá `MODEL_OFFSET` / `MODEL_ANGLE_OFFSET`.

## Encendido
- Input `Engine` = 1, **o**
- Input `Seat` (entity) con un conductor sentado, **o**
- Tecla USE (E) sobre el chip (solo el owner).

El motor tarda ~2 s en arrancar y recién ahí el radar empieza a girar (acelera de a poco).
Al apagar, el radar frena por inercia. Sin motor no gira.

## ACF Radar invisible
Spawneá un ACF Radar, soldalo/parentalo cerca del plato y conectá su salida **wirelink** al input `Radar` del chip.
El script lo oculta (`setNoDraw` + alpha 0) y le manda `Active = motor encendido`
(si el input de tu radar se llama distinto, cambiá `RADAR_ACTIVE_PORT`; `nil` = no tocarlo).

## Qué hace
- Radar (plato + mástil + base) gira sobre su eje; ruedas giran según la velocidad del chip/prop padre.
- Sonidos suaves: motor (pitch según arranque/velocidad), engranajes del radar (volumen/pitch según vel. de giro), arranque y apagado.
- Humo leve en los dos escapes, más denso en movimiento.

## Notas
- Escala del modelo: 0.5 (≈ 490 u de largo). Se puede reescalar en `tools/build_assets.py` (`SCALE`) y regenerar.
- Texturas reducidas a 1024 px. Los normal maps están incluidos pero apagados (`USE_NORMALMAPS = false`).
- Si algún sonido no existe en tu juego, el script prueba el siguiente de la lista (`SOUNDS`).
- Regenerar assets: `python3 tools/build_assets.py <carpeta_salida>` (ajustar rutas del OBJ/texturas arriba del script).

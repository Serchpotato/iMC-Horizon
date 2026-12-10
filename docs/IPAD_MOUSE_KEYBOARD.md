# Mouse y teclado para iPad — versión experimental

Versión experimental para iPad con mouse y teclado externos.
Base exacta: `073f7b287d71a9af3e3d3339539a88587c811df2` de Hocine123321/iMC-Horizon.

## Qué implementa

El adaptador entrega entradas reales al mismo camino de eventos winit que usa
Horizon en PC. No simula botones táctiles ni añade un servidor de control.

- Teclas físicas USB HID: letras, números, puntuación, navegación, modificadores
  izquierdo/derecho, teclado numérico y F1–F24. Mantiene pulsación/liberación,
  combinaciones simultáneas y repetición. Conserva los controles configurados en Horizon.
- Caracteres que proporciona UIKit según la distribución del teclado, sin insertar
  dos veces cada pulsación. Conserva el teclado de pantalla para la entrada táctil.
- Mouse por GameController: movimiento relativo para la cámara, botones izquierdo,
  derecho, central y auxiliares, y rueda. En menús utiliza la posición absoluta del
  puntero del sistema por UIHoverGestureRecognizer.
- Preferencia de bloqueo del puntero en juego; liberación al abrir las pantallas
  que ya liberaba Horizon. La decisión final de bloquearla pertenece a iPadOS.
- Libera teclas/botones al salir de la app, cambiar de ventana y desconectar dispositivos.
- Evita recibir el mismo clic como mouse y como toque.
- Habilita el destino iPad además de iPhone.

## Estado comprobado

- `cargo check --lib --target aarch64-apple-ios` del winit modificado: pasó.
  Se comprobó una copia independiente del crate para no compilar todo el motor.
- Prueba de identidad de teclas de juego, navegación y modificadores: pasó
  en un arnés Linux que importa los tipos reales de winit y el mapeo modificado.
- `cargo metadata --locked --no-deps`: pasó, 53 paquetes.
- Ambos archivos YAML modificados: sintaxis válida.
- `git diff --check`: pasó.
- `horizon/tools/check_public_tree.py`: pasó.
- `horizon/tools/check_layers.py`: falla porque `horizon-ios-bridge` no tiene
  una capa asignada en la configuración original; este cambio no añade ese crate.
- Comprobación nativa Objective-C con SDK 26: pasó.
- Compilación y enlace de la app completa con Xcode: pasó.
- Presupuesto de pila de arranque: pasó en ambas compilaciones.
- IPA final generado y descargado desde [GitHub Actions, ejecución 2](https://github.com/Serchpotato/iMC-Horizon/actions/runs/48471891433).
- Integridad ZIP, arquitectura ARM64, destino iPhone/iPad y commit `dedc994`: comprobados.
- **La prueba funcional en un iPad sigue pendiente.**

El IPA final se compiló desde `dedc994e6e71c37e53bf7e40009ac80ce54fc2e7`.
Su SHA-256 es `13b7a10f0c4ee37499f2b7ede35f00494482a005c11d95088a0ff2605741c986`
y mide 49.811.305 bytes. Es un archivo sin firmar.
La documentación posterior no cambia ese binario.

Lo anterior no certifica soporte completo funcionando. Falta comprobar en el
dispositivo el bloqueo de puntero de esta app con ciclo de vida antiguo, los
signos/sensibilidad de cámara y rueda, la escritura y las combinaciones con Shift.
Los acentos mediante teclas muertas y los métodos de composición de texto no se
consideran validados. Los atajos reservados por iPadOS no se pueden garantizar.
No se añaden acciones que el motor original no tenga implementadas.

Para repetir las comprobaciones Rust sin compilar el juego:

```bash
rustup target add aarch64-apple-ios
python3 tools/check_desktop_input.py
```

## Compilar en un Mac

Necesitas Xcode 26 seleccionado, sus herramientas de línea de comandos, Rust,
XcodeGen, Python 3 y Git. Se usa **SDK 26**:
el repositorio documenta un fallo de arranque con su ciclo de vida al usar SDK 27.

En la carpeta del repositorio modificado:

```bash
bash platform/ios/scripts/build-desktop-input-ipa.sh
```

El script comprueba la sintaxis nativa, compila Rust con Cargo.lock, genera el
proyecto Xcode, compila sin firma, comprueba el presupuesto de pila de arranque
y empaqueta `platform/ios/Horizon-keyboard-mouse-unsigned.ipa`.
Después firma e instala el IPA con tu método habitual.

## Compilar con GitHub Actions

1. Haz un fork del repositorio en tu cuenta.
2. Aplica el parche sobre la base exacta y sube los cambios a una rama de tu fork.
3. En tu fork, habilita Actions y abre **iOS app → Run workflow**.
4. Selecciona la rama modificada y deja el simulador desactivado.
5. Si el workflow termina bien, descarga el artefacto **Horizon-unsigned-ipa**.
   Dentro está el IPA sin firmar. Si el artefacto dice **STACK-CHECK-FAILED**, no
   es una compilación validada para instalar: revisa el informe primero.

No se requieren certificados de Apple para este build sin firma. El workflow
original publica releases en pushes a main; ejecutar manualmente una rama solo
produce el artefacto. Los cambios se subieron a la rama `feature/ipad-mouse-keyboard` de
`Serchpotato/iMC-Horizon`; ambas ejecuciones de compilación terminaron bien.

## Prueba en iPad (pendiente)

Usa primero un mundo de prueba y revisa:

| Prueba | Resultado esperado |
| --- | --- |
| WASD y dos teclas a la vez | Movimiento continuo y diagonal; soltar detiene la acción |
| Espacio, Shift, Ctrl | Saltar, agacharse y correr según tus controles |
| Mover el mouse en juego | Cámara continua, también después de llegar a un borde |
| Botones izquierdo/derecho | Mantener para minar/usar; soltar termina la acción |
| Rueda y números 1–9 | Seleccionar la barra rápida con sentido correcto |
| E y clics en inventario | Abrir/cerrar; tomar, colocar, dividir y arrastrar pilas |
| Shift + clic | Transferir pilas según las reglas del inventario |
| Esc, flechas, Tab, Enter | Pausa y navegación por los menús del motor |
| T, chat, Backspace | Escribir una vez por carácter; mantener repite el borrado |
| F3/F5 (o Fn + tecla) | Acción correspondiente si el teclado e iPadOS la entregan |
| Desconectar teclado con W pulsada | El movimiento deja de mantenerse |
| Cambiar de app mientras minas | Al volver no sigue minando por una pulsación atascada |
| Volver al launcher y jugar otra vez | Los eventos llegan a la nueva ventana del juego |
| Controles táctiles y teclado de pantalla | Siguen respondiendo tras usar mouse y teclado |

## Archivos principales

`platform/ios/App/DesktopInputBridge.{h,m}` captura UIKit/GameController.
`horizon/third_party/winit/src/platform_impl/ios/desktop_input.rs` transforma los
eventos y `desktop_keymap.rs` traduce las teclas físicas.
Se actualizan Cargo.toml/Cargo.lock, project.yml y el workflow existente.
El código de juego y sus reglas de inventario/movimiento no se modifican.

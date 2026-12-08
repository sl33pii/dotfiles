# accent-hold: mantener una tecla para elegir acentos en niri

Mantienes pulsada la `n` y aparece un popup con `ñ`. Lo mismo con `a e i o u c s y ? !`
(`?` → `¿`, `!` → `¡`). Las mayúsculas funcionan: `Shift+n` mantenida → `Ñ`.

| Tecla con el popup abierto | Qué hace |
|---|---|
| `1`–`9` | Escribe esa variante |
| `←` `→` / `Tab` | Mueve la selección |
| `Enter` | Escribe la variante seleccionada |
| `Esc` | Escribe la letra normal (`n`) |
| `Backspace` | Cancela sin escribir nada |
| Cualquier otra tecla | Escribe la letra normal y luego esa tecla |

---

## 1. Cómo se me ocurrió

**¿Qué hace KDE?** El "press and hold" de Plasma no es magia de las aplicaciones: es un
**input method** (el mismo tipo de programa que fcitx5 o ibus usan para escribir en chino o
japonés). Por eso solo funciona "en algunas aplicaciones": en las que soportan el protocolo
de entrada de texto de Wayland.

**Opciones que descarté:**

- **Compose key / layout `us(intl)`**: es lo más simple, pero no es "mantener pulsada".
- **Leer `/dev/input` + `uinput` (estilo keyd)**: funciona en todas partes, pero hace falta
  root o el grupo `input`, captura el teclado entero (también las contraseñas) y no hay
  forma limpia de escribir `ñ` en un layout US.
- **fcitx5 / ibus**: no traen esta función y no están instalados.

**Lo que hice:** un input method pequeño en Rust que habla directamente con niri. niri
(vía smithay) soporta los protocolos necesarios, y en tu sistema ya tenía `cargo`,
`libxkbcommon`, `cairo` y `pango`. Antes de escribirlo confirmé en el código de smithay que
niri pasa las teclas al input method **después** de procesar sus atajos (así `Mod+…`
sigue funcionando) y cómo reenvía el teclado virtual.

## 2. Cómo funciona

```
 teclado ─▶ niri ─(atajos de niri primero)─▶ accent-hold ─▶ teclado virtual ─▶ aplicación
                                                 │
                                                 └─ commit_string("ñ") ──────▶ aplicación
```

Usa tres protocolos de Wayland:

1. **`zwp_input_method_v2`**: niri avisa con `activate` cuando enfocas un campo de texto y
   con `deactivate` cuando sales. En ese momento pide/libera el **grab** del teclado
   (`grab_keyboard`), así que solo intercepta teclas mientras escribes en un campo de texto.
2. **`zwp_virtual_keyboard_v1`**: como el grab se "come" todas las teclas, las que no le
   interesan las reenvía al momento a la aplicación por un teclado virtual con el mismo
   keymap.
3. **`zwp_input_popup_surface_v2`**: una superficie que niri coloca junto al cursor de
   texto. Ahí dibuja el popup con cairo + pango.

**La máquina de estados** (`enum Mode` en `src/main.rs`):

- `Idle`: las teclas se reenvían tal cual.
- `Pending`: has pulsado una letra con variantes. **No** se reenvía todavía.
  - Si la sueltas antes de `--delay` ms → se reenvía pulsar+soltar (tecla normal).
  - Si pulsas otra tecla o cambian los modificadores → se reenvía primero la letra
    (para que escribir rápido siga funcionando y no se desordenen las letras).
  - Si pasa el tiempo → `Popup`.
- `Popup`: las teclas eligen la variante; se escribe con `commit_string`.

Detalles que importan:
- `swallowed` guarda las teclas cuya pulsación no se reenvió, para no reenviar tampoco su
  liberación. Cualquier otra liberación se reenvía (así no se quedan teclas "pegadas").
- Con `Ctrl`, `Alt` o `Super` pulsados no se retiene nada, así que los atajos van igual.
- La letra aparece al **soltarla** en vez de al pulsarla. Es inevitable: hasta que la
  sueltas no se sabe si la vas a mantener (macOS y KDE hacen lo mismo).

**Limitaciones:**
- Solo funciona en aplicaciones con text-input-v3: GTK3/4, Qt6, Firefox, foot, etc.
  En apps X11 (xwayland-satellite) y en Electron/Chromium sin
  `--enable-wayland-ime` no hace nada (igual que en KDE).
- No convive con ibus/fcitx5: solo puede haber un input method a la vez. Si arrancas uno,
  accent-hold sale con un mensaje en el log.
- No se puede hacer clic en el popup: se elige con el teclado.

## 3. Archivos

| Qué | Dónde |
|---|---|
| Código fuente | `~/src/accent-hold/src/main.rs` |
| Binario instalado | `~/.local/bin/accent-hold` |
| Autoarranque | `~/.config/niri/src/autostart.sh` (línea `run accent-hold …`) |
| Log | `~/.cache/logs/autostart/accent-hold.log` |

## 4. Cómo modificarlo o ampliarlo

Todo lo configurable está arriba del todo en `src/main.rs`, en la sección `Configuración`.

**Añadir o cambiar variantes**: edita `TABLA`. El orden es el del popup (y el número que
se pulsa). Las mayúsculas se generan solas.
```rust
('e', &["é", "è", "ê", "ë", "€"]),
('-', &["–", "—"]),           // ejemplo: guiones largos
('l', &["ł"]),                // ejemplo: polaco
```

**Cambiar el tiempo de espera**: pasa `--delay 500` en `autostart.sh`
(`run accent-hold accent-hold --delay 500`), o cambia `DELAY_MS`.

**Colores y fuente**: constantes `C_*` (gruvbox, a juego con tu rice) y `FONT_CHAR` /
`FONT_HINT`. El tamaño de las celdas está en `render()` (`cell_w, cell_h, pad, gap`).

**Recompilar e instalar después de cualquier cambio:**
```sh
cd ~/src/accent-hold && cargo build --release \
  && install -m755 target/release/accent-hold ~/.local/bin/ \
  && pkill -x accent-hold; setsid accent-hold >~/.cache/logs/autostart/accent-hold.log 2>&1 &
```

**Desactivarlo:** `pkill -x accent-hold` (y borra la línea de `autostart.sh` si es para siempre).

**Ideas para ampliarlo:**
- *Clic en el popup*: obtener `wl_pointer` del `wl_seat` y escuchar `button` sobre la
  superficie del popup. El índice de la celda es `(x - pad) / (cell_w + gap)`.
- *Leer la tabla de un archivo* (`~/.config/accent-hold.toml`) en vez de compilarla:
  añadir `serde` + `toml` y cargarla en `main()`.
- *Tecla de activación/desactivación*: escuchar una señal (`SIGUSR1`) y, mientras esté
  desactivado, no pedir el grab en `apply_done()`. En niri:
  `Mod+Alt+A { spawn "pkill" "-USR1" "accent-hold"; }`.
- *Excepciones por aplicación*: el protocolo no dice qué app tiene el foco, pero
  `niri msg --json focused-window` sí; se podría consultar al activarse.
- *Servicio systemd* en lugar de `autostart.sh`, para que se reinicie solo si falla:
  un `~/.config/systemd/user/accent-hold.service` con `Restart=on-failure` y
  `WantedBy=graphical-session.target`.

## 5. Si algo va mal

- **No sale nada:** `pgrep -a accent-hold` y mira el log. Comprueba que la app soporte
  IME (prueba en foot o en un campo de texto de Firefox).
- **El teclado hace cosas raras en un campo de texto:** `pkill -x accent-hold` lo
  devuelve todo a la normalidad al instante. Cuéntame qué pasó y en qué app.

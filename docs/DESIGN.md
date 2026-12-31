# VoleyApp Cancha — Design System «Cancha al mediodía»

> Fuente: proyecto Stitch **«VoleyApp — Cancha»** (`stitch.withgoogle.com/projects/13743918789003399036`),
> design system `assets/2824546765260620621`. Implementado en Flutter en `apps/mobile/lib/app/theme.dart`
> y tipografías en `apps/mobile/assets/fonts/`.

## 1. Atmósfera
Sistema móvil atlético-editorial pensado para entrenadoras de pie en una cancha bajo el sol: lienzo de papel
cálido, tarjetas blancas definidas por líneas de 1px en lugar de sombras pesadas, tinta navy y **un único acento
naranja quemado**. Titulares y cifras en tipografía deportiva condensada; cuerpo y etiquetas en sans geométrica
humanista. Redondeos generosos (20–24 px), controles grandes para usar con una mano, superficies planas y táctiles.
Sin neón, sin gradientes morados, sin glassmorphism, sin saturación visual.

## 2. Paleta (roles semánticos)
| Token | Hex | Rol |
|---|---|---|
| `paper` | `#F7F5F0` | Fondo de la app (papel cálido) |
| `canvas` | `#FFFFFF` | Tarjetas, hojas, inputs, barra de navegación |
| `surface` | `#F3EFE7` | Rellenos suaves, tira de segmentos, stat tiles (Sand Tint) |
| `ink` | `#101B2D` | Texto primario, iconos, contornos, jugadora seleccionada (Navy Ink) |
| `inkSoft` | `#5A6B80` | Texto secundario, metadatos (Steel Muted) |
| `hairline` | `#DCE1E8` | Bordes de 1px y divisores |
| `primary` | `#C2410C` | **Único acento**: CTA primaria, pestaña activa, chips seleccionados, cifras clave (pressed `#A8380A`, tint `#FBE7DB`) |
| `navy` | `#12325B` | Tono estructural secundario (bloques hero, avisos informativos; tint `#E8EEF6`) |
| `success` | `#1F7A4D` | Éxito (tint `#E3F1E8`) |
| `warning` | `#8A4B00` | Advertencia (tint `#FFF1DC`) |
| `danger` | `#B3261E` | Error / peligro (tint `#FBE5E3`) |
| `gold` | `#B8860B` | Reconocimientos (tint `#FBF1D3`) |

Reglas: nunca negro puro (`#000`), nunca morado/violeta, nunca significado solo por color (siempre icono o texto).

## 3. Tipografía
- **Display y titulares:** `Barlow Condensed` (600/700/800) — titulares de pantalla, nombres de equipo, cifras grandes.
- **Cuerpo, etiquetas e inputs:** `DM Sans` (400/500/700).
- Escala: Display 46/38 · Headline 32/27 · Title 23/18 · Body 16/15 · Caption 13/12. Cuerpo mínimo 15 px.
- Prohibido: Inter, serif, pesos menores a 400, párrafos en mayúsculas.

## 4. Componentes
- **Botones primarios:** relleno naranja, etiqueta blanca bold, 56 px mínimo, radio 16, sin brillo; al pulsar oscurece y baja 1 px.
- **Botones secundarios:** blancos con contorno navy de 1.5 px, radio 16, 56 px.
- **Chips de estado:** píldora con fondo tintado + texto oscuro del mismo tono + icono opcional.
- **Tarjetas:** superficie blanca, radio 22, borde `hairline` de 1 px, sombra susurro `rgba(16,27,45,0.05)`; stat tiles internas en `surface` con radio 12.
- **Inputs:** etiqueta arriba (sin floating label), 56 px de alto, radio 14, borde 1.5 px, foco naranja de 2 px; error debajo en `danger`.
- **Segmentado:** pista `surface`, segmento activo `ink` con texto blanco, radio 14.
- **Navegación inferior:** barra blanca, 4 destinos (Cancha, Progreso, Cuotas, Avisos), indicador en píldora `primaryTint` e icono/etiqueta del destino activo en naranja.
- **Barra superior:** fondo `paper`, título Barlow condensado y subtítulo-eyebrow pequeño en mayúsculas; acciones de 44 px.
- **Panel de cancha:** tiles blancos de 72 px con contorno navy de 2 px e icono naranja; jugadora seleccionada en bloque `ink` con texto blanco.
- **Hoja de resultado:** bottom sheet blanca con radio superior 28 y drag handle; cada resultado es una fila de 60 px con insignia circular navy (numeral blanco) + etiqueta bold.
- **Gráficas:** barras de una sola serie en naranja sobre `paper`, rejilla `hairline`, etiquetas DM Sans 11; estado vacío con «Sin datos» grande en Barlow + una línea de guía sobre `surface`.

## 5. Layout y movimiento
- Padding horizontal 20 px, ritmo vertical 12–16 px, una columna, acción primaria al alcance del pulgar.
- Acentos asimétricos (sello cuadrado, eyebrow desplazado) para evitar plantillas genéricas; objetivos táctiles ≥ 48 px (56–72 px en cancha).
- Transiciones 180–260 ms ease-out, escala 0.98 al pulsar, hojas deslizantes; sin animaciones perpetuas que distraigan en cancha.

## 6. Anti-patrones
Sin gradientes neón/morados, sin glassmorphism, sin emojis como iconos, sin Inter, sin negro puro, sin serif, sin
tarjetas con sombras fuertes, sin inputs con label flotante, sin objetivos táctiles diminutos, sin navegación inferior
sin etiquetas, sin copy de relleno.

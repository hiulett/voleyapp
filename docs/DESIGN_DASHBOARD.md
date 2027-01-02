# Diseño Dashboard VoleyApp Fase 8

## Visual Theme
- **Paper Canvas** (#F7F5F0) — fondo app, warm neutral daylight paper
- **Pure Surface** (#FFFFFF) — cards, sheets, inputs
- **Signal Burnt Orange** (#C2410C) — accent, CTAs, active states
- **Navy Ink** (#101B2D) — primary text, icons
- **Hairline** (#DCE1E8) — 1px borders
- **Barlow Condensed** — headlines, big numbers
- **DM Sans** — body, labels

---

## PANTALLA 1: Dashboard Inicio

### App Bar
- Paper background (#F7F5F0)
- Barlow Condensed big title "Início"
- Compact subtitle "Academia Delfines"
- Right: Icono campana de avisos con contador (orange bubble si hay)

### Hero Card (Próxima Actividad)
- Gradiente orange/paper
- Título: "Práctica hoy" (o "Partido vs X")
- Subtexto: "17:00-18:30" +地点
- Botón "Iniciar ahora" (orange fill, 56px height)
- Estado badge: "En curso" / "Programada"
- Botón cámara/cronómetro para iniciar

### Acciones Rápidas (3 columnas)
```
┌─────────────┬─────────────┬─────────────┐
│ Nueva       │ Nuevo       │ Biblioteca  │
│ sesión      │ partido     │             │
│ [orange]    │ [outline]   │ [icon+text] │
└─────────────┴─────────────┴─────────────┘
```

### Tarjeta de Hoy
- Título "Hoy"
- Lista de 3 sesiones/partidos:
  - Hora, rival (si es partido), icono tipo, estado
- Botón "Ver agenda" abajo

### Equipos (Carousel Horizontal)
- Cards con logo equipo, nombre, número jugadoras
- Card seleccionada con border orange
- Selección de equipo para ver resumen

### Avisos Recientes
- Lista con iconos (check, alerta, estrella, mensaje)
- Título y subtítulo
- Botón "Ver todos"

### Bottom Navigation (4 pestañas)
- Inicio (active, orange pill bajo icono)
- Agenda (calendar icon)
- Progreso (chart icon)
- Cuotas (money icon)

---

## PANTALLA 2: Agenda

### App Bar
- Paper background
- Big title "Agenda"
- Right: Filter icon (semóvil)

### Seleccionador de vista
- Segmented control: "Semana" / "Mes" / "Proyectos"

### Lista de Actividades
- Grouped by day
- Cada card muestra:
  - Hora inicio, duración
  - Título (Práctica / Partido vs X)
  - Estado badge (Programada / En curso / Finalizada)
  - Botones: Iniciar, Tomar asistencia, Resumen, Editar, Cancelar

### FAB
- FAB orange abajo-derecha: "Nueva sesión" o "Nuevo partido"

---

## PANTALLA 3: Progreso

### App Bar
- Paper background
- Big title "Progreso"

### Header Jugadora
- Avatar circular
- Nombre, número camiseta
- Botón cambiar jugadora (dropdown)

### Stats Cards
- 3 cards:
  - Asistencias (barra %)
  - Intentos del reto (barra + contra)
  - Nivel general (medalla badge)

### Gráficos
- Bar chart mensual: Signal Burnt Orange bars
- Hairline grid lines
- DM Sans 11px labels

---

## PANTALLA 4: Cuotas

### App Bar
- Paper background
- Big title "Cuotas"

### Lista de Cuotas
- Card por cuota:
  - Nombre, fecha límite, monto
  - Estado (Pendiente / Pagada / Parcial)
  - Botón "Pagar" / "Ver detalle"

### Totales
- Título "Total pendiente"
- Cifra grande + badge de moneda

---

## Interacciones
- Press: scale 0.98 buttons
- Transiciones: 180-260ms ease-out
- Sheets: slide up, 28px top radius
- Snackbars: 14px radius

## Anti-patterns (BANNED)
- No neon/purple gradients
- No glassmorphism
- No pure black #000000
- No Inter font
- No drop-shadow-heavy cards

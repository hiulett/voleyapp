# Plan de implementación técnico

## Plataforma para academias de voleibol — Android (Flutter) + backend + PostgreSQL sobre VPS propio

| | |
|---|---|
| **Versión** | 1.0 (propuesta para revisión) |
| **Fecha** | 31 de diciembre de 2026 |
| **Basado en** | Requerimiento "plataforma para academias de voleibol" v1.0 (Isaac) |
| **Estado** | Borrador técnico. Las decisiones que faltan confirmar están en la sección 13 |

---

## 0. Resumen ejecutivo

Se construirá una **app Android en Flutter, offline-first en cancha, con backend propio (monolito modular) y PostgreSQL**, hospedado en el **VPS que ya se paga**, usando software libre y capas gratuitas para todo lo demás.

| Tema | Decisión recomendada |
|---|---|
| App móvil | Flutter estable, Android, español, montos en balboas (B/.) |
| Almacenamiento local | Drift (SQLite) + cifrado SQLCipher; llave en Android Keystore |
| Backend | ASP.NET Core 10 LTS (C#), monolito modular, API REST v1 documentada en OpenAPI 3.1 |
| Base de datos | PostgreSQL 18 (o 17) autohospedado, multi-tenant por columna `academy_id` + Row-Level Security (RLS) |
| Dinero | Libro mayor (ledger) inmutable de doble efecto; los pagos no se borran ni se editan, se reversan |
| Estadísticas | Eventos inmutables por acción; indicadores calculados en el servidor con pruebas contra las fórmulas de la sección 5.3 |
| Offline | Outbox local + sincronización idempotente por mutaciones con UUID generado en el cliente; conflictos guardados y resueltos por el usuario |
| Push / correo | Firebase Cloud Messaging (gratis) / Brevo o Resend (capa gratuita) |
| Respaldos | `pg_dump` + restic cifrado hacia Cloudflare R2 (capa gratuita), con prueba de restauración periódica |
| CI/CD | GitHub Actions (capa gratuita) → imagen Docker en GHCR → despliegue con Coolify (webhook/API) |
| Hospedaje | VPS actual `93.127.132.53` (host `Matrix-Server-01`, Ubuntu 24.04 LTS): **4 vCPU, 8 GB RAM (+4 GB swap), 142 GB de disco con 111 GB libres**; **Coolify 4.7.13 + Traefik 3.6.25** ya instalados; compartido con los proyectos existentes, con presupuesto de ≈ 2 GB de RAM para VoleyApp |
| Costo recurrente incremental | Prácticamente B/. 0–15 al año (dominio opcional) + US$ 25 único de Google Play. El VPS ya pagado cubre el cómputo |
| Duración estimada | 4–5 meses (≈ 20 semanas) con 1 backend + 1 Flutter + apoyo parcial de QA y legal; ≈ 7–8 meses si es un solo desarrollador full-stack |

**Idea central del diseño:** el servidor es la autoridad (permisos, reglas de dinero y de consentimiento se validan allí, no solo en la pantalla); el teléfono permite trabajar sin internet donde el requisito lo exige (asistencia y estadísticas) y resuelve los conflictos de forma explícita.

---

## 1. Supuestos y alcance técnico

1. **Alcance de la v1:** el de la sección 2.1 del requerimiento (varias academias, categorías y equipos, estadísticas, cuotas con propósito, asistencia y calendario, metas e insignias, jugadora de la semana). Fuera: pagos en línea, iOS, cobro a academias, video, peso/composición corporal.
2. **Idioma y moneda:** español (Panamá), `America/Panama` (UTC−5, sin horario de verano), balboa (B/., 1:1 con USD, 2 decimales).
3. **Equipo:** 1 desarrollador backend, 1 desarrollador Flutter, QA parcial, un abogado panameño para textos legales y el dueño de producto para reglas de negocio.
4. **VPS (verificado el 31/12/2026):** `93.127.132.53`, host `Matrix-Server-01`, Ubuntu 24.04 LTS, **4 vCPU, 8 GB de RAM + 4 GB de swap, 142 GB de disco con 111 GB libres**. Ya ejecuta Coolify 4.7.13 con Traefik 3.6.25 y tres aplicaciones en producción (LogySaas/courier-site y FlowCommerce backend y frontend) con MySQL, PostgreSQL y Redis. VoleyApp se despliega como proyecto separado en Coolify con presupuesto de ≈ 2 GB de RAM (detalle en la sección 8.2).
5. **Backend:** se recomienda ASP.NET Core 10 LTS porque es gratuito, consume poca memoria, tiene tipado fuerte, buenas herramientas de concurrencia/transacciones (clave para el dinero y la sincronización) y encaja con la experiencia previa del equipo en .NET. Si el equipo prefiere Node o Python, el diseño no cambia: **NestJS o FastAPI + PostgreSQL** con el mismo contrato OpenAPI y las mismas reglas. Esta es una decisión a confirmar (sección 13).
6. **App móvil:** Android únicamente. `minSdk` igual al mínimo que exija la versión estable de Flutter usada (hoy ≥ 24), `targetSdk` el más reciente que exija Google Play.
7. **Datos de menores:** se aplican minimización de datos, consentimiento versionado, cifrado en tránsito y en reposo, registro de auditoría y control de acceso por recurso desde el primer día. La revisión legal del texto es un entregable previo a publicar.

---

## 2. Principios de arquitectura

1. **El servidor es la autoridad.** Permisos, reglas de dinero, consentimiento, activación de jugadoras y validación de academia se comprueban en el backend y en la base de datos (defensa en profundidad), nunca solo en la interfaz.
2. **Offline-first solo donde el requisito lo pide.** Escritura offline para asistencia y estadísticas (entrenador y asistente). Lectura en caché para el resto. Las operaciones de dinero y permisos son **solo en línea** para evitar conflictos costosos; si no hay conexión, la app lo indica claramente.
3. **Inmutabilidad donde hay dinero o historial.** Las acciones de juego, los asientos del libro mayor, los consentimientos, las insignias ganadas y la auditoría son append-only. Corregir = agregar un registro que referencia al original, nunca borrar.
4. **Aislamiento por academia en profundidad.** `academy_id` en toda tabla de negocio, filtro obligatorio en la capa de datos, RLS en PostgreSQL y pruebas automatizadas de fuga entre academias.
5. **Privacidad de menores por defecto.** Lo que no se necesita no se guarda; los datos médicos viven en tablas restringidas; las fotos y cumpleaños solo se muestran con consentimiento.
6. **Simplicidad operativa.** Un solo VPS (el actual, ya administrado con Coolify), un proyecto de Coolify con pocos contenedores, un pipeline de CI/CD, un esquema de base de datos. Nada de microservicios ni Kubernetes para la v1.
7. **Contrato primero.** La API se define en OpenAPI 3.1; el cliente Flutter se genera o se valida contra ese contrato.

---

## 3. Arquitectura de la solución

```mermaid
flowchart LR
  subgraph Phone["Teléfono Android (Flutter)"]
    UI["Pantallas (Material 3)"] --> STATE["Riverpod"]
    STATE --> REPO["Repositorios"]
    REPO --> LOCAL[("Drift + SQLCipher")]
    REPO --> SYNC["Sync Engine + Outbox"]
  end
  SYNC -- "HTTPS (TLS)" --> TRAEFIK["Traefik (proxy de Coolify + TLS)"]
  TRAEFIK --> API["API ASP.NET Core (monolito modular)"]
  API --> PG[("PostgreSQL 18")]
  API --> FILES[("Archivos privados / MinIO opcional")]
  WORKER["Worker .NET (jobs)"] --> PG
  WORKER --> FCM["FCM (push)"]
  WORKER --> EMAIL["Brevo / Resend (correo)"]
  API --> FCM
  PG -. "respaldo diario (restic, cifrado)" .-> R2[("Cloudflare R2")]
  GH["GitHub Actions"] -. "imagen GHCR + deploy (API de Coolify)" .-> TRAEFIK
```

### 3.1 Componentes

| Componente | Tecnología | Responsabilidad |
|---|---|---|
| App | Flutter + Drift/SQLCipher + Riverpod + go_router | Experiencia de usuario, base local cifrada, outbox y sincronización |
| Proxy y TLS | Traefik 3.6.25 (ya instalado y administrado por Coolify) | Enrutamiento por dominio, HTTPS automático con Let's Encrypt, redirección a HTTPS; las cabeceras de seguridad, el límite de tamaño y el rate limit se configuran como middlewares de Traefik desde Coolify |
| Plataforma de despliegue | Coolify 4.7.13 (ya instalado en el VPS) | Contenedores, variables de entorno, dominios y certificados, despliegues, reinicios y tareas programadas; **no se instala otro proxy ni se toca el Traefik existente** |
| API | ASP.NET Core 10 LTS | Autenticación, autorización, reglas de negocio, endpoints REST y de sincronización |
| Worker | .NET (mismo repositorio, `BackgroundService`) | Recurrencia de calendario, recordatorios, generación de cargos, insignias, exportes, respaldos |
| Base de datos | PostgreSQL 18 | Datos, RLS, integridad, vistas de indicadores, cola de jobs con `FOR UPDATE SKIP LOCKED` |
| Archivos | Volumen local privado (o MinIO) | Fotos autorizadas, comprobantes, exportes; servidos con URL firmada de corta duración |
| Backups | restic + Cloudflare R2 | Copias cifradas fuera del VPS |
| Notificaciones | FCM + Brevo/Resend | Push a la app y correo transaccional (invitaciones, recuperación de contraseña) |
| CI/CD | GitHub Actions + GHCR | Pruebas, compilación, imágenes Docker, despliegue con aprobación manual |

### 3.2 Módulos del backend (monolito modular)

| Módulo | Responsabilidad | Tablas principales |
|---|---|---|
| Identidad y tenancy | Usuarios, sesiones, invitaciones, academias, membresías y roles | `users`, `academies`, `academy_memberships`, `membership_roles`, `invitations`, `refresh_tokens` |
| Personas y estructura | Categorías, equipos, jugadoras, personal asignado, acudientes, datos médicos | `categories`, `teams`, `players`, `player_medical`, `team_players`, `team_staff`, `player_guardians` |
| Consentimiento | Consentimientos versionados, activación de jugadoras, solicitudes de datos | `consents`, `data_subject_requests` |
| Calendario y asistencia | Eventos recurrentes, ocurrencias, sesiones, convocatorias, asistencia, avisos de ausencia | `events`, `event_occurrences`, `sessions`, `session_players`, `attendance`, `absence_notices` |
| Estadísticas | Acciones por fundamento, retos medibles, partidos, RPE, pruebas físicas, indicadores | `action_entries`, `fundamental_scales`, `challenge_definitions`, `physical_test_results`, `effort_entries`, `coach_comments` |
| Progreso | Metas de jugadora (indicador) y **metas de propósito** (recaudación ligada a cuotas, p. ej., «comprar un balón»), insignias, jugadora de la semana | `player_goals`, `purpose_goals`, `purpose_goal_fees`, `badge_definitions`, `player_badges`, `player_of_week` |
| Cuotas y dinero | Cuotas con propósito, participantes, cargos, pagos, libro mayor, entregas, retiros | `fees`, `fee_participants`, `fee_charges`, `payments`, `ledger_entries`, `fee_deliveries`, `fee_withdrawals` |
| Sincronización | Mutaciones idempotentes, cursores por dispositivo, conflictos | `processed_mutations`, `sync_conflicts`, `device_sync_state` |
| Notificaciones | Bandeja interna, tokens de dispositivo, outbox de push/correo | `notifications`, `device_tokens`, `notification_outbox` |
| Reportería | Exportes Excel/PDF, archivos | `export_jobs`, `files` |
| Auditoría | Bitácora append-only, accesos a datos sensibles, accesos de soporte | `audit_log`, `sensitive_access_log`, `support_access_grants` |

**Por qué monolito modular y no microservicios:** un solo equipo, un solo VPS y operaciones de dinero que necesitan transacciones fuertes (cargo + pago + asiento + auditoría en la misma transacción). Los módulos se comunican por interfaces internas y cada uno es dueño de sus tablas; si en el futuro hay que separar algo, ya estará aislado.

### 3.3 Por qué no Supabase/Firebase como base

| Alternativa | Por qué no se elige como base | Cuándo serviría |
|---|---|---|
| Supabase autohospedado | 10+ contenedores y mantenimiento alto para un VPS pequeño | Si se contrata un VPS de 8 GB+ dedicado solo a eso |
| Supabase administrado (capa gratuita) | 500 MB de base, pausa por inactividad, sin respaldos en la capa gratuita; datos de menores en un tercero | Como PostgreSQL administrado de contingencia si el VPS no alcanza |
| Firebase Firestore | Costo variable por lecturas, sin SQL ni transacciones relacionales para el libro mayor | No aplica. De Firebase solo se usa **FCM** (push, gratuito) |
| Backend como servicio (Heroku, Railway, etc.) | Costo mensual innecesario teniendo VPS propio | Si se deja de pagar el VPS |

---

## 4. Base de datos

### 4.1 Motor y configuración

- **PostgreSQL 18** (o 17) en contenedor con versión mayor fijada. Una sola base de datos; esquema `public`; sin extensiones exóticas (`citext`, `pgcrypto`, `pg_trgm` como máximo).
- Zona horaria del servidor en UTC; toda la lógica de fechas de negocio usa `America/Panama`.
- La base **no se expone a internet**: solo la API y el Worker la alcanzan por la red interna de Docker.
- Extensiones: `citext` para correos, `pgcrypto` para `gen_random_uuid()` y cifrado de columnas muy sensibles si se requiere.

### 4.2 Multi-tenancy y Row-Level Security

**Estrategia:** esquema compartido con columna `academy_id uuid not null` en toda tabla de negocio, más RLS como segunda capa.

- El rol de la aplicación (`app_rw`) **no es dueño de las tablas** y es `NOBYPASSRLS`.
- Cada solicitud abre una transacción y ejecuta `SET LOCAL app.academy_id = '<uuid>'`; el valor sale de la membresía verificada del usuario, **nunca** del cuerpo de la solicitud.
- Las políticas RLS comparan `academy_id` contra `current_setting('app.academy_id')`.
- El acceso de soporte del administrador de plataforma requiere una concesión (`support_access_grants`) con motivo, caducidad y registro; la política RLS solo lo permite si existe la concesión activa.
- Las tablas globales (`users`, `academies`) tienen políticas propias.

```sql
CREATE ROLE app_rw NOBYPASSRLS LOGIN PASSWORD '${APP_DB_PASSWORD}';

ALTER TABLE sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE sessions FORCE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON sessions
  USING (academy_id = current_setting('app.academy_id')::uuid)
  WITH CHECK (academy_id = current_setting('app.academy_id')::uuid);
```

> En EF Core, `SET LOCAL` debe ejecutarse dentro de la misma transacción que la consulta. Se implementa con un interceptor de conexión y un middleware que envuelve cada solicitud autenticada en una transacción.

### 4.3 Convenciones

| Tema | Regla |
|---|---|
| Claves primarias | `uuid` **UUIDv7** (ordenable por tiempo). Las entidades creadas offline usan el UUID generado en el cliente |
| Fechas/horas | `timestamptz` en UTC; `date` para fechas de negocio (nacimiento, vencimiento, `paid_on`) |
| Dinero | `numeric(12,2)`; moneda fija `PAB` en una columna `currency` por si se internacionaliza |
| Nombres | `snake_case`, tablas en plural, sin prefijos |
| Borrado | `deleted_at`/`voided_at` para anulaciones; borrado físico solo en datos de retención vencida y ya anonimizados |
| Concurrencia | Columna `version bigint` (incrementada por trigger en cada `UPDATE`) para control optimista; `server_seq` para sync |
| Sincronización | Secuencia global `sync_seq`; cada tabla sincronizable tiene `server_seq bigint` asignado por trigger en `INSERT/UPDATE` |
| Auditoría | Append-only, en la misma transacción del cambio de negocio |
| Semillas | Escalas de calificación por fundamento (`fundamental_scales`), insignias del sistema; el resto lo configura cada academia |

### 4.4 Modelo de datos por módulo

#### Identidad y tenancy

| Tabla | Columnas clave y reglas |
|---|---|
| `users` | `id`, `email citext unique`, `phone`, `full_name`, `password_hash`, `email_verified_at`, `is_active`, `created_at`, `updated_at`. Global (un usuario puede pertenecer a varias academias) |
| `academies` | `id`, `name`, `slug unique`, `status` (`active`, `suspended`), `timezone`, `settings jsonb`, `created_at`, `updated_at` |
| `academy_memberships` | `id`, `academy_id`, `user_id`, `status` (`active`, `suspended`, `revoked`), `created_at`, `updated_at`. Único `(academy_id, user_id)` |
| `membership_roles` | `membership_id`, `role` (`academy_admin`, `coach`, `assistant`, `guardian`, `player`). PK compuesta. Un miembro puede tener varios roles |
| `team_staff` | `id`, `academy_id`, `team_id`, `membership_id`, `staff_role` (`coach`, `assistant`), `assigned_at`, `removed_at`. Define el alcance del entrenador/asistente a sus equipos |
| `player_guardians` | `id`, `academy_id`, `player_id`, `guardian_membership_id`, `relationship`, `is_primary`, `linked_at`, `unlinked_at` |
| `invitations` | `id`, `academy_id`, `email`, `role`, `scope jsonb` (equipos o jugadoras), `token_hash unique`, `expires_at`, `invited_by`, `accepted_at`, `status` |
| `refresh_tokens` | `id`, `user_id`, `device_id`, `token_hash`, `expires_at`, `revoked_at`, `last_used_at`, `created_at`. Rotación con detección de reuso |
| `platform_admins` | `user_id pk`, `created_at`. Rol separado de las membresías de academia |
| `support_access_grants` | `id`, `platform_admin_user_id`, `academy_id`, `reason`, `starts_at`, `expires_at` (máx. 72 h), `revoked_at`, `created_at`. Notifica al administrador de la academia y se audita |

#### Personas, estructura y consentimiento

| Tabla | Columnas clave y reglas |
|---|---|
| `categories` | `id`, `academy_id`, `name`, `sort_order`, `is_active`. Configurables por academia |
| `teams` | `id`, `academy_id`, `category_id`, `name`, `season_label`, `is_active` |
| `players` | `id`, `academy_id`, `user_id` (nullable, único), `full_name`, `birth_date`, `position`, `jersey_number`, `uniform_size`, `emergency_contact_name`, `emergency_contact_phone`, `status` (`pending_consent`, `active`, `inactive`, `withdrawn`), `joined_on`, `withdrawn_on`, `photo_file_id`, `created_at`, `updated_at`, `version`, `server_seq` |
| `player_medical` | `player_id pk`, `allergies`, `injuries`, `updated_by`, `updated_at`, `version`. Tabla separada: solo se consulta con permiso `medical.read` (acudiente vinculado o personal asignado al equipo de la jugadora) y cada lectura se registra en `sensitive_access_log` |
| `team_players` | `id`, `academy_id`, `team_id`, `player_id`, `joined_on`, `left_on`. Único parcial `(player_id) WHERE left_on IS NULL` (una jugadora con un equipo activo por academia; confirmar en sección 13). Al cambiar de equipo se cierra la fila y se crea otra: **el historial se conserva** porque las sesiones y acciones referencian `player_id` y la sesión pertenece al equipo de esa fecha |
| `consents` | `id`, `academy_id`, `player_id`, `guardian_user_id`, `consent_type` (`data_processing`, `photo_publication`, `birthday_visibility`), `policy_version`, `text_hash`, `granted_at`, `revoked_at`, `evidence jsonb` (IP, agente, método). Único parcial activo por `(player_id, consent_type) WHERE revoked_at IS NULL` |
| `data_subject_requests` | `id`, `academy_id`, `player_id`, `requested_by_user_id`, `type` (`access`, `rectification`, `deletion`), `status`, `description`, `resolved_at`, `resolution_notes`. Flujo de derechos del acudiente |
| `files` | `id`, `academy_id`, `owner_type`, `owner_id`, `storage_key`, `mime`, `size_bytes`, `sha256`, `uploaded_by`, `created_at`. Privados; se sirven por URL firmada de corta duración |

#### Calendario y asistencia

| Tabla | Columnas clave y reglas |
|---|---|
| `events` | `id`, `academy_id`, `team_id`, `type` (`practice`, `match`, `event`), `title`, `location`, `starts_at`, `ends_at`, `recurrence_rule` (RRULE), `recurrence_until`, `status`, `created_by`, `version`, `server_seq` |
| `event_occurrences` | `id`, `academy_id`, `event_id`, `originally_starts_at`, `starts_at`, `ends_at`, `location`, `status` (`scheduled`, `changed`, `cancelled`), `change_reason`, `created_at`, `updated_at`, `version`, `server_seq`. Único `(event_id, originally_starts_at)`. El worker expande las repeticiones a 12 semanas vista y las extiende bajo demanda |
| `sessions` | `id`, `academy_id`, `team_id`, `occurrence_id` (nullable, único), `session_type` (`practice_free`, `measurable_challenge`, `match`), `started_at`, `ended_at`, `status` (`open`, `closed`), `closed_at`, `closed_by`, `challenge_definition_id`, `opponent`, `sets jsonb`, `team_score`, `opponent_score`, `notes`, `created_by`, `version`, `server_seq` |
| `session_players` | `session_id`, `player_id`, `called_up bool` (default `true`). Snapshot de convocadas al crear la sesión: es el denominador de asistencia. PK `(session_id, player_id)` |
| `attendance` | `id`, `academy_id`, `session_id`, `player_id`, `status` (`present`, `late`, `absent`, `excused`), `note`, `source` (`staff`, `guardian_notice`), `recorded_by`, `recorded_at`, `updated_at`, `version`, `server_seq`. Único `(session_id, player_id)` |
| `absence_notices` | `id`, `academy_id`, `occurrence_id`, `player_id`, `reason`, `created_by_user_id` (acudiente), `created_at`. Visible para el personal; al crear la sesión de esa ocurrencia, la asistencia se prefija como `excused` |

#### Estadísticas, pruebas físicas y comentarios

| Tabla | Columnas clave y reglas |
|---|---|
| `fundamental_scales` | `fundamental`, `rating smallint`, `code`, `label`. Semilla: saque 0–4; recepción 0–3; ataque 2=punto, 1=sigue, 0=error; colocación 2=asistencia, 1=sigue, 0=falta; bloqueo 2=punto, 1=toque, 0=error; defensa 1=levantada, 0=no levantada |
| `challenge_definitions` | `id`, `academy_id`, `name`, `description`, `fundamental`, `attempts`, `protocol`, `unit`, `is_active`. Reto medible fijo (p. ej., 10 saques a zonas marcadas) |
| `action_entries` | `id uuid pk` (generado por el cliente), `academy_id`, `session_id`, `player_id`, `fundamental`, `rating`, `zone` (nullable), `client_created_at`, `created_by`, `created_at`, `voided_at`, `voided_by`, `void_reason`, `client_mutation_id uuid unique`. FK `(fundamental, rating)` a `fundamental_scales`. **Append-only**: anular es `UPDATE` de `voided_at` únicamente; los indicadores excluyen anuladas |
| `effort_entries` | `session_id`, `player_id`, `effort smallint CHECK (1..10)`, `recorded_by`, `recorded_at`, `updated_at`, `version`. PK `(session_id, player_id)`. RPE después de la práctica |
| `attitude_entries` | `session_id`, `player_id`, `score smallint CHECK (1..5)`, `note`, `rated_by`, `updated_at`, `version`. Insumo para la sugerencia de jugadora de la semana |
| `physical_test_definitions` | `id`, `academy_id`, `name`, `protocol`, `unit`, `frequency_months`, `is_active`. Protocolo escrito obligatorio |
| `physical_test_results` | `id`, `academy_id`, `player_id`, `definition_id`, `value numeric(10,2)`, `unit`, `tested_on date`, `notes`, `recorded_by`, `created_at`, `updated_at`, `version`, `server_seq` |
| `coach_comments` | `id`, `academy_id`, `session_id` (nullable), `player_id`, `author_membership_id`, `body`, `created_at`, `updated_at`, `deleted_at`. Visibilidad fija: jugadora y su acudiente; nunca otras jugadoras |

#### Progreso: metas, insignias y jugadora de la semana

Hay **dos tipos de meta** que conviven en la sección «Metas»:

- **Meta de propósito (recaudación colectiva):** un objetivo que se financia con una o varias cuotas, por ejemplo **«Comprar un balón»** (monto objetivo = precio del balón; se crea junto con las cuotas que lo financian) o un emprendimiento del equipo (viaje, uniformes, torneo). El avance es dinero recaudado ÷ monto objetivo y es visible para todo el equipo sin exponer quién debe.
- **Meta de jugadora (desempeño):** un indicador con valor inicial, valor esperado y fecha límite (sección 8 del requerimiento).

| Tabla | Columnas clave y reglas |
|---|---|
| `purpose_goals` | **Meta de propósito:** `id`, `academy_id`, `team_id` (nullable si es de toda la academia), `name` (p. ej., «Comprar un balón»), `description` (qué se va a comprar o lograr), `target_amount numeric(12,2) > 0`, `due_date`, `status` (`active`, `achieved`, `cancelled`), `achieved_at`, `purchase_entry_id` (asiento `purchase` del libro mayor que cumple la meta), `created_by`, `created_at`, `version`, `server_seq`. El avance se calcula: `recaudado ÷ target_amount`, donde recaudado = pagos activos − reversas − devoluciones de las cuotas vinculadas (las compras no reducen el avance; al alcanzar el 100 % la meta pasa a `achieved` y se habilita «Registrar compra») |
| `purpose_goal_fees` | `purpose_goal_id`, `fee_id` (PK compuesta). **Una meta puede financiarse con varias cuotas y cada cuota pertenece a una sola meta.** El `purpose` de cada cuota describe su parte; la meta es el objetivo visible para jugadoras y acudientes |
| `player_goals` | **Meta de jugadora (desempeño):** `id`, `academy_id`, `player_id`, `metric_code`, `baseline_value`, `target_value`, `direction`, `start_date`, `due_date`, `status` (`active`, `achieved`, `missed`, `cancelled`), `achieved_at`, `notes`, `created_by`, `version`, `server_seq` |
| `badge_definitions` | `id`, `academy_id` (nullable = del sistema), `code`, `name`, `description`, `icon`, `rule_type` (`metric_threshold`, `streak`, `improvement`, `attendance`, `manual`), `rule jsonb`, `is_active` |
| `player_badges` | `id`, `academy_id`, `player_id`, `badge_definition_id`, `awarded_at`, `evidence jsonb`, `reason`, `awarded_by` (nullable = automática). **Append-only**: las insignias ganadas no se borran ni se editan; único `(player_id, badge_definition_id)` salvo insignias repetibles |
| `player_of_week` | `id`, `academy_id`, `team_id`, `week_start date` (lunes), `player_id`, `reason text NOT NULL`, `selected_by_membership_id`, `suggestion_snapshot jsonb`, `created_at`, `published_at`. Único `(team_id, week_start)`. La foto solo se muestra si existe consentimiento `photo_publication` activo |

**Catálogo de métricas (`metric_code`):** `serve_quality`, `serve_aces_pct`, `serve_error_pct`, `reception_avg`, `reception_perfect_pct`, `attack_efficiency`, `defense_effectiveness`, `attendance_pct`, `jump_reach_cm`, `sprint_seconds`, `agility_seconds`, entre otras. Viven en código como una estrategia por métrica (`IMetricCalculator`) con su prueba unitaria; agregar una métrica nueva no toca el esquema.

#### Cuotas y libro mayor

| Tabla | Columnas clave y reglas |
|---|---|
| `fees` | `id`, `academy_id`, `name`, `purpose text NOT NULL` (obligatorio), `amount numeric(12,2) > 0`, `frequency` (`unique`, `per_practice`, `weekly`, `monthly`), `starts_on`, `ends_on`, `goal_amount`, `goal_description` (meta simple de la propia cuota; cuando la cuota financia una **meta de propósito** — p. ej., comprar un balón — la meta vive en `purpose_goals` y se vincula con `purpose_goal_fees`), `rules_text`, `rule_version int`, `delivery_method` (`lottery`, `attendance_paid`, `manual`), `ball_price numeric(12,2)`, `status` (`draft`, `active`, `closed`), `created_by`, `version`, `server_seq` |
| `fee_teams` | `fee_id`, `team_id`. Inscripción masiva por equipo (opcional) |
| `fee_participants` | `id`, `academy_id`, `fee_id`, `player_id`, `joined_on`, `status` (`pending_acceptance`, `active`, `withdrawn`), `start_mode` (`from_join`, `catch_up`), `created_at`, `updated_at`. Único `(fee_id, player_id)`. **No hay cargos ni elegibilidad hasta que el acudiente acepta las reglas** |
| `fee_rule_acceptances` | `id`, `fee_participant_id`, `guardian_user_id`, `rule_version`, `rules_text_hash`, `accepted_at`, `evidence jsonb`. Guarda la versión aceptada; si las reglas cambian, se registra en `fee_events` y se notifica a los acudientes |
| `fee_charges` | `id`, `academy_id`, `fee_id`, `player_id`, `period_key` (`once`, `2026-W01`, `2026-01`, `occ:<occurrence_id>`), `period_start`, `due_date`, `amount`, `created_by`, `created_at`. Único `(fee_id, player_id, period_key)`: hace idempotente la generación de cargos |
| `payments` | `id`, `academy_id`, `fee_id`, `player_id`, `amount > 0`, `paid_on date`, `method` (`cash`, `transfer`, `yappy`, `other`), `reference`, `receipt_file_id`, `registered_by_membership_id`, `notes`, `corrects_payment_id` (nullable), `created_at`, `server_seq`. **Append-only**: no se edita ni se borra |
| `payment_reversals` | `id`, `payment_id UNIQUE`, `reason`, `reversed_by`, `reversed_at`. Corregir un pago = reversar el original + registrar un pago nuevo que lo referencia. El historial queda completo |
| `ledger_entries` | `id bigserial pk`, `academy_id`, `fee_id`, `player_id NULL`, `entry_type`, `amount numeric(12,2)` (efecto sobre la deuda de la jugadora, con signo), `pot_amount numeric(12,2)` (efecto sobre la caja de la cuota, con signo), `occurred_on date`, `charge_id`, `payment_id`, `delivery_id`, `reverses_entry_id`, `memo`, `created_by`, `created_at`. **Append-only por trigger** |
| `fee_deliveries` | `id`, `academy_id`, `fee_id`, `player_id`, `round_no int` (1 = primer balón, 2 = segundo…), `unit_cost numeric(12,2)`, `status` (`planned`, `delivered`, `cancelled`), `delivered_on`, `delivered_by`, `guardian_confirmed_at`, `guardian_confirmed_by`, `notes`, `version`, `server_seq`. Único `(fee_id, player_id, round_no)` |
| `fee_lottery_draws` | `id`, `fee_id`, `round_no`, `method`, `seed`, `algorithm`, `drawn_at`, `drawn_by`, `result jsonb`. Único `(fee_id, round_no)`. Sorteo auditable en el servidor |
| `fee_withdrawals` | `id`, `fee_participant_id`, `withdrawn_on`, `has_received_ball bool`, `decision` (`refund`, `keep_for_team`), `amount`, `difference_shown`, `reason`, `decided_by`, `created_at`. Genera los asientos correspondientes (devolución o ajuste) |
| `fee_events` | `id`, `academy_id`, `fee_id`, `type` (`method_changed`, `rules_changed`, `participant_joined`, `participant_withdrawn`, `delivery_confirmed`, `delivery_cancelled`, …), `payload jsonb`, `actor_user_id`, `created_at`. Alimenta notificaciones a acudientes y auditoría |

**Cómo se aplica cada asiento del libro mayor**

| `entry_type` | `amount` (deuda de la jugadora) | `pot_amount` (caja de la cuota) |
|---|---|---|
| `charge` (cargo) | + monto (debe) | 0 |
| `payment` (pago) | − monto | + monto |
| `exemption` (exoneración) | − monto | 0 |
| `adjustment` (ajuste manual con motivo) | ± monto | 0 |
| `payment_reversal` (reversa de pago) | + monto | − monto |
| `purchase` (compra de balón u otro gasto) | 0 | − monto |
| `delivery_cost` (costo del balón entregado) | 0 | − monto |
| `refund` (devolución a jugadora retirada) | 0 | − monto |
| `transfer_out` / `transfer_in` (dejar para el equipo / reasignación) | 0 | ∓ monto |

- **Saldo de la cuota (caja)** = `SUM(pot_amount)` = pagos − reversas − compras − devoluciones − entregas. Cumple literalmente el criterio de aceptación "saldo = pagos − compras − devoluciones".
- **Saldo de la jugadora (deuda)** = `SUM(amount)` = cargos − pagos − exoneraciones ± ajustes.
- **Estados de un cargo** (vista `v_charge_status`): los pagos y exoneraciones activos se asignan a los cargos por orden de `due_date` (FIFO). Un cargo es `exempted` si lo cubre una exoneración, `paid` si lo cubren pagos, `overdue` si tiene saldo y `due_date < hoy`, `pending` en otro caso. Los estados se derivan, nunca se editan a mano.
- **Integridad:** trigger que prohíbe `UPDATE`/`DELETE` en `ledger_entries`, `payments` (salvo nada: solo inserción), `payment_reversals`, `player_badges` y `audit_log`; trigger diferido que impide que la caja de una cuota quede negativa.

```sql
CREATE FUNCTION forbid_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Tabla append-only: %', TG_TABLE_NAME;
END $$;

CREATE TRIGGER ledger_no_update_delete
  BEFORE UPDATE OR DELETE ON ledger_entries
  FOR EACH ROW EXECUTE FUNCTION forbid_mutation();
```

**Reglas de entrega de balones (servicio `FeeDeliveryService`, dentro de una transacción con `SELECT ... FOR UPDATE` sobre `fees`):**

1. La cuota está `active` y la participante está `active` con reglas aceptadas.
2. La caja de la cuota es **≥ `unit_cost`** del balón. Si no, no se puede entregar; la app muestra el faltante (`unit_cost − saldo`).
3. **Regla de rondas:** nadie recibe el balón de la ronda `r + 1` hasta que todas las participantes activas de la ronda `r` tengan su entrega registrada (o la cuota esté cerrada con una decisión documentada).
4. Elegibilidad según el método: `lottery` usa el resultado del sorteo de la ronda; `attendance_paid` ordena por asistencia y cumplimiento de pago; `manual` exige motivo escrito.
5. Se inserta `fee_deliveries` + asiento `delivery_cost` − el evento `fee_events` + auditoría, y se pide la confirmación del acudiente. Si el precio del balón cambia, la diferencia queda como faltante visible o como saldo de la cuota según la decisión registrada.

**Retiros e ingresos tardíos:** un retiro cierra `fee_participants`, calcula lo aportado vs. el valor del balón si ya lo recibió (se muestra la diferencia) y registra la decisión (`refund` → asiento `refund`; `keep_for_team` → `transfer_in`/ajuste con motivo). Un ingreso tardío con `start_mode = catch_up` genera los cargos de los periodos anteriores con su `period_key` y vencimiento definido; `from_join` solo genera desde la fecha de ingreso.

#### Sincronización, notificaciones, auditoría y archivos

| Tabla | Columnas clave y reglas |
|---|---|
| `processed_mutations` | `mutation_id uuid pk`, `academy_id`, `device_id`, `user_id`, `result`, `processed_at`. Garantiza idempotencia aunque el cliente reenvíe |
| `device_sync_state` | `device_id`, `user_id`, `cursor bigint`, `last_sync_at`. PK `(device_id, user_id)` |
| `sync_conflicts` | `id`, `academy_id`, `entity_type`, `entity_id`, `base_version`, `server_version`, `client_payload jsonb`, `server_payload jsonb`, `client_mutation_id`, `device_id`, `created_by_user_id`, `created_at`, `resolved_at`, `resolution` (`keep_client`, `keep_server`, `merged`), `resolved_payload jsonb`, `resolved_by` |
| `notifications` | `id`, `user_id`, `academy_id`, `type`, `title`, `body`, `data jsonb`, `read_at`, `created_at` |
| `device_tokens` | `id`, `user_id`, `device_id`, `fcm_token unique`, `platform`, `last_seen_at` |
| `notification_outbox` | `id`, `channel` (`push`, `email`), `user_id`, `template`, `payload jsonb`, `status`, `attempts`, `run_after`, `sent_at`, `error`. Se procesa con `FOR UPDATE SKIP LOCKED` y reintentos exponenciales |
| `jobs` | `id`, `type`, `payload jsonb`, `status`, `attempts`, `run_after`, `locked_at`, `completed_at`, `error`. Cola simple para el worker (recurrencia, exportes, insignias) |
| `audit_log` | `id bigserial`, `academy_id NULL`, `actor_user_id`, `actor_membership_id`, `impersonator_user_id NULL`, `action`, `entity_type`, `entity_id`, `before jsonb`, `after jsonb`, `ip inet`, `user_agent`, `occurred_at`. Append-only. Registra cambios de pagos, correcciones de estadísticas, permisos, consentimientos, reglas de cuotas y accesos de soporte |
| `sensitive_access_log` | `id`, `academy_id`, `actor_user_id`, `entity_type`, `entity_id`, `context`, `occurred_at`. Cada lectura de `player_medical` y cada acceso de soporte |
| `export_jobs` | `id`, `academy_id`, `requested_by`, `kind` (`stats_xlsx`, `payments_xlsx`, `session_pdf`, `player_pdf`), `params jsonb`, `status`, `file_id`, `created_at`, `completed_at`, `expires_at` |

### 4.5 Indicadores (fórmulas de la sección 5.3 del requerimiento)

Todos los indicadores se calculan en un solo lugar (`StatsCalculator`) y se devuelven como `numeric` o `null`. **Si el denominador es 0, el resultado es `null` y la app muestra «sin datos», nunca 0.**

| Indicador | Numerador | Denominador | Notas |
|---|---|---|---|
| Calidad de saque | suma de `rating` de saque (0–4) | número de saques | Equivale al promedio de calificación |
| Puntos directos de saque | saques con `rating = 4` | número de saques | × 100 |
| Error de saque | saques con `rating = 0` | número de saques | × 100 |
| Promedio de recepción | suma de `rating` de recepción (0–3) | número de recepciones | |
| Recepción perfecta | recepciones con `rating = 3` | número de recepciones | × 100 |
| Eficiencia de ataque | puntos − errores (incluye bloqueada) | intentos de ataque | Según la fórmula del requerimiento (sin × 100). Confirmar si se muestra en porcentaje |
| Efectividad de defensa | defensas levantadas | intentos de defensa | × 100 |
| Asistencia | sesiones asistidas (`present` + `late`) | sesiones convocadas | Confirmar si las excusas salen del denominador (sección 13) |

- Prácticas (`practice_free`, `measurable_challenge`) y partidos (`match`) se calculan y muestran por separado; los retos medibles solo se comparan con el mismo `challenge_definition_id`.
- Las comparaciones son siempre contra el historial de la misma jugadora.
- Cada respuesta de indicador incluye `attempts` (cantidad de intentos) para que la gráfica lo muestre.
- Los periodos (semana, mes, temporada) se resuelven en `America/Panama` y se agrupan por la fecha de la sesión.

### 4.6 Rendimiento y crecimiento

- Índices base: `(academy_id, player_id, ...)` en tablas de jugadora; `(academy_id, session_id)` en `action_entries`; `(academy_id, fee_id, player_id)` en `ledger_entries`; `(academy_id, server_seq)` en cada tabla sincronizable; únicos parciales para evitar duplicados.
- Con el volumen esperado del piloto (decenas de academias, cientos de jugadoras, decenas de miles de acciones por temporada) no se necesita particionado ni almacenes analíticos. Los indicadores se calculan con SQL agregado sobre índices; si una consulta crece, se añade una tabla de agregados diarios refrescada por el worker.
- `action_entries` es la tabla de mayor crecimiento; se revisa particionado por rango de fechas cuando supere ~10 millones de filas.
- `processed_mutations` se purga a los 90 días.

---

## 5. Backend (API)

### 5.1 Stack y estructura

- **ASP.NET Core 10 LTS**, C# 14, Minimal APIs o controladores por módulo (recomendado: endpoints por módulo con DTOs y validación con FluentValidation).
- **EF Core 10 + Npgsql** para CRUD y migraciones; **Dapper** para consultas de indicadores y libro mayor.
- Un solo repositorio con dos ejecutables: `Api` y `Worker`, compartiendo `Domain`, `Application` e `Infrastructure`.
- **Sin Redis inicialmente:** la caché en memoria por proceso y PostgreSQL para colas (`jobs`, `notification_outbox`) son suficientes. Se añade Redis solo si aparece una necesidad medida.
- Librerías: Serilog (logs JSON), FluentValidation, ClosedXML (Excel), QuestPDF (PDF, revisar licencia comunitaria) o generación de PDF en Flutter, Swashbuckle (OpenAPI). Todas gratuitas o de código abierto.

### 5.2 Autenticación y autorización

- **Registro solo por invitación.** El administrador de academia (o el sistema al inscribir) crea la invitación; el enlace llega por correo con token de un solo uso que expira en 7 días. El invitado define su contraseña.
- **Contraseñas:** hash con Argon2id (o el hasher de ASP.NET Core Identity con PBKDF2 configurado fuerte). Mínimo 10–12 caracteres, bloqueo temporal tras intentos fallidos.
- **Tokens:** JWT de acceso de 15 minutos + refresh token opaco (256 bits, guardado como hash) por dispositivo, con rotación y detección de reuso (si se reusa un refresh revocado, se revoca toda la familia). El refresh se guarda en el almacenamiento seguro del teléfono.
- **Contexto de academia:** el usuario puede pertenecer a varias academias. Cada solicitud indica la academia activa (encabezado `X-Academy-Id`); el servidor verifica la membresía activa y carga los roles y alcances desde la base de datos (caché de 60 s como máximo), no confía en claims estáticos del token.
- **Permisos por rol y alcance.** Cada caso de uso declara el permiso requerido y el alcance se resuelve por recurso:

| Permiso | Admin academia | Entrenador | Asistente | Acudiente | Jugadora | Admin plataforma |
|---|---|---|---|---|---|---|
| Gestionar categorías, equipos, personal, jugadoras | Sí | No | No | No | No | No |
| Ver equipos asignados | Todos | Solo los suyos | Solo los suyos | No | No | No |
| Ver ficha y datos médicos | Sí (su academia) | Solo equipos asignados | Solo equipos asignados | Solo su hija | Solo lo no médico propio | No (salvo concesión de soporte) |
| Crear/cerrar sesiones y anotar asistencia | Sí | Sí (sus equipos) | Sí (sus equipos) | No | No | No |
| Anular acciones de una sesión | Sí | Sí, con auditoría | Solo mientras la sesión está abierta | No | No | No |
| Registrar pagos y corregir | Sí | Sí (cuotas de sus equipos) | **No** | No | No | No |
| Gestionar cuotas, entregas y retiros | Sí | Sí | No | No | No | No |
| Ver pagos y deuda | Todos | Sus equipos | No | Solo los de su hija | No | No |
| Ver avance de meta de la cuota | Sí | Sí | No | Sí (solo total, sin deudas ajenas) | No | No |
| Elegir jugadora de la semana | Sí | Sí | No | No | No | No |
| Exportar | Sí | Sí (sus equipos) | No | No | No | No |
| Crear/suspender academias | No | No | No | No | No | Sí |
| Ver datos de una academia | No | No | No | No | No | Solo con concesión de soporte registrada |

- **Administrador de plataforma:** sus endpoints solo gestionan academias. Para consultar datos de una academia necesita crear una concesión de soporte con motivo y caducidad (≤ 72 h), lo que notifica al administrador de la academia y registra cada lectura en `audit_log` y `sensitive_access_log`.
- **Revocación inmediata:** al suspender una membresía o retirar a una jugadora, se revocan sus refresh tokens y la siguiente solicitud falla aunque el JWT aún no expire por los permisos cargados desde la base.

### 5.3 Sincronización offline

**Alcance:** escritura offline para entrenador y asistente en sesiones, convocatorias, asistencia, acciones, RPE, actitud, comentarios y cierre de sesión. Lectura en caché para el resto. **Pagos, cuotas, entregas, permisos y consentimientos son solo en línea.**

**Modelo de datos local:** la app escribe primero en Drift (fuente de verdad para la interfaz) y registra cada cambio en una tabla `outbox` con `mutation_id` (UUIDv7), entidad, `entity_id`, `base_version`, operación y payload.

**Empuje (`POST /api/v1/sync/push`):**

```json
{
  "deviceId": "018f...",
  "mutations": [
    {
      "mutationId": "018f...",
      "entity": "attendance",
      "entityId": "018f...",
      "op": "upsert",
      "baseVersion": 3,
      "payload": { "sessionId": "018f...", "playerId": "018f...", "status": "present" },
      "clientRecordedAt": "2026-12-31T14:03:11Z"
    },
    {
      "mutationId": "018f...",
      "entity": "action_entry",
      "entityId": "018f...",
      "op": "create",
      "baseVersion": null,
      "payload": { "sessionId": "018f...", "playerId": "018f...", "fundamental": "serve", "rating": 4 },
      "clientRecordedAt": "2026-12-31T14:03:40Z"
    }
  ]
}
```

Respuesta por mutación: `applied`, `duplicate`, `conflict` o `rejected`, con la versión y el registro del servidor. Cada lote se procesa en una transacción; el servidor guarda el `mutation_id` en `processed_mutations` y las entidades usan el UUID del cliente, de modo que **reenviar nunca duplica**.

**Reglas por tipo de entidad:**

| Entidad | Estrategia |
|---|---|
| `action_entry`, `absence_notices` | **Inmutables**: sin conflictos. Se crean con el UUID del cliente; `mutation_id` único evita duplicados. Corregir = anular (`void`) |
| `attendance`, `effort_entries`, `attitude_entries`, `session_players` | Upsert con `baseVersion`. Si `baseVersion` coincide con `version` del servidor → se aplica y sube la versión. Si no coincide → **no se sobrescribe**: se guarda la versión del cliente y la del servidor en `sync_conflicts` y la app pide resolver |
| `sessions` (encabezado, cierre) | Igual que el anterior. Si llega una acción a una sesión ya cerrada, se rechaza con un mensaje claro; el entrenador puede reabrir (auditado) o descartar |
| `sync_conflicts` | `GET /api/v1/sync/conflicts` lista los pendientes; `POST /api/v1/sync/conflicts/{id}/resolve` aplica `keep_client`, `keep_server` o `merged`. Si los cambios del cliente y del servidor son en campos distintos, el servidor fusiona automáticamente; si se solapan, decide la persona. **Ambas versiones quedan conservadas** en la tabla y en la auditoría |

**Tire (`GET /api/v1/sync/pull?cursor=<seq>&limit=500`):** devuelve los cambios de las entidades accesibles al usuario con `server_seq > cursor`, ordenados y con `nextCursor`. Al primer inicio de sesión en un dispositivo se usa `GET /api/v1/sync/bootstrap`, que devuelve una foto del estado actual del alcance del usuario (equipos asignados, jugadoras, definiciones de retos, ocurrencias próximas) más el cursor inicial.

**Cliente:** el outbox se vacía al recuperar conectividad, al volver la app a primer plano y periódicamente con WorkManager (mínimo 15 minutos en Android). Reintentos con espera exponencial; los errores de validación se marcan como fallidos y se muestran para corregir. El orden es: empujar → tirar → resolver conflictos. `recorded_at` del cliente se conserva para ubicar la acción en la sesión correcta; el servidor marca anomalías si la hora del cliente se aleja demasiado de la suya.

### 5.4 Reglas de negocio que viven en el servidor

- **Consentimiento:** una jugadora pasa de `pending_consent` a `active` solo si existe un consentimiento `data_processing` activo del acudiente; el endpoint de activación lo verifica y la base lo refuerza con un trigger. La jugadora no puede ser convocada ni recibir cargos mientras esté `pending_consent`.
- **Cargos de cuotas:** `unique` → un cargo `once`; `weekly`/`monthly` → job diario que crea el cargo del periodo con su `period_key`; `per_practice` → al cerrar la sesión (o al marcar asistencia, según se confirme) se crea el cargo de las jugadoras asistentes con `period_key = occ:<occurrence_id>`. El índice único hace la operación idempotente.
- **Entrega de balones:** sección 4.4, siempre dentro de una transacción con bloqueo de la fila de la cuota y con prueba de concurrencia.
- **Metas de jugadora:** el avance de una meta con `metric_code` se calcula automáticamente con el mismo `MetricCalculator` de los indicadores, comparando el valor actual contra `baseline_value` y `target_value`; si no hay datos, el avance es «sin datos». El job diario marca `achieved`/`missed`.
- **Metas de propósito (recaudación ligada a cuotas):** se crean desde «Metas» o desde la cuota con nombre (p. ej., «Comprar un balón»), descripción de lo que se va a comprar o lograr, monto objetivo, fecha límite opcional, equipo y las cuotas que la financian: en el mismo flujo se pueden **crear las cuotas** (propósito, monto, frecuencia, participantes, reglas — el acudiente las acepta igual que cualquier cuota) o **vincular cuotas existentes**. El avance es `recaudado ÷ target_amount`, con recaudado = pagos activos − reversas − devoluciones de las cuotas vinculadas (no descuenta compras ni muestra deudas individuales). Al llegar al 100 % la meta pasa a `achieved` y se habilita **Registrar compra** (p. ej., el balón): se registra como asiento `purchase` del libro mayor de la cuota por el monto real, quedando el saldo de la cuota = pagos − compras − devoluciones y la compra enlazada a la meta como `purchase_entry_id`. Si el precio real es menor que lo recaudado, la diferencia queda como saldo de la cuota; si es mayor, se muestra el faltante y no se permite la compra hasta completarlo. Los gastos siempre se asocian a una cuota/meta (no hay gastos sueltos). Visible para el personal, las jugadoras y los acudientes del equipo (solo totales).
- **Insignias:** evaluación automática después del cierre de sesión y en el job nocturno según `rule_type`/`rule`; al cumplirse se inserta `player_badges` con evidencia (la regla se evalúa siempre sobre el historial completo; una insignia ganada nunca se revoca).
- **Jugadora de la semana:** máximo una por equipo y semana (índice único). El servidor calcula una sugerencia con mejora personal (delta de indicadores vs. periodo anterior), asistencia y `attitude_entries` promedio, la guarda como `suggestion_snapshot` y el entrenador elige con motivo obligatorio. La publicación es solo para el equipo y respeta el consentimiento de foto.
- **Asistencia:** el acudiente puede crear `absence_notices` para ocurrencias futuras; el personal ve el aviso y la asistencia se prefija como `excused`.

### 5.5 Jobs en segundo plano (Worker)

| Job | Frecuencia | Notas |
|---|---|---|
| Expansión de recurrencia | Diaria y bajo demanda | Genera `event_occurrences` a 12 semanas; respeta `America/Panama` |
| Generación de cargos semanales/mensuales | Diaria | Idempotente por `period_key` |
| Recordatorios | Cada 5 min | Prácticas/partidos 24 h y 2 h antes; cuotas por vencer; usa `notification_outbox` |
| Evaluación de insignias | Tras cierre de sesión y nocturna | Inserta evidencia |
| Sugerencias de jugadora de la semana | Semanal (domingo por la noche) | Snapshot por equipo |
| Exportes | Bajo demanda | `export_jobs` → archivo en `files` |
| Respaldo y verificación | Diaria | `pg_dump` + restic → R2; verificación semanal |
| Retención y anonimización | Mensual | Según política aprobada (sección 7) |
| Limpieza | Diaria | Tokens expirados, `processed_mutations` > 90 días, exportes vencidos |

### 5.6 Notificaciones

| Evento | Destinatario | Canal |
|---|---|---|
| Invitación, recuperación de contraseña | Invitado / usuario | Correo |
| Recordatorio de práctica o partido | Jugadora, acudiente, personal | Push |
| Cambio o cancelación de horario | Personal, jugadoras, acudientes del equipo | Push inmediato |
| Aviso de ausencia del acudiente | Entrenador y asistente del equipo | Push |
| Cuota creada, reglas o método de entrega cambiados | Acudientes de las participantes | Push + en la app |
| Pago registrado o corregido | Acudiente de la jugadora | Push (opcional) |
| Cuota próxima a vencer o atrasada | Solo el acudiente de esa jugadora | Push (nunca se expone a otras familias) |
| Balón listo para entrega / confirmación de entrega | Acudiente | Push |
| Insignia ganada, meta lograda | Jugadora y acudiente | Push |
| Jugadora de la semana publicada | Equipo (respetando foto) | Push + en la app |

No hay chat ni mensajería libre. Los textos nunca incluyen datos de otras jugadoras.

### 5.7 Exportaciones

- **Excel:** ClosedXML (MIT) en el Worker; hojas separadas por jugadora/fundamento, con la fecha de corte y el número de intentos.
- **PDF:** QuestPDF (licencia comunitaria gratuita bajo el umbral de ingresos; verificar condiciones) en el Worker, o el paquete `pdf` de Flutter si se prefiere 100 % gratuito sin condiciones. Los resúmenes de sesión y de jugadora son los primeros casos.
- Todo exporte queda en `audit_log`, se genera en `export_jobs` (asíncrono) y se descarga por URL firmada que expira.

### 5.8 Convenciones de API y pruebas

- Rutas versionadas `/api/v1/...`, errores con `ProblemDetails` (RFC 7807), paginación por cursor en listados grandes, límite de tasa en autenticación e invitaciones, tamaño máximo de solicitud y validación de archivos por tipo y tamaño.
- OpenAPI 3.1 publicado por entorno; el cliente Dart se genera o se valida contra él en CI.
- **Pruebas:** xUnit para dominio (fórmulas, libro mayor, reglas de entrega, metas); pruebas de integración con Testcontainers (PostgreSQL real) para endpoints, RLS, sincronización e idempotencia; pruebas de propiedad para el libro mayor (cualquier secuencia de operaciones mantiene saldo = pagos − compras − devoluciones); pruebas de concurrencia para entregas y pagos; pruebas de aislamiento entre academias que recorren todos los endpoints con identificadores de otra academia.

---

## 6. Frontend Flutter

### 6.1 Stack y paquetes

| Necesidad | Paquete | Licencia |
|---|---|---|
| Estado | `flutter_riverpod` + `riverpod_generator` | MIT |
| Navegación y deep links | `go_router` | BSD-3 |
| HTTP | `dio` (+ `retrofit` o cliente generado desde OpenAPI) | MIT |
| Base local cifrada | `drift` + `sqlcipher_flutter_libs` + `path_provider` | MIT / BSD |
| Secretos y llave de BD | `flutter_secure_storage` (Android Keystore) | BSD-3 |
| Conectividad y fondo | `connectivity_plus`, `workmanager` | BSD-3 / MIT |
| Push | `firebase_messaging`, `firebase_core` | BSD-3 |
| Notificaciones locales | `flutter_local_notifications` | BSD-3 |
| Gráficas | `fl_chart` | MIT |
| PDF | `pdf` + `printing` | Apache-2.0 |
| Modelos e i18n | `freezed`, `json_serializable`, `intl`, `flutter_localizations` | MIT / BSD |
| UUID | `uuid` (v7) | MIT |
| Pruebas | `flutter_test`, `mocktail`, `integration_test` | BSD / MIT |

Se evitan dependencias con licencia comercial (Syncfusion, paquetes con compra obligatoria) y SDK de terceros que rastreen a las usuarias.

### 6.2 Arquitectura de la app

- **Feature-first:** `lib/features/<feature>/{data,domain,presentation}` + `lib/core` (red, base local, sync, auth, notificaciones, tema) + `lib/app` (router, arranque, localización).
- **Riverpod** con providers generados; los repositorios exponen `Stream` desde Drift y `Future` para acciones.
- **go_router** con redirección por estado de sesión y por rol/contexto activo; enlaces profundos para invitaciones y notificaciones.
- **Contexto de roles:** un usuario con varios roles o academias ve un selector ("Entrenadora", "Acudiente"); el inicio y el menú cambian según el contexto activo.
- **Tema:** Material 3 con tema claro de alto contraste como predeterminado (uso bajo el sol).

```
lib/
  app/            # router, theme, l10n, bootstrap
  core/           # api, db (Drift), sync, auth, secure_storage, notifications, result, time
  features/
    auth/  invitations/  academy/  teams/  players/
    calendar/  attendance/  court/  sessions/  stats/
    goals/  badges/  potw/  fees/  notifications/  profile/  exports/
  shared/         # widgets, tokens de diseño, validadores
```

### 6.3 Persistencia local y sincronización

- Drift sobre SQLCipher; la clave se genera en el primer arranque y se guarda en `flutter_secure_storage` (Android Keystore). La base local está excluida del respaldo de Android (`android:allowBackup="false"`, `dataExtractionRules`).
- Tablas locales: espejo de las entidades sincronizables + `outbox` + `sync_state` + tablas de solo lectura en caché (calendario, fichas, cuotas visibles).
- **Flujo de escritura:** la interfaz escribe en Drift y en el outbox en la misma transacción local; la pantalla reacciona al instante; el motor de sync empuja, tira y notifica conflictos. La barra superior indica `Sin conexión · N cambios pendientes` / `Sincronizando…` / `Al día`.
- WorkManager ejecuta tareas periódicas y únicas (con restricción de red) para vaciar el outbox; al abrir la app y al recuperar conexión se dispara además una sincronización inmediata.
- Cerrar sesión borra la base local cifrada; al revocar el acceso de un miembro, la siguiente sincronización devuelve `401/403` y la app limpia los datos locales.

### 6.4 Experiencia en cancha

- **Máximo dos toques después de elegir jugadora:** el panel de anotación muestra los seis fundamentos; toque 1 en el fundamento → toque 2 en el resultado (botones grandes con el texto de la escala). Los fundamentos de dos resultados (defensa) pueden resolverse en un solo toque con "modo rápido" opcional. Elegir jugadora se hace una vez y queda fija para acciones consecutivas; la lista de convocadas se ordena por número y presencia.
- **Deshacer:** cada acción muestra una barra de "Deshacer" durante 6 s y mantiene una pila de las últimas acciones de la sesión; deshacer envía la anulación (no borra la evidencia).
- **Prevención de errores:** confirmación visual + vibración al registrar; bloqueo de doble toque; la sesión cerrada queda bloqueada para anotar.
- **Legibilidad bajo el sol:** fondo claro casi blanco, texto casi negro (contraste ≥ 7:1 en texto principal), colores de estado siempre acompañados de icono y texto, tipografía mínima 16–18 sp, botones de acción de 56–64 dp de alto y separación mínima de 8 dp, soporte de escala de fuente del sistema, orientación horizontal y tabletas para la mesa de anotación.
- **Inicio del día:** próxima práctica/partido, lista de equipos, pendientes de sincronizar, acceso directo a "Tomar asistencia" y "Anotar sesión".

### 6.5 Pantallas por rol (sección 12 del requerimiento)

| Rol | Pantallas principales |
|---|---|
| Administrador de academia | Academias (su academia), categorías, equipos, personas e invitaciones, permisos, consentimientos, solicitudes de datos, auditoría |
| Entrenador y asistente | Inicio del día, calendario, asistencia, anotación en cancha, resumen de sesión, fichas de jugadoras, metas, comentarios, avisos de ausencia |
| Entrenador (además) | Cuotas, pagos y correcciones, **metas de propósito (recaudación y compra)**, entregas de balón, retiros, jugadora de la semana, exportes |
| Jugadora | Mi progreso, calendario, metas e insignias, **metas del equipo (barra de avance colectiva)**, mis cuotas (estado propio) |
| Acudiente | Progreso de su hija, pagos y avance de las metas de propósito (monto recaudado sin deudas ajenas), avisos, autorizaciones (consentimiento, reglas de cuota, confirmación de entrega, fotos), aviso de ausencia |

### 6.6 Gráficas y estados vacíos

- `fl_chart` para líneas y barras por fundamento, semana, mes y temporada; pestañas separadas "Prácticas" y "Partidos"; comparación solo contra el historial de la misma jugadora.
- Cada punto o barra muestra la cantidad de intentos (`n = 12`) en el tooltip y en la etiqueta; cuando no hay intentos se muestra la ilustración y el texto **«Sin datos»**, nunca un cero.
- Los retos medibles muestran la comparación entre fechas del mismo reto.
- Los comentarios del entrenador aparecen en la ficha de la jugadora, visibles solo para ella y su acudiente.

### 6.7 Seguridad en el dispositivo

- SQLCipher + Keystore; sin respaldo de la base local; capturas de pantalla bloqueadas (`FLAG_SECURE`) en pantallas con datos médicos y exportes.
- Tráfico solo HTTPS (`usesCleartextTraffic=false`); registros sin datos personales; sin SDK de analítica ni publicidad.
- Compilación release con R8 y ofuscación (`--obfuscate --split-debug-info`); Play Integrity API (gratuita) opcional para detectar builds alteradas.
- Bloqueo opcional con biometría/PIN al abrir la app (recomendado para dispositivos compartidos).

### 6.8 Localización, moneda y fechas

- Textos en español en ARB (`flutter_localizations` + `intl`); fechas y horas en `America/Panama`; almacenamiento en UTC.
- Montos con `NumberFormat.currency(locale: 'es-PA', symbol: 'B/.')`, dos decimales.

### 6.9 Pruebas y publicación

- Unitarias y de widget por feature; integración en emulador/dispositivo para los flujos críticos (login por invitación, asistencia offline → sync, anotación en cancha con dos toques, resolver conflicto, registrar pago y entrega).
- Prueba de campo con el equipo piloto: uso real a pleno sol, con una mano, con prisa entre ejercicios.
- **Google Play:** cuenta de desarrollador de **organización** (evita el requisito de 12 probadores durante 14 días que aplica a cuentas personales nuevas), registro único de US$ 25; pista interna → prueba cerrada con la academia piloto → producción. Declaración de seguridad de datos, política de privacidad publicada y cuestionario de contenido completados antes de producción.

---

## 7. Seguridad, privacidad y cumplimiento (menores)

| Control | Implementación |
|---|---|
| Consentimiento antes de activar | `consents` versionado (texto y hash), registro de fecha/evidencia; activación bloqueada sin consentimiento en servicio y en base |
| Textos legales | Consentimiento y política de privacidad redactados y revisados por abogado panameño (Ley 81 de 2019 y Decreto Ejecutivo 285 de 2021) antes del piloto |
| Aislamiento de datos por academia | `academy_id` + RLS + autorización por recurso + pruebas automatizadas de fuga entre academias |
| Datos médicos (alergias, lesiones) | Tabla separada `player_medical`, permiso `medical.read` limitado a acudiente y personal asignado al equipo, registro de cada lectura |
| Privacidad del acudiente | Los endpoints de cuotas para acudientes devuelven solo los pagos de su hija y el avance total de la meta; nunca deudas ni nombres de otras familias |
| Sin publicidad, chat ni perfiles públicos | No se integran SDK de anuncios ni mensajería libre; la jugadora de la semana se publica solo en su equipo |
| Cifrado en tránsito | TLS 1.2+ con Traefik (Coolify) y Let's Encrypt; sin tráfico HTTP |
| Cifrado en reposo | Disco del VPS cifrado si el proveedor lo permite; columnas sensibles con `pgcrypto` cuando aplique; respaldos cifrados con restic; base local con SQLCipher |
| Registro de auditoría | `audit_log` append-only en la misma transacción de pagos, correcciones de estadísticas, permisos, consentimientos y reglas de cuotas; `sensitive_access_log` para datos médicos y soporte |
| Derechos del acudiente (ver, corregir, eliminar) | Flujo `data_subject_requests` desde la app + correo; respuesta registrada; la eliminación anonimiza datos personales y conserva únicamente los asientos contables sin PII |
| Retención | Política configurable por academia; propuesta por defecto: datos activos mientras dure la relación, anonimización a los 12 meses de retiro (validar con abogado) |
| Soporte de plataforma | Concesión con motivo, caducidad ≤ 72 h, notificación a la academia y registro de cada acceso |
| Secretos | Variables de entorno en el VPS con permisos restringidos; secretos de CI en GitHub; archivos de ejemplo solo con placeholders `${VAR}` |
| Revisión de Google Play | Políticas para apps usadas por menores, declaración de seguridad de datos, política de privacidad y eliminación de cuenta dentro y fuera de la app |

**Flujo de activación de una jugadora:** el personal registra a la jugadora (`pending_consent`) y el correo del acudiente → el acudiente recibe invitación → crea su cuenta y acepta privacidad → registra el consentimiento `data_processing` (obligatorio) y opcionalmente `photo_publication` y `birthday_visibility` → la jugadora pasa a `active` y se puede invitar/crear su cuenta (aprobada por el acudiente) → se le asigna equipo → queda habilitada para convocatorias y cargos. La revocación de un consentimiento opcional (foto, cumpleaños) se atiende de inmediato.

---

## 8. Infraestructura en el VPS y DevOps

### 8.1 Qué va en el VPS y qué no

| En el VPS (compartido con los proyectos actuales) | Fuera del VPS (capa gratuita) |
|---|---|
| Proyecto `VoleyApp` en Coolify: API, Worker, `postgres-voley`, archivos privados, respaldos locales y ejecutor restic (contenedor o tarea programada) | Correo transaccional (Brevo/Resend), push (FCM), respaldos fuera del sitio (Cloudflare R2), CI/CD (GitHub Actions), registro de imágenes (GHCR) |

El correo y el push salen del VPS porque la entregabilidad y la recepción en segundo plano son más confiables en servicios especializados y su capa gratuita es suficiente.

**Lo que ya existe en el VPS y se reutiliza sin reinstalar:** Coolify 4.7.13, Traefik 3.6.25 (proxy, TLS y certificados) y Docker 29.9.3. **Lo que existe y no se toca:** los proyectos FlowCommerce (backend + frontend), LogySaas/courier-site y sus bases MySQL, PostgreSQL y Redis; VoleyApp no usa esas bases.

### 8.2 Topología y dimensionamiento

**Inventario real del VPS `93.127.132.53` (host `Matrix-Server-01`, verificado el 31/12/2026):**

| Recurso | Valor |
|---|---|
| Sistema | Ubuntu 24.04 LTS |
| CPU | 4 vCPU (Intel Xeon Haswell, KVM) |
| RAM | 8 GB (≈ 7,75 GiB) + 4 GB de swap (prácticamente sin uso) |
| Disco | ≈ 142 GB totales, 25 GB usados, **≈ 111 GB libres (18 % en uso)** |
| Memoria disponible en la medición (14:00 Panamá, fuera de horario pico) | ≈ 5,4 GB (`MemAvailable`) |
| Carga en la medición | 1,79 / 0,78 / 0,56 (1 / 5 / 15 min) con los proyectos actuales |
| Docker / Coolify / Traefik | Docker 29.9.3 / Coolify 4.7.13 / Traefik 3.6.25 |

Con 111 GB de disco libre y ≈ 5,4 GB de RAM disponible, el VPS **alcanza para el piloto y varias academias** compartiendo con los proyectos existentes, siempre que VoleyApp se despliegue con un presupuesto de recursos acotado:

| Recurso de VoleyApp (proyecto `VoleyApp` en Coolify) | Límite recomendado | Uso esperado en piloto |
|---|---|---|
| `api` (1 réplica) | 512 MB RAM, 0,5 CPU | 200–350 MB |
| `worker` (1 réplica) | 384 MB RAM, 0,25 CPU | 100–200 MB |
| `postgres-voley` | 1 GB RAM (`shared_buffers = 256MB`, `max_connections = 50`, `work_mem = 8MB`), 0,5 CPU | 300–600 MB |
| Volumen de archivos y respaldos locales | 10 GB (crece con fotos y exportes) | < 2 GB en piloto |
| **Total presupuestado** | **≈ 2 GB de RAM y 1,25 CPU** de los ≈ 5,4 GB disponibles | ≈ 0,6–1,2 GB |

- Topología: `api` y `worker` como aplicaciones Docker desde GHCR (misma imagen, distinto comando), `postgres-voley` como base del proyecto en Coolify, respaldo como tarea programada. Sin Caddy y sin Uptime Kuma obligatorio: el estado se monitorea con **Sentinel** (métricas de CPU/RAM/disco que Coolify ya trae y están apagadas) más los endpoints `/health`.
- **No se comparte** la instancia `postgresql-database-zj3fefchky6y4289cfyig0gl` existente: `postgres-voley` es una base separada (datos de menores, RLS y respaldos propios).
- Las prácticas suelen ser en la tarde-noche, cuando los otros proyectos también pueden tener tráfico: los despliegues y migraciones de VoleyApp se programan fuera de ese horario y los respaldos a las 02:00 (America/Panama).
- **Señales para escalar:** si `MemAvailable` baja de ≈ 1,5 GB de forma sostenida o el load promedio supera 4 con frecuencia → (1) mover `postgres-voley` a un servicio administrado o a un VPS aparte; (2) al superar ~5.000 jugadoras activas o varias academias concurrentes, pasar VoleyApp a un VPS propio de 2 vCPU / 4 GB (del orden de US$ 6–12/mes). El diseño en contenedores lo permite sin cambios de código.

### 8.3 Endurecimiento del VPS

- Ubuntu 24.04 LTS (o Debian 12/13), actualizaciones de seguridad automáticas (`unattended-upgrades`).
- El VPS ya está endurecido: usuario `administrator` (no root), acceso solo por llave SSH, UFW activo (22/80/443 y 7880–7881) y Fail2ban. **Recomendación:** activar en Coolify las actualizaciones de seguridad automáticas (hoy están desactivadas), activar Sentinel (métricas de CPU/RAM/disco que Coolify ya trae y hoy están apagadas) y revisar la limpieza automática de Docker (diaria, umbral 80 %) para que no elimine imágenes de un rollback. No exponer la API de Coolify ni el panel a internet sin protección.
- **Fail2ban:** durante la inspección, tres intentos SSH fallidos bloquearon la IP de origen más de 15 minutos. Antes de automatizar accesos o despliegues, agregar la IP fija de la oficina (o el rango VPN) a `ignoreip` en la jaula `sshd`, o usar una VPN/allowlist para administrar; documentar cómo desbloquear (`fail2ban-client set sshd unbanip <ip>`) en el runbook.
- Copias de `.env` y secretos fuera del repositorio; rotación documentada de credenciales de base, SMTP y R2. Las contraseñas de los servicios se generan en Coolify y no se comparten con los proyectos existentes.

### 8.4 Ambientes, CI/CD y despliegue

- **Repositorio:** `apps/mobile` (Flutter), `apps/api` (solución .NET con `Api` y `Worker`), `infra/` (Dockerfiles, scripts de respaldo y despliegue), `docs/` (este plan, ADRs, runbooks).
- **Ambientes:** local (Docker Compose con PostgreSQL en la máquina de desarrollo), CI (contenedor de PostgreSQL), producción (proyecto `VoleyApp` dentro del Coolify del VPS). Staging: un segundo entorno de Coolify en el mismo VPS (o local); las pruebas de restauración se hacen en un contenedor temporal.
- **Recursos en Coolify (proyecto `VoleyApp`, separado de FlowCommerce y LogySaas):** `api` y `worker` como aplicaciones Docker desde GHCR (misma imagen, distinto comando), `postgres-voley` como base de datos PostgreSQL propia del proyecto (nunca la base de otro proyecto), `migrator` como aplicación de un solo uso. Los archivos subidos van a un volumen persistente de la API. El Worker no necesita base propia ni dominio público.
- **Aislamiento de recursos:** cada contenedor con límites de memoria y CPU para que VoleyApp no compita con las aplicaciones que ya están en producción; `postgres-voley` con usuario y volumen propios; ningún puerto publicado salvo el dominio de la API a través de Traefik. No se instala Caddy ni otro proxy: Traefik y los certificados ya funcionan en el VPS.
- **Pipeline de backend:** `dotnet format`/analizadores → pruebas unitarias e integración → construcción de la imagen → push a GHCR con etiqueta `vX.Y.Z` y SHA → tras aprobación manual del environment, llamada a la API de Coolify (`POST /api/v1/applications/{uuid}/deploy`) para desplegar la nueva etiqueta.
- **Pipeline de Flutter:** `flutter analyze` → tests → `appbundle` firmado (keystore en secretos de GitHub) → artefacto; despliegue a la pista interna de Play con acción manual.
- **Migraciones:** se ejecutan antes de arrancar la nueva versión (aplicación `migrator` de un solo uso en Coolify) con advisory lock; patrón expandir/contraer para que la versión anterior siga funcionando durante el despliegue.
- **Despliegue y reversa:** Coolify conserva el historial de imágenes; si `/health/ready` falla tras el despliegue, se redespliega la etiqueta anterior desde Coolify o se revierte el commit. Rollback de base de datos solo con migraciones compatibles hacia atrás o restaurando el respaldo previo si es imprescindible.

### 8.5 Respaldos y recuperación

- **Base de datos:** `pg_dump -Fc` diario a las 02:00 (America/Panama) con retención local de 7 días; opcionalmente archivado de WAL (`archive_timeout = 15min`) para recuperación a un punto en el tiempo (RPO ≤ 15 min). Puede hacerse con el respaldo programado a S3 de Coolify (compatible con R2) sobre `postgres-voley` o con un contenedor `restic` propio; debe quedar configurado para VoleyApp aunque otros proyectos del VPS no tengan respaldos.
- **Archivos y configuración:** restic cifrado con contraseña guardada fuera del VPS (gestor de contraseñas del equipo).
- **Destino externo:** bucket privado de Cloudflare R2 (capa gratuita de 10 GB, sin costo de salida), credenciales con permiso solo sobre ese bucket, idealmente con bloqueo de objetos para evitar borrado.
- **Retención:** 7 diarios, 4 semanales y 6 mensuales.
- **Prueba de restauración:** mensual, automatizable: restaurar el último respaldo en un contenedor temporal, ejecutar consultas de verificación (conteos, último pago, última sesión) y registrar el resultado. Sin prueba de restauración, el respaldo no cuenta.
- **Objetivos:** RPO 24 h (15 min con WAL), RTO ≤ 2 h documentado en un runbook paso a paso.

### 8.6 Observabilidad

- Logs JSON de Serilog con ID de correlación y rotación de Docker; endpoint `/health/live` y `/health/ready` (base de datos y almacenamiento).
- Sentinel de Coolify (activar) para CPU, RAM y disco del VPS y de los contenedores; Uptime Kuma autohospedado o un monitor externo gratuito con alertas por correo/Telegram ante caída del sitio o del health check; verificación del resultado del respaldo diario.
- Alertas por umbral desde el Worker (errores de jobs, outbox atascado, respaldo fallido). GlitchTip/Sentry autohospedado no se incluye en la v1 (consume demasiada memoria para el VPS); si se usa un servicio externo de errores, debe filtrar datos personales.

### 8.7 Cuándo salir del VPS único

- Cuando se superen ~5.000 jugadoras activas o el uso concurrente en horario de prácticas sature CPU.
- Primer paso: separar PostgreSQL a un servicio administrado con respaldo automático (o a un VPS propio) y mover archivos a almacenamiento de objetos; después, una segunda instancia de API detrás de Traefik. El diseño (contenedores, sin estado en la API) lo permite sin rediseño.

---

## 9. Costos

| Componente | Plan | Costo | Notas |
|---|---|---|---|
| VPS | Actual `93.127.132.53` (4 vCPU, 8 GB RAM, 111 GB libres) | **Ya pagado** (costo incremental B/. 0) | Compartido con FlowCommerce y LogySaas; VoleyApp con presupuesto de ≈ 2 GB de RAM y 1,25 CPU |
| Dominio | `.com` / `.pa` | Opcional: ≈ US$ 10–15/año | Necesario para TLS cómodo y enlaces de invitación; DNS gratis en Cloudflare |
| Certificados TLS | Let's Encrypt vía Traefik (Coolify, ya instalado) | B/. 0 | Renovación automática; sin costo ni configuración nueva |
| Google Play Console | Cuenta de organización | US$ 25 único | Obligatorio para publicar |
| FCM (push) | Capa gratuita | B/. 0 | Sin costo por notificación |
| Correo transaccional | Brevo (≈ 300/día) o Resend (capa gratuita mensual) | B/. 0 | Verificar cuotas vigentes; suficiente para invitaciones y recuperaciones |
| Respaldo externo | Cloudflare R2 (10 GB gratis, sin costo de salida) | B/. 0 | Para el piloto sobra; luego unos centavos por GB |
| CI/CD | GitHub Actions + GHCR | B/. 0 | 2.000 minutos/mes en repositorio privado; gratis en público |
| Monitoreo | Sentinel de Coolify (ya incluido; activar) + Uptime Kuma opcional en un monitor externo gratuito | B/. 0 | Sentinel no consume un contenedor adicional en el VPS |
| Librerías | .NET, Flutter, PostgreSQL, Drift, fl_chart, ClosedXML… | B/. 0 | Código abierto; revisar licencia de QuestPDF o usar `pdf` de Flutter |
| **Total recurrente** | | **≈ B/. 0–15/año** + VPS ya pagado | Más US$ 25 únicos de Play |

**Advertencias sobre capas gratuitas:** pueden cambiar de condiciones o pausar proyectos inactivos; por eso el núcleo (datos, API, respaldos) vive en el VPS y solo se delegan correo, push, CI y copia externa. Verificar las cuotas vigentes al contratar.

---

## 10. Plan de ejecución

### 10.1 Fases (equipo de 1 backend + 1 Flutter, QA parcial)

| Fase | Duración | Alcance | Criterios de salida |
|---|---|---|---|
| **0. Fundaciones** | 1 semana | Repo, CI, proyecto `VoleyApp` en Coolify (API, Worker, `postgres-voley`), límites de recursos, TLS por dominio en Traefik, PostgreSQL con RLS base, esqueleto API + Worker + Flutter, respaldo a R2 con restauración probada, OpenAPI inicial | Despliegue automático a producción de un "hola mundo" autenticado; restauración de respaldo verificada |
| **1. Base** | 4 semanas | Academias, invitaciones, login, roles y permisos, categorías, equipos, jugadoras, fichas, vínculo acudiente-jugadora, datos médicos restringidos, consentimiento versionado y activación, auditoría, solicitudes de datos | Criterios: aislamiento entre academias probado; jugadora no se activa sin consentimiento; matriz de permisos cubierta con pruebas |
| **2. Cancha** | 5 semanas | Calendario con recurrencia, sesiones, convocatorias, asistencia offline, panel de anotación (≤ 2 toques, deshacer), motor de sincronización con idempotencia y conflictos, resumen de sesión, indicadores con pruebas, RPE, pruebas físicas | Práctica completa anotada sin internet y sincronizada sin pérdidas ni duplicados; fórmulas coinciden con los casos de prueba; conflicto entre dos personas se resuelve conservando ambas versiones |
| **3. Progreso** | 3 semanas | Gráficas con intentos y «sin datos», metas de jugadora con avance automático, **metas de propósito ligadas a cuotas (p. ej., «Comprar un balón»; se crean con sus cuotas o vinculando cuotas existentes)**, insignias, jugadora de la semana con sugerencias y publicación por equipo, notificaciones y recordatorios | Metas de jugadora e insignias se calculan solas; una meta de propósito muestra recaudado ÷ monto objetivo y se crea junto con su(s) cuota(s); sugerencia de jugadora de la semana reproducible; recordatorios llegan |
| **4. Cuotas** | 5 semanas | Cuotas con propósito y reglas aceptadas (vinculadas a su meta de propósito), cargos por frecuencia, pagos y correcciones, estados derivados, libro mayor, **registro de compra que cumple la meta** (asiento `purchase`), privacidad del acudiente, entregas de balón con invariantes y rondas, sorteo auditable, retiros e ingresos tardíos, exportes Excel/PDF | Saldo = pagos − compras − devoluciones en pruebas de propiedad; el avance de la meta = pagos netos ÷ objetivo y la compra solo se habilita al 100 % (o faltante visible); no se entrega balón sin fondos (también con concurrencia); asistente no puede registrar ni modificar pagos; acudiente no ve deudas ajenas |
| **5. Piloto y endurecimiento** | 4 semanas | Un equipo real durante un mes; correcciones; revisión legal de textos; política de privacidad; formularios de Google Play; prueba de carga básica; revisión de seguridad; publicación interna → cerrada → producción | Criterios de aceptación de la sección 13 verificados con evidencia; equipo piloto usando la app en cada práctica; respaldo restaurado en el ensayo general |

**Total:** ≈ 22 semanas (≈ 5 meses) con dos desarrolladores. Con un solo desarrollador full-stack, ≈ 32–36 semanas. El piloto (fase 5) puede solaparse parcialmente con el final de la fase 4 si el equipo piloto ya usa fases 1–3.

### 10.2 Hitos de demostración

| Semana | Demostración |
|---|---|
| 1 | Despliegue continuo funcionando, app conectada al API de pruebas |
| 5 | Invitación → consentimiento → jugadora activa → equipo armado |
| 10 | Práctica anotada en cancha sin internet y sincronizada en dos dispositivos con conflicto resuelto |
| 13 | Progreso de una jugadora con gráficas, meta e insignia; jugadora de la semana publicada |
| 18 | Cuota completa: pagos, corrección, sorteo, entrega de balón, retiro, exporte |
| 22 | Piloto en producción con el primer equipo real |

### 10.3 Definición de terminado (por historia)

- Código revisado por otra persona y con pruebas automatizadas del comportamiento de negocio.
- Permisos verificados en el servidor y en RLS; sin datos de otras academias en la respuesta.
- Si toca dinero: asientos del libro mayor y auditoría en la misma transacción, con prueba de propiedad o de concurrencia.
- Si toca la interfaz: probada en dispositivo real, con texto en español, montos en B/. y contraste revisado.
- Contrato OpenAPI actualizado y cliente al día.

---

## 11. Estrategia de pruebas y criterios de aceptación

| Criterio de aceptación (requerimiento §13) | Cómo se verifica |
|---|---|
| Un usuario de una academia no puede acceder a datos de otra por ningún medio | Suite de aislamiento multi-tenant: para cada endpoint, con token de la academia A e identificadores de la academia B, la respuesta es 404/403; pruebas directas de RLS con `app_rw`; revisión manual de consultas |
| Una jugadora no se activa sin consentimiento registrado | Prueba de servicio + prueba de base (trigger); intento directo de activación sin consentimiento falla; prueba E2E del flujo de invitación del acudiente |
| Un acudiente no puede ver datos ni deudas de otras jugadoras | Pruebas de autorización por recurso en pagos, cuotas, progreso, comentarios, asistencia y listados; revisión de respuestas para acudientes; RLS |
| Una práctica completa se puede anotar sin internet y sincroniza sin pérdidas ni duplicados | Prueba de integración de la app en modo avión + pruebas del servidor que reenvían la misma mutación (duplicado), llegan en orden distinto y se cortan a mitad del lote |
| Los indicadores coinciden con las fórmulas de la sección 5.3 | Pruebas unitarias con tabla de casos por indicador y fundamento, incluidos 0 intentos → `null` ("sin datos") y filtros práctica/partido |
| El saldo de cada cuota es igual a pagos menos compras y devoluciones | Pruebas de propiedad sobre secuencias aleatorias de cargos, pagos, reversas, compras, entregas, devoluciones y traspasos; consulta de verificación contra `ledger_entries` |
| No se puede entregar un balón sin fondos suficientes | Prueba de servicio y prueba de concurrencia (dos entregas simultáneas sobre la misma cuota); prueba de la regla de rondas (nadie recibe el segundo antes de que todas tengan el primero) |
| El asistente no puede registrar ni modificar pagos | Matriz de permisos automatizada por rol en todos los endpoints de pagos, correcciones, cuotas y entregas |

Pruebas adicionales: auditoría (cada cambio sensible deja registro), respaldo/restauración, rendimiento básico con k6 (una academia con 40 jugadoras y 500 acciones anotadas por sesión), revisión de seguridad de la app (almacenamiento local, tráfico, logs) y prueba de campo bajo el sol.

---

## 12. Riesgos y mitigaciones

| Riesgo | Impacto | Mitigación |
|---|---|---|
| VPS único y compartido: falla de hardware o del proveedor | Caída del servicio; pérdida de datos | Respaldos cifrados diarios fuera del sitio (R2) con restauración probada; RPO/RTO documentados; runbook de recuperación; opcional archivado de WAL para RPO de 15 min |
| VoleyApp compite por recursos con FlowCommerce y LogySaas en el mismo VPS | Lentitud en las aplicaciones existentes durante prácticas o despliegues | Contenedores con `mem_limit`/límites de CPU, presupuesto de memoria acordado, monitoreo con Sentinel, despliegues fuera de horario de prácticas; si no alcanza, mover VoleyApp a un VPS propio |
| Un despliegue o error de VoleyApp afecta a los otros proyectos de Coolify | Caída de servicios ajenos | Proyecto y base separados, sin cambios en el Traefik compartido más allá de etiquetas del propio recurso, sin reiniciar el proxy en horas pico, respaldos y límites de recursos |
| Reglas de negocio ambiguas en cuotas (frecuencia por práctica, tardanzas, retiros, cambio de precio del balón) | Retrabajo y desacuerdos con academias | Decisiones por defecto en la sección 13, confirmadas con Isaac antes de la fase 4; el libro mayor genérico soporta todas las variantes sin cambiar el esquema |
| Complejidad de la sincronización y conflictos | Pérdida o duplicación de datos de cancha | Superficie mutable mínima (eventos inmutables); idempotencia por mutación y UUID del cliente; pruebas de replay y concurrencia; interfaz explícita de resolución |
| Textos legales y políticas de Google Play para menores | Rechazo o retraso de la publicación | Abogado involucrado desde la fase 1; consentimiento versionado; cuenta de organización; declaración de seguridad de datos y política de privacidad listas antes de la fase 5 |
| Crecimiento de VoleyApp o de los otros proyectos del VPS | Lentitud o falta de memoria en horas pico | Presupuesto de recursos y monitoreo con Sentinel; respaldos a las 02:00 y despliegues fuera de horario de prácticas; si `MemAvailable` baja de ≈ 1,5 GB de forma sostenida, mover VoleyApp a un VPS propio o separar PostgreSQL (US$ 6–12/mes) |
| Dependencia de capas gratuitas (correo, R2, Actions) | Cambios de cuota o de condiciones | Núcleo autohospedado; proveedor de correo intercambiable; respaldos también en disco local; el servicio puede migrar de proveedor sin tocar el código |
| Un solo desarrollador por área (autobús factor) | Retrasos por ausencia | Documentación de decisiones (ADR), runbooks, revisiones cruzadas, CI obligatorio |
| Alcance creciente (nuevas métricas, informes, integraciones) | Retraso del piloto | Congelar alcance de la v1; ideas nuevas al backlog posterior al piloto |

---

## 13. Decisiones abiertas

### 13.1 De negocio (requerimiento §15)

| # | Decisión | Recomendación por defecto para no bloquear | Responsable |
|---|---|---|---|
| 1 | Nombre de la app | Usar nombre de trabajo "VoleyApp"; el identificador de paquete se define al final | Isaac |
| 2 | Precio y marca del balón | `ball_price` configurable por cuota; sin valor fijo en código | Isaac |
| 3 | Quién custodia el dinero y cómo rinde cuentas | La app solo registra; el dinero lo administra la academia (texto en las reglas de cada cuota) | Isaac / academias |
| 4 | Retención de datos de una jugadora retirada | Anonimizar a los 12 meses del retiro; conservar asientos contables sin PII; validar con abogado | Abogado |
| 5 | Cómo se cobrará a las academias en el futuro | Dejar `academies.settings` y estado listo; no implementar en v1 | Isaac |

### 13.2 Técnicas y de reglas (para confirmar antes de la fase correspondiente)

| # | Decisión | Recomendación por defecto | Cuándo se necesita |
|---|---|---|---|
| 6 | Lenguaje/framework del backend | ASP.NET Core 10 LTS; alternativas NestJS o FastAPI con el mismo contrato | Semana 0 |
| 7 | Especificaciones reales del VPS (CPU, RAM, disco, proveedor, sistema operativo) | **Confirmado (31/12/2026):** 4 vCPU, 8 GB RAM + 4 GB swap, 142 GB de disco (111 GB libres), Ubuntu 24.04, Coolify 4.7.13 + Traefik 3.6.25; compartido con 3 apps y 3 bases existentes | Confirmado |
| 8 | Dominio propio o subdominio gratuito | Comprar dominio (~US$ 10–15/año) para TLS y enlaces de invitación | Semana 0 |
| 9 | «Suma de puntos» en calidad de saque y promedio de recepción | Suma de las calificaciones (0–4 y 0–3) dividida entre el número de acciones | Fase 2 |
| 10 | Eficiencia de ataque: ¿razón o porcentaje? | Seguir la fórmula literal del requerimiento (sin × 100); mostrar porcentaje solo si negocio lo pide | Fase 2 |
| 11 | Asistencia: ¿tardanzas cuentan como asistidas? ¿Excusas en el denominador? | Asistidas = presente + tarde; excusas fuera del denominador; confirmar con Isaac | Fase 2 |
| 12 | ¿Una jugadora puede estar en más de un equipo a la vez? | Un equipo activo por academia; se conserva historial | Fase 1 |
| 13 | ¿Hasta cuándo se puede anular una acción y quién? | Personal del equipo con la sesión abierta; entrenador con auditoría después del cierre; asistente no anula en sesión cerrada | Fase 2 |
| 14 | Cuota por práctica: ¿se cobra por asistencia (presente/tarde) o por convocatoria? | Por práctica asistida (presente o tarde) | Fase 4 |
| 15 | Ingreso tardío «ponerse al día»: ¿vencimiento inmediato o diferido? | Cargos de periodos anteriores con vencimiento a 7 días, editable por el entrenador | Fase 4 |
| 16 | Cuenta de la jugadora menor: ¿correo propio o acceso desde la cuenta del acudiente? | Invitación al correo que el acudiente autorice; el acudiente puede aprobar y supervisar | Fase 1 |
| 17 | Residencia de los datos | VPS actual (verificar país); si se exige residencia en Panamá, confirmar con el proveedor | Semana 0 |
| 18 | ¿Se requiere integración con pasarela de pago (Yappy, ACH)? | No en v1; solo registro. El método `yappy` queda como etiqueta del pago | Post-piloto |
| 19 | ¿Cómo se crea una meta de propósito (p. ej., «Comprar un balón»)? | Desde «Metas» o desde la cuota: nombre, descripción de lo que se compra/logra, monto objetivo, fecha límite opcional, equipo y las cuotas que la financian (creándolas en el mismo flujo o vinculando existentes) | Fase 3 |
| 20 | ¿Una meta de propósito puede financiarse con varias cuotas? | Sí: N cuotas → 1 meta; cada cuota pertenece a una sola meta | Fase 3 |
| 21 | ¿Cuándo se puede gastar de la cuota? | La compra que cumple la meta se habilita al alcanzar el 100 % del monto objetivo; excepciones solo por decisión registrada del administrador | Fase 4 |
| 22 | Si el precio real del bien difiere del objetivo | Si es menor, la diferencia queda como saldo de la cuota; si es mayor, se muestra el faltante y no se permite la compra hasta completarlo | Fase 4 |

---

## 14. Próximos pasos (dos semanas)

1. **Validar este plan y cerrar las decisiones 6–8 y 17** (semana 0). Confirmar el equipo y el calendario.
2. **Crear el repositorio** con la estructura de la sección 8.4, protección de rama y los dos pipelines mínimos.
3. **Crear el proyecto `VoleyApp` en Coolify** (sin tocar FlowCommerce ni LogySaas): `postgres-voley` con su rol `app_rw` y RLS de ejemplo, límites de memoria/CPU, activar actualizaciones de seguridad y Sentinel, y asociar el dominio de la API para que Traefik emita el certificado.
4. **Probar el respaldo desde el día 1:** `pg_dump` + restic a R2 y una restauración completa en un contenedor temporal.
5. **Esqueleto vertical:** pantalla de login en Flutter contra el endpoint de autenticación del API, desplegado automáticamente a producción.
6. **Iniciar con el abogado** la revisión del consentimiento, la política de privacidad y la política de retención.
7. **Talleres con Isaac** (2 sesiones de 90 minutos): recorrido de una práctica completa en cancha (flujo de dos toques y deshacer) y recorrido de una cuota con sorteo, entrega de balón, retiro e ingreso tardío. Salida: decisiones 9–15 confirmadas y bocetos de pantalla.

---

*Documento vivo: las decisiones confirmadas se registran como ADR en `docs/adr/` y este plan se actualiza al cierre de cada fase.*

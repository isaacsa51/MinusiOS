# Plan de paridad con Android — pantallas y su lógica

Comparación de `~/Documents/XCodeProjects/minus` (iOS) contra
`~/StudioProjects/minus` (Android), hecha el 2026-12-02. Cada sección lleva la
lógica real de Android, qué piezas ya existen en iOS y qué falta construir, para
poder empezar sin volver a leer el código Kotlin.

Referencias de archivos: las rutas `app/src/main/java/com/serranoie/app/minus/…`
son del repo de Android; las rutas `minus/…` son de este repo.

---

## Fase 0 — Cimientos de datos ✅ hecha

Nada de esto es una pantalla, pero varias pantallas dependen de ello. Si se hace
después, se rehace trabajo.

**Estado:** 0.1 a 0.5 implementadas y verificadas (148 tests en 18 suites).
Esquema SwiftData en 1.3.0, aditivo. 0.6 incluida (2026-12-03). Decisiones que
se tomaron al implementar, por si se revisan después:

- `DAILY` **se queda** en el enum de frecuencia pero fuera del picker. Quitarlo
  rompería filas escritas por builds anteriores; dejarlo visible daría de alta
  recurrencias que Android descarta al importar.
- El backfill de categorías **no** repunta el `categoryId` de las transacciones
  viejas. Esos ids nunca significaron nada (el editor generaba uno al azar por
  guardado) y nada los lee: analytics, límites y sugerencias casan por *nombre*.
  Las filas nuevas sí llevan el id real.
- El import también resuelve categorías, una vez por nombre distinto, igual que
  `MinusCsvService`. Sin eso, importar un respaldo dejaba el editor sin
  sugerencias, porque el backfill solo corre con la tabla vacía.
- `isAdjustment` se filtra en las cifras de *gasto* (analytics y heatmap) pero
  **no** en el cálculo de carry-over de `CreateBudgetPeriodUseCase`: ahí lo que
  importa es el dinero disponible, no la estadística de gasto, y un decremento
  sí reduce lo disponible.

### 0.1 `RecurrentFrequency`: `ONCE` vs `DAILY` ✅

Los dos enums no coinciden:

| | casos |
|---|---|
| Android | `WEEKLY, BIWEEKLY, MONTHLY, ONCE` |
| iOS | `DAILY, WEEKLY, BIWEEKLY, MONTHLY` |

Consecuencia en el CSV: una fila con `frequency=ONCE` falla
`RecurrentFrequency(rawValue:)` en iOS y la transacción entra **como no
recurrente**; al revés, `DAILY` es desconocido para Android. Hay que decidir si
iOS adopta `ONCE` (y qué hace con `DAILY`, que Android no tiene) antes de
construir Subscriptions, porque `ONCE` cambia el cálculo de fechas de cargo.

- `domain/model/TransactionModel.kt` (enum)
- iOS: [Transaction.swift](../minus/domain/model/transaction/Transaction.swift)

### 0.2 `sourceTransactionId` en la transacción ✅

Android enlaza una ocurrencia materializada con su plantilla recurrente:
`realId = transaction.sourceTransactionId ?: transaction.id`. Sin ese enlace no
se puede marcar una ocurrencia como pagada sin ambigüedad.

En iOS el equivalente natural es guardar el `clientGeneratedId` de la plantilla,
porque es la identidad que ya viaja en el CSV.

### 0.3 Tabla real de categorías ✅

Hoy iOS **no** persiste categorías: `EditorViewModel.loadSavedCategories()`
recorre todas las transacciones y reconstruye la lista en memoria, y
[Category.swift](../minus/domain/model/category/Category.swift) tiene
`isHidden` y `usageCount` como constantes, no como campos.

Android tiene `CategoryEntity` + `CategoryDao` con `name`, `isHidden`,
`usageCount`, `lastUsedAt`, `createdAt` y `limit`. Lo necesitan los límites por
categoría (4), el split de gastos (5) y el ranking de sugerencias (5).

### 0.4 Filtrar ajustes en analytics ✅

`isAdjustment` ya se persiste y viaja en el CSV (hecho con la paridad de CSV),
pero el analytics de iOS todavía no lo usa. Android lo filtra en todas partes:

```kotlin
.filter { it.amount > BigDecimal.ZERO && !it.isAdjustment }   // gastos
.filter { it.amount < BigDecimal.ZERO }                        // ingresos
.filter { it.amount > BigDecimal.ZERO && it.isAdjustment }     // decrementos
```

Afecta `MinMaxSpentCard`, el promedio diario, el desglose por categoría y el
gráfico acumulado. Es un cambio chico con efecto visible en números ya
mostrados.

### 0.5 Promover el store del sidecar a store real ✅

El `BackupSidecarRepository` existía solo para que el CSV no perdiera bolsillos
ni ocurrencias. Quedó partido en
[SavingsPocketRepository](../minus/domain/repository/SavingsPocketRepository.swift)
y
[RecurrentOccurrenceRepository](../minus/domain/repository/RecurrentOccurrenceRepository.swift),
para que Subscriptions no reciba una bolsa revuelta. La identidad de una
ocurrencia es `(transactionExternalId, día)` ignorando el status, igual que
Android, así que el modelo sirvió tal cual; se añadió un `resolve(…)` con
implementación por defecto, que es la llamada que usarán las fases 1-2.

### 0.6 Periodo `OPEN` ✅

Android tiene un quinto tipo de periodo sin fecha de fin. Implementado el
2026-12-03: `BudgetPeriod.open`, toggle en el sheet de presupuesto, `__META__`
sin `budget_end_date`, e historial agrupado por mes.

**Cómo se comporta (confirmado por el usuario, 2026-12-02):**

- Es una opción más del `BudgetPeriodSheet`: se puede elegir o no.
- **No pide fecha límite.** Toma el monto total actual y la fecha de inicio, y
  nada más.
- El historial cambia de forma: en lugar de un periodo, se agrupa **por mes
  natural**, y el monto del mes hace de dinero disponible.

**Lo que muestra el historial en modo OPEN**, de arriba abajo por cada mes
(meses de más reciente a más antiguo):

1. Encabezado con el nombre del mes.
2. Dos cifras lado a lado: **ingresos** del mes (`€0`, `+€177`) y **gastos**
   del mes (`−€803.96`, `−€2,496.47`).
3. Debajo, a todo lo ancho, el **neto** del mes (`−€803.96`, `−€2,319.47`),
   que es ingresos menos gastos.
4. La lista de días del mes, cada uno plegable y con su total a la derecha; un
   día con saldo a favor se muestra con signo (`+€54.5`).

**Reglas que se resolvieron al implementar:**

- Los meses sin movimiento no aparecen: nada se agrupa en ellos.
- Los ingresos del mes son los `isIncome`; los gastos, el resto; el neto es
  ingresos menos gastos. El resumen mensual **sí** cuenta ajustes, a diferencia
  del analytics (ver 0.4): ahí se muestra dinero que se movió, no estadística
  de gasto.
- Los días arrancan plegados, con su total en la cabecera. Dos meses de días
  desplegados son un muro de filas.
- El horizonte rueda en `getPeriodEndDate(today:)` y en
  `PeriodKey.effectiveEndDate(asOf:)`, así que heatmap, rango de analytics y
  ventana de cargos reservados siguen cubriendo lo ocurrido. Pero el `endDate`
  **almacenado** se queda en `nil`: guardarlo congelaría el presupuesto.
- El selector de ventana de la pastilla desaparece en abierto
  (`BudgetPeriod.pillWindows` lo excluye) y la pastilla muestra "Balance",
  equivalente a `resolveViewPeriod` de Android.
- El historial dejó de escribir `$` a mano: toma el símbolo de la moneda del
  presupuesto.

**Sin verificar visualmente:** la integración con el simulador no corre en esta
máquina (`xcode-select` apunta a las Command Line Tools). La lógica está
cubierta por tests; el layout no se ha visto en pantalla.

**Semántica de Android, para no re-derivarla:**

```kotlin
isConfigured          = period == OPEN || endDate != null
getDaysForPeriod()    = OPEN -> días(start..endDate) + 1, si no 1
getPeriodEndDate(hoy) = OPEN && !isArchived -> max(endDate ?: hoy, hoy)
effectiveSplitMode    = OPEN -> DYNAMIC siempre
viewPeriod(hoy)       = OPEN y horizonte futuro -> DAILY, si no OPEN
rollOpenHorizon(hoy)  = extiende endDate hasta hoy
hasEnded(hoy)         = (period != OPEN || isArchived) && hoy > fin
```

---

## Fase 1 — Subscriptions ✅

Implementada el 2026-12-03. Era la de mejor relación valor/esfuerzo: iOS ya
guardaba todos los datos que necesitaba, solo no tenía dónde mostrarlos.

**Cómo quedó, y en qué se apartó de Android:**

- Nada de la aritmética de fechas se portó. `RecurrenceSchedule` ya la tenía,
  con el mismo recorte del día 31 a meses cortos, así que
  `RecurringExpenseCalculator` solo aporta el equivalente mensual, el estado de
  cada ocurrencia y el filtro de vigencia. Una sola implementación de fechas, no
  dos que puedan divergir.
- No se clonó el calendario semanal: la pantalla lista los días del periodo con
  punto de estado. Mismo dato, y `chargesByDay` ya está calculado si algún día
  se quiere la cuadrícula.
- `ONCE` cuenta 0 en el equivalente mensual: un cargo único no es un
  compromiso que se repita.
- Los recordatorios de iOS son one-shot y solo cubrían el próximo vencimiento,
  así que nada los movía al ciclo siguiente. Resolver una ocurrencia ahora los
  reprograma desde el día siguiente al cargo resuelto.
- **Cargo duplicado, arreglado de paso:** `CalculateReservedChargesUseCase`
  proyectaba los vencimientos sin poder saber cuáles ya estaban registrados.
  Ahora descuenta las ocurrencias resueltas — pagar asienta un gasto real, y
  reservarlo además restaba el mismo dinero dos veces. La ventana sigue
  abriéndose mañana, porque un cargo pagado desde el numpad no deja registro.

**Sin verificar visualmente:** la pantalla no se ha visto en ejecución; el
simulador sigue bloqueado en esta máquina. El dominio sí está cubierto por
tests.

`presentation/ui/subscriptions/` · `domain/calculator/RecurringExpenseCalculator.kt`

### Entrada de estado

Combina tres fuentes: transacciones, ocurrencias resueltas y ajustes del
presupuesto.

```
activeRecurrent = tx.isRecurrent && !tx.isDeleted &&
                  (tx.recurrentEndDate == nil || recurrentEndDate >= hoy)
```

### ¿Vence hoy? (`isRecurringDueToday`)

```
sin frecuencia              -> false
endDate != nil && hoy > end -> false
hoy < fechaInicio           -> false
ONCE      -> hoy == fechaInicio
WEEKLY    -> días(inicio..hoy) % 7  == 0
BIWEEKLY  -> días(inicio..hoy) % 14 == 0
MONTHLY   -> día(hoy) == min(billingDay, díasDelMes(hoy))
             billingDay = subscriptionDay ?? día(fechaInicio)
```

El `min(...)` es lo que hace que un cargo del día 31 caiga el 28/30 en meses
cortos. No omitir.

### Equivalente mensual

Normaliza ciclos distintos a un total mensual comparable:

| frecuencia | multiplicador |
|---|---|
| `WEEKLY` | ×4.33 |
| `BIWEEKLY` | ×2.17 |
| `MONTHLY` | ×1 |
| `ONCE` | ×0 |

Suma con escala 2 y redondeo HALF_UP. Se calcula dos veces: total general y uno
por frecuencia (para el desglose por frecuencia).

### Fechas de cargo dentro del periodo (`chargeDatesInPeriod`)

Alimenta el calendario. Itera desde `fechaInicio` sumando el paso de la
frecuencia mientras no pase ni `recurrentEndDate` ni `periodEnd`, y solo agrega
las fechas `>= periodStart`:

```
ONCE     -> corta (un solo cargo)
WEEKLY   -> +1 semana
BIWEEKLY -> +2 semanas
MONTHLY  -> +1 mes, luego fijar al billingDay
```

### Estado de cada cargo

```
ocurrencia registrada PAID    -> PAID
ocurrencia registrada SKIPPED -> SKIPPED
sin registro y fecha < hoy    -> PAID   (implícito: ya pasó)
sin registro y fecha >= hoy   -> PENDING
```

### Derivados que muestra la pantalla

- `dueSoon` — vencen hoy + ventana de **7 días**, ordenados por fecha
- `upcoming` — siguiente cargo fuera de la ventana
- `daysUntilNextCharge` — días desde hoy al primer cargo pendiente
- `activeCount`, `monthlyTotal`, `monthlyTotalByFrequency`
- `periodCommittedTotal` — suma de todos los cargos del periodo
- `periodBudgetTotal` — total del presupuesto, para el ratio comprometido/total
- `chargesByDay` — mapa fecha → cargos, para el calendario semanal

### Lo que hay que construir en iOS

- `SubscriptionsViewModel` + ruta nueva en
  [Destinations.swift](../minus/app/Destinations.swift)
- Un `RecurringExpenseCalculator` propio (es lógica pura, ideal para tests
  primero)
- UI: hero card, calendario semanal, "vence hoy", desglose por frecuencia,
  gráfico por categoría, toggle de vista, sheet de detalle por día

**Depende de**: 0.1 (`ONCE` cambia el cálculo de fechas), 0.5 (los estados
PAID/SKIPPED vienen del sidecar).

---

## Fase 2 — Marcar ocurrencia pagada / omitida ✅

Implementada el 2026-12-03 junto con la fase 1, en
`ResolveRecurrentOccurrenceUseCase`. Pagar registra la ocurrencia y asienta un
gasto **único** desde la plantilla (copiar la recurrencia duplicaría el cargo
cada ciclo); omitir solo registra. Ambas resuelven contra la plantilla vía
`sourceTransactionId`, nunca contra la copia.

`presentation/ui/budget/BudgetTransactionHandler.kt:308`

**Pagar** hace dos cosas, en este orden:

1. Registra la ocurrencia `(realId, fecha, PAID)`
2. Crea una **transacción real** a partir de la plantilla: mismo monto,
   misma categoría, fecha `ahora`, periodo activo, hereda `isCredit`
3. Reprograma la notificación de la recurrente

**Omitir** solo hace el paso 1 con status `SKIPPED` — no crea transacción.

De ahí viene el `sourceTransactionId` de 0.2: la transacción creada apunta a la
plantilla, y `realId = sourceTransactionId ?? id` evita registrar la ocurrencia
contra la copia en vez del original.

**Depende de**: 0.2, 0.5.

---

## Fase 3 — Bolsillos de ahorro (savings pockets) ✅

`domain/calculator/SavingsPockets.kt` · `domain/usecase/SyncGoalPocketUseCase.kt` ·
`presentation/ui/analytics/SavingsPocketsCard.kt` ·
`presentation/ui/settings/savings/SavingsPreferencesEditor.kt`

Implementada el 2026-12-03. Dos cosas que hubo que resolver y conviene no
re-decidir:

- **Los ids de bolsillo tienen que ser numéricos.** Android lee `pocket_id` con
  `toLongOrNull()?.takeIf { it > 0 }`, así que un UUID se descartaría en
  silencio y el bolsillo creado en iOS no llegaría nunca. `newPocketId` usa
  milisegundos de época, igual que Android.
- **El signo del aporte.** En el CSV un aporte es monto positivo y un retiro
  negativo; iOS guarda magnitud más `isIncome`. Apartar dinero se registra como
  gasto-ajuste y recuperarlo como ingreso-ajuste, y el saldo lee ese flag para
  recomponer el signo. Misma traducción que los ingresos en la paridad del CSV.

De paso, la tarjeta de ahorro de Analytics tenía 20% y seis periodos
hardcodeados; ahora sale de las preferencias, y con objetivo muestra cuánto
apartar por periodo para llegar en plazo.

**Sin verificar visualmente**, como el resto de la UI de estas fases.

### Saldo de un bolsillo

```
saldo(bolsillo) = suma de montos de transacciones con pocketId == bolsillo.id
                  (no borradas, monto con signo)
```

El signo es la clave: **depósito = monto positivo, retiro = monto negativo**, y
toda entrada de bolsillo lleva `isAdjustment = true` con `comment` = nombre del
bolsillo. Por eso un aporte no cuenta como gasto en los analytics (ver 0.4).

### Flujo del periodo

```
added     = suma de los positivos
withdrawn = |suma de los negativos|
```

### Bolsillo de meta (goal pocket)

Es el único bolsillo **sin nombre** (`isGoalPocket = name.isEmpty`) y lo
sincroniza `goalPocketUpdate` desde las preferencias de ahorro:

```
target   = savingsGoalAmount si > 0, si no nil
deadline = hoy + savingsGoalMonths meses (solo si hay target y months > 0)
```

Al reconciliar uno existente conserva el `targetDate` si el target no cambió y
los meses tampoco — así no se recalcula la fecha límite por abrir la pantalla.

### Preferencias de ahorro

Presets `needs/wants/savings`: `BALANCED 50/30/20` (default),
`AGGRESSIVE_SAVER 40/20/40`, `CONSERVATIVE 70/20/10`, `CUSTOM` (sliders).
`spendingCeilingPct = needs + wants`.
`projectedPerPeriod = savingsGoalAmount / savingsGoalMonths`, HALF_UP a 2
decimales, nil si falta cualquiera de los dos.

### Lo que falta en iOS

- Persistir `SavingsPreferences` (hoy la recomendación de Analytics no es
  configurable)
- `pocketExternalId` ya está en la transacción; falta la UI para crear entradas
- Card de bolsillos en Analytics + editor de preferencias en Settings
- `PocketTag` en el editor

**Depende de**: 0.4 (si no se filtran los ajustes, los aportes se cuentan como
gasto y los números quedan mal).

---

## Fase 4 — Límites por categoría ✅

`domain/calculator/CategoryLimits.kt` · `presentation/ui/analytics/CategoryLimitsCard.kt` ·
`presentation/ui/editor/category/CategoryLimitCard.kt`

Implementada el 2026-12-03. Un límite es `(amount, unit)` con
`unit ∈ {WEEKLY, PERIOD}` colgado de la categoría — las columnas ya existían
desde 0.3.

**Decisiones de implementación:**

- Los límites se miden sobre **todas** las transacciones, no sobre las del
  periodo activo: un límite semanal puede cruzar dos periodos, y filtrar por
  periodo le comería días a la semana.
- La semana arranca en el primer día de la semana del locale, vía
  `Calendar.dateInterval(of: .weekOfYear:)`.
- `EditorViewModel.currentAmount` salió de extraer el parseo del importe que
  ya hacía `saveTransaction`, para que la tira en vivo y el guardado lean la
  misma cifra en lugar de calcularla cada uno por su lado.

### Ventana de medición

```
WEEKLY -> [previousOrSame(primerDíaDeSemana), +6 días]
PERIOD -> [periodStart, periodEnd]
```

### Qué cuenta como gasto del límite

```
date != nil && !isDeleted && !isAdjustment && !isRecurrent && amount > 0
&& categoría == nombre && fecha dentro de la ventana
```

Las recurrentes y los ajustes quedan fuera a propósito: el límite mide gasto
discrecional.

### Ritmo (`pace`)

```
spent > limit                          -> OVER
used = spent/limit, elapsed = díasTranscurridos/díasTotales
used >= 0.9  ||  used > elapsed + 0.1  -> AHEAD
si no                                  -> ON_TRACK
```

`elapsedDays` se acota a `1..totalDays`, así que el primer día no divide por
cero ni da 0%. `projectedFraction(pending)` suma el monto que se está tecleando
y lo acota a 0..1 — eso es lo que hace que la barra se mueva mientras escribes.

**Depende de**: 0.3 (el límite vive en la categoría).

---

## Fase 5 — Split de gasto y ranking de categorías ✅

`domain/calculator/SplitExpense.kt` · `domain/calculator/CategorySuggestion.kt` ·
`presentation/ui/editor/sheets/split/` · `presentation/ui/editor/category/SplitCategoryPills.kt`

Implementada el 2026-12-03.

**El conflicto que había que resolver:** en el numpad de iOS `+` ya significa
"sumar" (`100+50` se evalúa como 150). Android le da la decisión al campo de
categoría, y la comprobación del split va **antes** de evaluar la expresión.
Así quedó. `SplitPreviewStrip` existe precisamente para que se vea que `+`
cambió de significado.

El ordenamiento del ranking es **estable**: a igualdad de puntos se conserva el
orden anterior (más usadas primero). Sin eso las categorías empatadas bailarían
en cada pulsación.

### Split

Se dispara cuando el texto de categoría contiene `+`, el nombre completo **no**
es una categoría existente, y el monto no empieza con `+`/`-`:

```
categorías = comment.split('+').trim().noVacías     (hace falta >= 2)
términos   = input.split('+')                        (cada uno se evalúa como expresión)
```

Resultados posibles:

| caso | resultado |
|---|---|
| menos de 2 categorías, o monto con signo | `NotSplit` |
| `términos.count != categorías.count` | `Mismatch(montos, categorías)` |
| algún término no evalúa a > 0 | `InvalidAmount` |
| todo cuadra | `Split` — una transacción por parte (zip) |

No se puede combinar con recurrente (`SplitWithRecurrent` es un error). Hay
preview en vivo mientras se escribe (`previewSplit`), y helpers para autocompletar
solo la última categoría después del último `+` (`lastCategoryQuery`,
`completeLastCategory`, `pickSuggestion`) y para colapsar `++` (`singlePlus`).

iOS ya tiene evaluador de expresiones en el editor, así que la parte aritmética
está resuelta.

### Ranking de sugerencias de categoría

Ordena las categorías por qué tan probable es la que se está tecleando. Por cada
transacción del historial (no borrada, no ajuste, no recurrente, categoría
conocida, monto > 0):

```
score = scoreHora + scoreMonto
scoreHora  = 1 si la distancia circular de horas <= 2, si no 0
scoreMonto = ratio = max(pasado,tecleado)/min(pasado,tecleado)
             ratio <= 1.2 -> 2
             ratio <= 1.5 -> 1
             si no        -> 0
```

Suma por categoría y ordena descendente; si no hay scores, deja el orden
original. Es decir: "a esta hora y por este monto normalmente gastas en X".

**Depende de**: 0.3.

---

## Fase 6 — Onboarding y tutoriales ✅

`presentation/ui/onboarding/` · `presentation/ui/tutorial/` · `presentation/ui/theme/component/tooltip/HintTip.kt`

Implementada el 2026-12-03.

**La trampa:** el gate por `onboardingCompleted` le muestra la bienvenida a
*todo el mundo*, no solo a instalaciones nuevas — la bandera arranca en `false`
también para quien ya tiene datos. `minusApp.init` la siembra en `true` cuando
encuentra periodos guardados, con `fetchCount` **síncrono** sobre el contexto:
esperar a un `Task` dejaría decidir al gate antes y se vería un parpadeo de la
bienvenida. No lo detecta ningún test de dominio y en el simulador solo aparece
si pruebas sobre datos existentes.

Las pistas (`HintTip`) llevan bandera propia por sitio, con las claves en
`HintTipKey` para que una clave mal escrita no silencie una pista para siempre
sin dar error. Una pista descartada no renderiza nada en absoluto.

El onboarding en sí es casi trivial: un flag `onboardingCompleted`, un intent
(`OnWelcomeDismissed`) que lo escribe y emite un efecto para navegar. La
sustancia está en el `FinishDateSelector`, que configura el primer presupuesto —
y en iOS eso ya existe como
[NewBudgetPeriodSheet](../minus/presentation/feature/editor/budgetsettings/NewBudgetPeriodSheet.swift)
+ [BudgetBehaviorStep](../minus/presentation/feature/editor/budgetsettings/BudgetBehaviorStep.swift).
Es sobre todo pantalla de bienvenida + gate en la raíz.

Los tutoriales son overlays con flags independientes por pantalla:
`tutorialBoxCompleted`, `firstLaunchTutorialStage`, `analyticsTutorialCompleted`,
`analyticsSpendsTutorialCompleted`, `historyTutorialCompleted`,
`receiptScanHintShown`.

---

## Fase 7 — Pantallas de soporte ✅ (salvo changelog)

Poca lógica, valor real. Van juntas porque comparten el patrón "ruta nueva +
preferencia persistida".

### Changelog (gate + historial)

`domain/usecase/ChangelogTriggerEvaluator.kt`

```
currentVersionCode <= 0      -> Skip  (defensivo)
latestRelease == nil         -> Skip
lastSeen = lastSeenVersionCode ?? 0
current > lastSeen           -> Show(latest)  y persistir lastSeen
si no                        -> Skip
```

El `?? 0` es deliberado: hace que el gate arranque en el primer lanzamiento de
una build con changelog, incluso si se actualizó desde una versión anterior al
gate. Sin eso nunca escribe `lastSeen` y se queda callado para siempre. En iOS
el equivalente de `versionCode` es `CFBundleVersion` como entero.

Incluye además pantalla de historial de versiones y visor de media.

### Appearance ✅

Implementada el 2026-12-04 con el subconjunto propuesto: **8 esquemas de
acento + AMOLED**, con preview en vivo. Quedan fuera de Android el color
dinámico, los 3 contrastes, las 4 tipografías y el idioma in-app.

**Cómo se cambia el acento sin tocar 368 sitios:** `Color.minus` se lee como
constante global en 368 lugares. `MinusTheme` pasó de constantes a propiedades
calculadas sobre esquema + AMOLED, así que las llamadas no cambian.
`Color.minus` es ahora un `var` que `ThemeManager` reemplaza — pero un global
no es observable, así que el manager lleva un contador `revision` y la raíz
hace `.id(themeManager.revision)`: reconstruye el árbol una vez al cambiar la
paleta y nunca el resto del tiempo. Es la parte más discutible del diseño; la
alternativa era que 368 sitios observaran el tema.

**AMOLED solo ennegrece el fondo**, no las superficies: si ambos fueran negros
las tarjetas desaparecerían, que es justo el contraste que AMOLED quita.

De paso, `AppThemeMode.title` tenía "Seguir sistema"/"Claro"/"Oscuro"
hardcodeados en español; ahora pasa por `String(localized:)`.

### Feature Lab, Bug Report, CSV Sync Guide, Widget Gallery

- **Changelog** — pospuesto a petición del usuario (2026-12-04).
- **Feature Lab** ✅ — solo lleva banderas que hacen algo: orden invertido del
  historial (implementado) y reactivar las pistas. Los cinco flags de Android
  que iOS no implementa quedan fuera: interruptores que no mueven nada enseñan
  que la pantalla no sirve.
- **Bug Report** ✅ — recoge versión, sistema, dispositivo y **conteos**, y deja
  copiar o compartir. No envía a ninguna parte: no hay dirección e inventarla
  dejaría los reportes en un agujero. Sin importes, categorías ni notas — eso
  son las finanzas del usuario y acabarían pegadas donde comparta el texto.
- **CSV Sync Guide** ✅
- **Widget Gallery** ✅ — y `MinusWidgetControl` / `MinusWidgetLiveActivity`
  quedaron **desregistrados del bundle**: seguían siendo las plantillas de
  Xcode y se publicarían tal cual. Los archivos siguen ahí; es una línea
  revertirlo cuando alguien los implemente.
- **Preview de import de CSV** ✅ (2026-12-03). `ImportBackupUseCase` se partió
  en `parse` (lee y valida, no escribe), `preview` (resume) y `execute`
  (parsea y escribe), compartiendo el mismo parseo para que el preview no
  pueda mentir. La validación por fila salió a `transactionRow(from:)`: antes
  las filas ilegibles se saltaban con un `continue` silencioso y nadie las
  contaba. `isBlocked` reproduce la regla de Android. Mostraba: transacciones del periodo actual, total del
  presupuesto, moneda, rango, periodos cerrados, recurrentes y filas
  descartadas; bloquea si va a reemplazar todo y hay descartes. Encaja directo
  con lo que ya devuelve `ImportBackupResult`.

---

## Fase 8 — Historial: búsqueda y filtros ✅

`presentation/ui/history/HistorySearch.kt` (436 líneas) ·
`presentation/ui/history/sections/HistoryFilterSheet.kt`

El parser de Android es ambicioso y dependiente de locale: convierte la consulta
en categorías, frases entre comillas, rangos de fecha (fechas parciales, orden
numérico de fecha según locale, nombres de mes, comparaciones), filtros de monto
con operador (`>100`), y tokens libres; luego hace match y resalta coincidencias.

Implementada el 2026-12-04 con el alcance recortado. Decisiones:

- **Lo que el parser no entiende se queda como texto**, así que una consulta
  rara sigue encontrando cosas en vez de fallar. Es lo que hace aceptable
  recortar frente a Android: no entender `31 dic` solo busca "31" y "dic".
- **Un número suelto es texto, no un monto.** Aparece mucho más a menudo en
  una nota que como comparación; hay que escribir `>100`.
- El texto ignora acentos y mayúsculas (`cafe` encuentra `café`).
- Buscar cambia el layout a una **lista plana** con conteo y total: las
  secciones de periodo no significan nada sobre un conjunto de coincidencias.
- Elegir dos tipos a la vez significa **cualquiera de los dos**, no ambos a la
  vez — el fallo que daría un `allSatisfy` ingenuo.
- El contador del botón de filtros **no cuenta el texto escrito**, que ya está
  a la vista; y es un número, no un punto, porque tres filtros y uno se ven
  igual con un punto.
- Caja de búsqueda y sheet van por separado: limpiar una no borra la otra.

Alcance original:

1. Texto libre sobre categoría y nota
2. Comparación de monto (`>100`, `<50`)
3. Fechas con `DateFormatter` del locale, sin fechas parciales

Y dejar el resto como seguimiento explícito. Además falta el sheet de filtros y
la opción de invertir el orden de la lista (`invertHistoryListEnabled`).

---

## Fase 9 — OCR de recibos

`domain/receipt/ReceiptParser.kt` · `presentation/ui/editor/receipt/`

Android usa ML Kit; en iOS el equivalente es **VisionKit**
(`DataScannerViewController`) o `VNRecognizeTextRequest`. El reconocimiento de
texto cambia; **el parser es lógica pura y se porta tal cual**, y es la parte
valiosa.

### Encontrar el total

1. Normaliza a dígitos ASCII y parte en líneas no vacías
2. Busca líneas "de total" por vocabulario, **excluyendo** subtotal y pago
3. Toma los montos de esa línea; si no tiene, los de la línea siguiente
   (siempre que no sea subtotal/pago/impuesto/conteo)
4. Si no hubo ninguna, cae a todas las líneas elegibles, **prefiriendo las que
   traen símbolo de moneda**
5. Del conjunto de candidatos, toma el **máximo positivo**

### Reparación de errores de OCR

Antes de buscar montos:

```
O, o            -> 0   (junto a un dígito)
I, l, |         -> 1   (junto a un dígito)
S               -> 5   (después de un dígito)
B               -> 8   (después de un dígito)
"12 . 50"       -> "12.50"  (colapsa decimales espaciados)
```

### Comercio

Primera de las **6 primeras líneas** que cumpla: peso de letras >= 3, más de la
mitad de los caracteres son letras, no es ruido conocido, y no contiene montos.
Se trunca a 40 caracteres.

---

## No portable

**Notification Scan** (`presentation/ui/settings/features/NotificationScanScreen.kt`,
`domain/notification/ExpenseNotificationParser.kt`) lee las notificaciones de
apps bancarias para proponer gastos. iOS no expone las notificaciones de otras
apps a una app de terceros; no hay equivalente. El `ExpenseNotificationParser`
sí se reusa parcialmente dentro del OCR de recibos (fase 9), así que la lógica
de normalización de montos no se pierde.

---

## Orden sugerido

```
Fase 0           cimientos, 0.6 incluida            ← hecho
Fase 1 + 2       Subscriptions y marcar pagado      ← hecho
Fase 3           bolsillos de ahorro                ← hecho
Fase 4           límites por categoría              ← hecho
Fase 5           split de gasto y ranking           ← hecho
Fase 6           onboarding y tutoriales           ← hecho
Fase 7           pantallas de soporte               ← hecho (changelog pospuesto)
Fase 8           búsqueda en historial              ← hecho
Fase 9           OCR de recibos                     ← siguiente
Fase 6           onboarding y tutoriales
Fase 7           pantallas de soporte
Fase 8           búsqueda en historial (alcance recortado)
Fase 9           OCR de recibos
```

Las fases 1-2 y 3 no se tocan entre sí salvo por 0.4, y 4-5 solo comparten 0.3,
así que después de los cimientos se pueden atacar en paralelo.

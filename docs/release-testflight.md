# Versión de la app y subida a TestFlight

Dos cosas: dónde vive la versión (una sola variable, compartida por los tres
targets) y qué hay que hacer para que un build llegue a TestFlight y de ahí a la
App Store.

---

## 1. La versión vive en `Config/Version.xcconfig`

Hasta ahora la versión estaba escrita a mano seis veces dentro de
`minus.xcodeproj/project.pbxproj` (`MARKETING_VERSION = 1.0` y
`CURRENT_PROJECT_VERSION = 1`, en Debug y Release de `minus`,
`MinusWidgetExtension` y `minusTests`). Seis copias que se desincronizan solas,
y una extensión con versión distinta a la app es un rechazo de App Store
Connect.

Ahora hay un único archivo:

```
Config/Version.xcconfig

APP_VERSION = 1.0        // CFBundleShortVersionString — la que ve el usuario
APP_BUILD   = 1          // CFBundleVersion — el número de build

MARKETING_VERSION = $(APP_VERSION)
CURRENT_PROJECT_VERSION = $(APP_BUILD)
```

Las reglas de Apple sobre esos dos números:

- **`APP_VERSION`** sube en cada release público (1.0.0 → 1.0.1 → 1.1.0). No se
  puede reutilizar una versión ya publicada.
- **`APP_BUILD`** sube en **cada** subida a App Store Connect, incluso si la
  versión no cambia. Dos builds con el mismo par versión+build se rechazan al
  subir. Es el error más común en el primer release.

El valor tiene que coincidir con lo que ya está allá arriba: el build 1 subió
como **1.0** (Xcode todavía leía el valor hardcodeado), así que `APP_VERSION` es
`1.0`, no `1.0.0`. Para la siguiente subida de la beta, solo
`./Scripts/bump-version.sh build` → build 2, misma versión 1.0.

### Conectarlo al proyecto (un paso en Xcode, una vez)

El archivo ya existe, pero Xcode todavía no lo lee. Hay que hacer esto a mano:

1. **Añadir el archivo**: `File ▸ Add Files to "minus"…` → selecciona
   `Config/Version.xcconfig`. Desmarca *Copy items if needed* (ya está en su
   sitio) y **desmarca todos los targets** — un `.xcconfig` no debe ser miembro
   de ningún target, solo una referencia en el proyecto.
2. **Usarlo como base**: selecciona el proyecto (ícono azul) ▸ pestaña **Info** ▸
   sección **Configurations** ▸ despliega `Debug` y `Release`. En la fila de
   arriba (la del **proyecto** `minus`, no las de los targets) pon
   `Based on Configuration File` → **Version**, en ambas configuraciones. Deja
   las filas de los targets en `None`: así los tres heredan.
3. **Borrar los valores hardcodeados** que tapan al xcconfig. Para cada target
   (`minus`, `MinusWidgetExtension`, `minusTests`): **Build Settings** ▸ busca
   `version` ▸ sección *Versioning* ▸ selecciona la fila **Marketing Version** y
   pulsa ⌫ (Delete), y lo mismo con **Current Project Version**. Al borrarlas, el
   valor que queda es el heredado del xcconfig.
4. **Comprobar**: en el target `minus` ▸ **General** ▸ *Identity* debe aparecer
   Version `1.0.0` y Build `1`. Si ves `1.0` y `1`, el paso 3 quedó incompleto en
   ese target.

A partir de ahí, nunca se vuelve a tocar un número en Xcode.

### Subir la versión

```bash
./Scripts/bump-version.sh              # imprime la versión actual
```

```bash
./Scripts/bump-version.sh build        # +1 al build (antes de cada subida)
```

```bash
./Scripts/bump-version.sh 1.1.0        # nueva versión, build vuelve a 1
```

El script solo edita `Config/Version.xcconfig`, así que el cambio queda en un
diff de dos líneas y se puede revisar antes de commitear.

### Leer la versión desde el código

`minus/app/AppVersion.swift`:

```swift
AppVersion.marketing    // "1.0.0"
AppVersion.build        // "1"
AppVersion.displayName  // "1.0.0 (1)"
```

Lee del bundle, no de una constante en Swift, así que siempre coincide con lo
que se subió. `BugReportScreen` ya lo usa en su diagnóstico.

### Alternativa sin xcconfig

Si prefieres no tocar la configuración del proyecto, Apple trae `agvtool`, que
reescribe los valores dentro del `.pbxproj` directamente:

```bash
xcrun agvtool new-marketing-version 1.1.0 && xcrun agvtool new-version -all 2
```

Funciona, pero deja los seis valores duplicados en el proyecto y no da un lugar
donde leer la versión antes de buildear. El xcconfig es la opción que escala.

---

## 2. Antes del primer envío

Checklist de lo que App Store Connect exige y que no depende del código:

- [ ] **Apple Developer Program activo** (99 USD/año). Sin eso no hay subida a
      TestFlight, ni con dispositivo físico funcionando.
- [ ] **Bundle ID registrado**: `com.serranoie.ios.minus` y
      `com.serranoie.ios.minus.MinusWidget`, con la capability **App Groups**
      (`group.com.serranoie.ios.minus`) marcada. Con *Automatic signing* y el
      team `D79GDFM88C` seleccionado, Xcode los registra al archivar.
- [x] **Registro de la app en App Store Connect** (hecho 2026-12-10): *My Apps ▸ +* ▸ iOS ▸ nombre,
      idioma primario, el bundle ID de arriba y un SKU cualquiera. El build no se
      puede asociar a nada si la app no existe primero.

      Ese **Name** (30 caracteres, único en toda la tienda) es solo el título de
      la ficha, y no tiene que coincidir con el nombre bajo el ícono: ése es
      `INFOPLIST_KEY_CFBundleDisplayName`, que vale `Minus` y no exige ser
      único. "Minus" y "Menos" ya están tomados o reservados, así que el Name va
      con descriptor — `Minus — Daily Budget` y similares. Crear la ficha
      reserva el nombre, así que regístralo en cuanto encuentres uno libre.
- [ ] **App Privacy** respondido (*App Store Connect ▸ App Privacy*): la app no
      recolecta datos — todo vive en el store local y en el app group. Responder
      "No" a recolección de datos es obligatorio para poder enviar a revisión.
- [x] **Privacy manifest**: ya está, en `minus/PrivacyInfo.xcprivacy` y
      `MinusWidget/PrivacyInfo.xcprivacy`. Declara `UserDefaults` con razón
      `CA92.1` (leer/escribir valores propios). Sin ese archivo Apple responde
      con un correo *ITMS-91053: Missing API declaration* después de subir.
- [x] **Export compliance**: hecho. `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption
      = NO` está en los dos configs del target `minus`, así que ni Xcode ni App
      Store Connect vuelven a preguntar. Verificado al declararlo: el proyecto
      no tiene `URLSession`, `CryptoKit`, CommonCrypto ni ATS configurado — es
      completamente offline. Si algún día agregas red o cifrado propio, hay que
      revisar esta declaración.
- [x] **Deployment target**: bajado de `26.4` a **`18.0`** (2026-12-10), así que
      los testers pueden estar en iPhone XR/XS o posterior. El único API de iOS
      26 que usaba el proyecto (`.glassEffect`) pasa por
      `minus/presentation/designsystem/View+GlassEffect.swift`, que cae a
      `.ultraThinMaterial` en versiones anteriores.
- [ ] **Verificar el ícono en iOS 18**: el ícono es `Minus.icon` (Icon Composer)
      y `minus/Assets.xcassets/AppIcon.appiconset/` no tiene imágenes, solo los
      slots. Si el primer build con target 18 se queja o la app sale sin ícono
      en un dispositivo con iOS 18, mete el PNG de 1024×1024 en ese appiconset.

---

## 3. Archivar y subir

1. En Xcode, scheme **minus** y destino **Any iOS Device (arm64)** (con un
   simulador seleccionado la opción de archivar está deshabilitada).
2. `Product ▸ Archive`. El scheme ya archiva en **Release**, que es lo correcto.
3. Cuando abra el **Organizer**: selecciona el archive ▸ **Distribute App** ▸
   **App Store Connect** ▸ **Upload** ▸ firma automática ▸ *Upload*.
4. Validar antes es opcional pero sale gratis: **Validate App** en el mismo
   panel detecta íconos faltantes, versiones de extensión que no coinciden y
   entitlements sin perfil, sin gastar un número de build.
5. La subida tarda unos minutos; el procesamiento en App Store Connect, entre 5
   y 30. Llega un correo cuando el build queda listo o cuando falla.

Si Xcode da problemas con la subida, la app **Transporter** (gratis en el Mac
App Store) sube el `.ipa` exportado sin pasar por el Organizer.

---

## 4. TestFlight

En **App Store Connect ▸ tu app ▸ TestFlight** aparece el build ya procesado.

**Testers internos** — hasta 100 personas con acceso a tu App Store Connect,
hasta 30 dispositivos cada una. **No pasan revisión**: en cuanto el build
termina de procesar, se instala. Es el camino para probar tú mismo y es lo que
quieres para el primer build.

1. *TestFlight ▸ Internal Testing ▸* crea un grupo, añádete.
2. Asigna el build al grupo.
3. Instala desde la app TestFlight en el iPhone.

**Testers externos** — hasta 10 000 personas por link público o invitación.
Requieren **Beta App Review** (suele tardar entre unas horas y un día, y solo
para el primer build de cada versión) y que llenes *Test Information*:
descripción, email de feedback, qué probar y, en la práctica, una URL de
política de privacidad.

Los builds en TestFlight **caducan a los 90 días**.

---

## 5. Cada build siguiente

```bash
./Scripts/bump-version.sh build
```

Luego archive → upload. Si cambias la versión visible, `bump-version.sh 1.0.1`
y el build vuelve a 1.

## 6. De TestFlight a la App Store

El mismo build que probaste en TestFlight es el que se envía:

1. *App Store Connect ▸ App Store ▸ + Version or Platform*, pon la versión
   (tiene que coincidir con `APP_VERSION`).
2. Llena la ficha: screenshots (6.9" y 6.5" como mínimo), descripción, keywords,
   categoría, clasificación por edad, URL de soporte y de privacidad.
3. Selecciona el build de TestFlight, responde export compliance y **Submit for
   Review**.

La revisión de App Store es independiente de la de TestFlight: un build que ya
pasó Beta App Review puede ser rechazado en la revisión completa.

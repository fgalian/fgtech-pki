# 🔐 FG Tech Software — Infraestructura de Clave Pública (PKI)

**Certificado raíz corporativo · `FG Tech Software Root CA`**

[![Sitio web](https://img.shields.io/badge/Web-fgtech.es-0b5fff?style=flat-square)](https://fgtech.es)
[![CA](https://img.shields.io/badge/Tipo-Root%20CA%20X.509-green?style=flat-square)](#-información-del-certificado)
[![Algoritmo](https://img.shields.io/badge/Clave-RSA%204096-blue?style=flat-square)](#-información-del-certificado)
[![Firma](https://img.shields.io/badge/Firma-SHA--256-blueviolet?style=flat-square)](#-información-del-certificado)

Repositorio oficial de distribución del certificado raíz de la autoridad
certificadora privada de **FG Tech Software**, junto con su documentación y
scripts de instalación y desinstalación automática para Windows y Linux.

---

## 📑 Índice

- [Presentación](#-presentación)
- [Información del certificado](#-información-del-certificado)
- [Descargas](#-descargas)
- [Instalación automática](#-instalación-automática)
- [Instalación manual](#-instalación-manual)
- [Verificación](#-verificación)
- [Desinstalación](#-desinstalación)
- [Seguridad](#-seguridad)
- [Información corporativa](#-información-corporativa)

---

## 🧭 Presentación

Este repositorio contiene **exclusivamente el certificado público** de la
autoridad certificadora (CA) raíz privada de **FG Tech Software**. Su finalidad
es permitir que los equipos y servicios de la organización —y de terceros que
confíen expresamente en ella— puedan validar los certificados digitales emitidos
por nuestra CA interna.

La autoridad certificadora es de **uso privado e interno**. Se gestiona mediante
**MikroTik RouterOS** y **no forma parte** de los almacenes de confianza públicos
de navegadores ni sistemas operativos. Para que un dispositivo confíe en los
certificados emitidos por esta CA, es necesario instalar manual o automáticamente
el certificado raíz que aquí se distribuye.

### ¿Qué es una CA raíz privada?

Una **autoridad certificadora raíz** es el ancla de confianza de una jerarquía
PKI. Los certificados que emite (por ejemplo, para servidores internos,
dispositivos de red, portales cautivos o servicios VPN) son considerados válidos
por cualquier equipo que tenga instalado este certificado raíz en su almacén de
**entidades de certificación raíz de confianza**.

> ⚠️ **Importante:** confiar en una CA raíz implica confiar en **todos** los
> certificados que emita. Instale este certificado únicamente si confía en la
> infraestructura de FG Tech Software. Consulte la sección de
> [Seguridad](#-seguridad) antes de proceder.

### Estructura del repositorio

```text
fgtech-pki/
├── README.md                      Documentación completa (este archivo)
├── .gitignore                     Exclusiones de seguridad del repositorio
├── certificates/
│   ├── fgtech-root-ca.crt         Certificado raíz en formato PEM
│   ├── fgtech-root-ca.cer         Certificado raíz en formato DER
│   └── SHA256SUMS.txt             Hashes SHA-256 de los archivos públicos
└── scripts/
    ├── install-windows.ps1        Instalador para Windows (PowerShell)
    ├── uninstall-windows.ps1      Desinstalador para Windows (PowerShell)
    ├── install-linux.sh           Instalador para Linux (Bash)
    └── uninstall-linux.sh         Desinstalador para Linux (Bash)
```

### Alcance y limitaciones

- Este repositorio **no** contiene claves privadas ni material sensible.
- **No** se publican claves privadas, contenedores PKCS#12 ni copias de
  seguridad de configuraciones.
- Los scripts **no** desactivan la validación TLS ni modifican navegadores sin
  consentimiento explícito.

---

## 📜 Información del certificado

| Característica | Valor |
| --- | --- |
| **Nombre (Subject / Issuer)** | `CN=FG Tech Software Root CA` |
| **Nombre interno (MikroTik)** | `LAN-CA` |
| **Tipo** | Autoridad certificadora raíz X.509 (autofirmada) |
| **Algoritmo de clave** | RSA |
| **Longitud de clave** | 4096 bits |
| **Algoritmo de firma** | SHA-256 con RSA (`sha256WithRSAEncryption`) |
| **Restricciones básicas** | `CA:TRUE` (crítica) |
| **Uso de clave** | Firma de certificados y firma de CRL (crítico) |
| **Número de serie** | `2D192E2603C87BAF` |
| **Fecha de emisión** | 07/12/2026 (`2026-12-07`) |
| **Fecha de caducidad** | 04/12/2036 (`2036-12-04`) |
| **Identificador de clave (SKI)** | `DC:DB:45:5E:D5:23:52:31:1E:AE:77:9D:B8:1F:64:2A:0B:4D:52:62` |

### Huella digital SHA-256

La huella digital **SHA-256 del certificado X.509** es el identificador único e
inequívoco de este certificado. **Verifíquela siempre** tras la descarga:

```text
117933775d6ee5e09350ba32434560ba15b45e0517631647e82de37b0bbe161c
```

Con separadores de dos puntos (formato habitual en Windows y OpenSSL):

```text
11:79:33:77:5D:6E:E5:E0:93:50:BA:32:43:45:60:BA:15:B4:5E:05:17:63:16:47:E8:2D:E3:7B:0B:BE:16:1C
```

> ℹ️ **Huella del certificado vs. hash del archivo.** La *huella X.509* se calcula
> siempre sobre la codificación **DER** del certificado y es independiente del
> formato de archivo. El *hash SHA-256 de cada archivo* (que aparece en
> `SHA256SUMS.txt`) depende del formato (PEM o DER). Como el archivo `.cer` ya
> está en DER, su hash de archivo coincide con la huella X.509; el archivo `.crt`
> en PEM tiene un hash de archivo distinto. Ambos representan el **mismo**
> certificado.

---

## ⬇️ Descargas

Todos los enlaces apuntan a la rama `main` del repositorio oficial.

| Recurso | Formato | Descarga directa |
| --- | --- | --- |
| **Certificado raíz (CRT)** | PEM | [`fgtech-root-ca.crt`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/fgtech-root-ca.crt) |
| **Certificado raíz (CER)** | DER | [`fgtech-root-ca.cer`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/fgtech-root-ca.cer) |
| **Sumas de verificación** | Texto | [`SHA256SUMS.txt`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/SHA256SUMS.txt) |
| **Instalador Windows** | PowerShell | [`install-windows.ps1`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/scripts/install-windows.ps1) |
| **Desinstalador Windows** | PowerShell | [`uninstall-windows.ps1`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/scripts/uninstall-windows.ps1) |
| **Instalador Linux** | Bash | [`install-linux.sh`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/scripts/install-linux.sh) |
| **Desinstalador Linux** | Bash | [`uninstall-linux.sh`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/scripts/uninstall-linux.sh) |

Contenido de `SHA256SUMS.txt` (hash del **archivo**, no la huella X.509):

```text
5ad930d658a17e35ba8d2712a9f16e15d73ca0bf58a0bdc9b83fd72e8ff644f5  fgtech-root-ca.crt
117933775d6ee5e09350ba32434560ba15b45e0517631647e82de37b0bbe161c  fgtech-root-ca.cer
```

---


## 🤖 Instalación automática

Los scripts están diseñados para ser **seguros, idempotentes y autónomos**: se
descargan el certificado desde este repositorio por HTTPS, validan la conexión
TLS, verifican la **huella digital SHA-256** embebida en el propio script,
comprueban que el certificado es una CA raíz y que está dentro de su periodo de
validez, evitan duplicados y confirman la instalación.

### 🔎 Antes de ejecutar: revise el script

**Recomendación de seguridad:** descargue primero el script, revíselo y
ejecútelo después. **No** canalice código remoto directamente hacia un intérprete
(evite `curl ... | bash` o `Invoke-Expression (Invoke-WebRequest ...)`), ya que de
ese modo se ejecuta sin poder inspeccionarlo antes.

### 🪟 Windows (PowerShell)

Compatible con **Windows PowerShell 5.1** y **PowerShell 7+** sobre Windows 10,
Windows 11 y Windows Server.

**1. Descargue el script** (sin ejecutarlo todavía):

```powershell
# Descarga a la carpeta del usuario
$dest = "$env:USERPROFILE\install-windows.ps1"
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/fgalian/fgtech-pki/main/scripts/install-windows.ps1" -OutFile $dest
```

**2. Revise su contenido** antes de ejecutarlo:

```powershell
Get-Content $dest | more
```

**3. Ejecute el script:**

```powershell
# Instalación interactiva en el almacén del equipo (requiere administrador)
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\install-windows.ps1"

# Instalación desatendida sólo para el usuario actual
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\install-windows.ps1" -Store CurrentUser -Unattended
```

| Parámetro | Descripción |
| --- | --- |
| `-Store LocalMachine` | Almacén del equipo (**por defecto**; requiere administrador). |
| `-Store CurrentUser` | Almacén del usuario actual (no requiere administrador). |
| `-Unattended` | Instalación desatendida, sin confirmación. |
| `-Detailed` | Muestra información detallada del certificado. |
| `-ImportBrowsers` | Importa también el certificado en **Mozilla Firefox** (vía `policies.json`; requiere administrador). |
| `-CertificateUrl <url>` | URL alternativa de descarga (debe ser HTTPS). |

> Para instalar en el almacén del equipo, abra PowerShell **como administrador**.

> 🌐 **Navegadores (Windows):** Chrome y Edge usan el almacén de certificados de
> Windows y confían en el certificado automáticamente tras instalarlo en el
> sistema. Firefox usa su propio almacén; el script le **preguntará** si desea
> configurarlo y, con `-ImportBrowsers`, lo hace de forma desatendida.

### 🐧 Linux (Bash)

Compatible con **Debian, Ubuntu, Linux Mint, Fedora, RHEL, Rocky Linux,
AlmaLinux y Arch Linux** (detecta la distribución vía `/etc/os-release`).

**1. Descargue el script** (sin ejecutarlo todavía):

```bash
curl -fSL -o /tmp/install-linux.sh \
  https://raw.githubusercontent.com/fgalian/fgtech-pki/main/scripts/install-linux.sh
```

**2. Revise su contenido** antes de ejecutarlo:

```bash
less /tmp/install-linux.sh
```

**3. Ejecute el script:**

```bash
# Instalación interactiva (solicita confirmación)
sudo bash /tmp/install-linux.sh

# Instalación desatendida
sudo bash /tmp/install-linux.sh --yes
```

| Parámetro | Descripción |
| --- | --- |
| `-y`, `--yes` | Instalación desatendida, sin confirmación. |
| `-b`, `--browsers` | Importa también el certificado en los navegadores del usuario (**Chrome/Chromium** y **Firefox**) vía NSS. |
| `--url <url>` | URL alternativa de descarga (debe ser HTTPS). |
| `-h`, `--help` | Muestra la ayuda. |

> 🌐 **Navegadores (Linux):** en modo interactivo el script **preguntará** si
> desea importar el certificado en Chrome/Chromium y Firefox (requiere
> `certutil`, de los paquetes `libnss3-tools` en Debian/Ubuntu/Mint o `nss-tools`
> en Fedora/RHEL/Rocky/Alma). En modo desatendido (`--yes`) **no** se tocan los
> navegadores salvo que indique `--browsers`.

> Requiere privilegios de **root** (`sudo`). El script comprueba las dependencias
> (`openssl`, `curl`/`wget` y la herramienta de actualización de cada distro)
> antes de realizar cambios.

### 📤 Códigos de salida

Los scripts devuelven códigos de salida adecuados para su uso en automatización:

| Código | Significado |
| --- | --- |
| `0` | Éxito (o el certificado ya estaba instalado / no estaba presente). |
| `1` | Error genérico. |
| `2` | Privilegios insuficientes (se requiere administrador / root). |
| `3` | Huella digital no válida / certificado ilegible. |
| `4` | El certificado no es una CA raíz. |
| `5` | Certificado fuera de su periodo de validez. |
| `6` | Error de descarga, red o TLS. |
| `7` | Operación cancelada por el usuario. |
| `8` | Falta una dependencia (sólo Linux). |

---


## 🛠️ Instalación manual

Si prefiere no usar los scripts, puede instalar el certificado manualmente.
Descargue el archivo [`fgtech-root-ca.crt`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/fgtech-root-ca.crt)
(PEM) o [`fgtech-root-ca.cer`](https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/fgtech-root-ca.cer)
(DER) y siga las instrucciones de su plataforma.

### 🪟 Windows 10 y Windows 11

**Interfaz gráfica:**

1. Descargue `fgtech-root-ca.cer`.
2. Haga doble clic en el archivo → **Instalar certificado**.
3. Ubicación del almacén: **Equipo local** (o *Usuario actual*).
4. Seleccione **Colocar todos los certificados en el siguiente almacén** →
   **Examinar** → **Entidades de certificación raíz de confianza**.
5. **Siguiente** → **Finalizar** → confirme la advertencia de seguridad.

**Línea de comandos** (PowerShell como administrador):

```powershell
# Equipo local (requiere administrador)
Import-Certificate -FilePath "$env:USERPROFILE\fgtech-root-ca.cer" -CertStoreLocation Cert:\LocalMachine\Root

# Usuario actual
Import-Certificate -FilePath "$env:USERPROFILE\fgtech-root-ca.cer" -CertStoreLocation Cert:\CurrentUser\Root
```

O con `certutil`:

```cmd
certutil -addstore -f Root "%USERPROFILE%\fgtech-root-ca.cer"
```

### 🖥️ Windows Server

**Interfaz gráfica:** use `certlm.msc` (almacén del equipo):

1. Ejecute `certlm.msc`.
2. **Entidades de certificación raíz de confianza** → **Certificados** → botón
   derecho → **Todas las tareas** → **Importar**.
3. Seleccione `fgtech-root-ca.cer` y complete el asistente.

**PowerShell** (administrador):

```powershell
Import-Certificate -FilePath "C:\ruta\fgtech-root-ca.cer" -CertStoreLocation Cert:\LocalMachine\Root
```

**Instalación desatendida por lotes** (para despliegues):

```cmd
certutil -addstore -f Root "C:\ruta\fgtech-root-ca.cer"
```

### 🐧 Ubuntu y Debian

```bash
# 1. Copia del certificado en el directorio de anclas locales
sudo cp fgtech-root-ca.crt /usr/local/share/ca-certificates/fgtech-root-ca.crt

# 2. Actualización del almacén de confianza
sudo update-ca-certificates
```

El certificado debe tener extensión `.crt` y estar en formato PEM.

### 🐧 Linux Mint

Linux Mint deriva de Ubuntu/Debian y usa el mismo procedimiento:

```bash
sudo cp fgtech-root-ca.crt /usr/local/share/ca-certificates/fgtech-root-ca.crt
sudo update-ca-certificates
```

### 🐧 Fedora

```bash
sudo cp fgtech-root-ca.crt /etc/pki/ca-trust/source/anchors/fgtech-root-ca.crt
sudo update-ca-trust extract
```

### 🐧 RHEL, Rocky Linux y AlmaLinux

Idéntico a Fedora (utilizan `update-ca-trust`):

```bash
sudo cp fgtech-root-ca.crt /etc/pki/ca-trust/source/anchors/fgtech-root-ca.crt
sudo update-ca-trust extract
```

### 🐧 Arch Linux

Arch Linux utiliza el almacén gestionado por `p11-kit` y `ca-certificates-utils`:

```bash
# 1. Copia en el directorio de anclas de confianza
sudo cp fgtech-root-ca.crt /etc/ca-certificates/trust-source/anchors/fgtech-root-ca.crt

# 2. Actualización del almacén
sudo update-ca-trust extract

# Alternativa con p11-kit (si está disponible):
sudo trust anchor --store fgtech-root-ca.crt
```

### 🍎 Apple macOS

**Acceso a Llaveros:**

1. Abra **Acceso a Llaveros** → llavero **Sistema** (o *Inicio de sesión*).
2. Arrastre `fgtech-root-ca.crt` al llavero → doble clic en el certificado.
3. Despliegue **Confianza** → **Al usar este certificado** → **Confiar siempre**.

**Línea de comandos** (con `sudo`, para el llavero del sistema):

```bash
sudo security add-trusted-cert -d -r trustRoot \
  -k /Library/Keychains/System.keychain fgtech-root-ca.crt
```

### 📱 Android

1. Copie `fgtech-root-ca.crt` al dispositivo (**formato PEM**, `.crt`).
2. **Ajustes** → **Seguridad** → **Cifrado y credenciales** →
   **Instalar un certificado** → **Certificado de CA**.
3. Confirme la advertencia e indique que confía en él.

> En Android 7+ las aplicaciones pueden ignorar las CA instaladas por el usuario
> a menos que su configuración de seguridad de red lo permita. Consulte la
> documentación del desarrollador de la aplicación.

### 🍏 Apple iOS e iPadOS

1. Transfiera `fgtech-root-ca.crt` al dispositivo (AirDrop, correo o gestor de
   archivos) y ábralo para instalar el **perfil**.
2. **Ajustes** → **General** → **VPN y gestión de dispositivos** → instale el
   perfil descargado.
3. **Ajustes** → **General** → **Información** → **Ajustes de confianza de
   certificados** → active **FG Tech Software Root CA**.

> Es imprescindible completar el paso 3; de lo contrario, el certificado no se
> considerará de confianza.

---


### 🌐 Chrome y Chromium

En Linux, **Chrome y Chromium pueden usar un almacén de confianza propio**
(NSS), independiente del almacén del sistema. Si utiliza el almacén del sistema
(`update-ca-certificates` / `update-ca-trust`), normalmente es suficiente. Si su
distribución no lo propaga, puede importarlo en el almacén NSS del usuario:

> 💡 El instalador automático (`install-linux.sh`, opción `--browsers` o la
> confirmación interactiva) **puede hacerlo por usted** en Chrome/Chromium y
> Firefox.

```bash
# Importación en el almacén NSS del usuario actual (Chrome/Chromium en Linux)
certutil -d sql:$HOME/.pki/nssdb -A -t "C,," -n "FG Tech Software Root CA" \
  -i fgtech-root-ca.crt
```

> El paquete `libnss3-tools` proporciona `certutil`. Requiere consentimiento del
> usuario; **no** modifique perfiles de navegador de forma automática sin
> autorización.

En **Windows y macOS**, Chrome y Chromium utilizan el almacén de confianza del
sistema operativo, por lo que basta con instalar el certificado a nivel de
sistema (véanse las secciones anteriores).

### 🦊 Firefox

Firefox mantiene un **almacén de confianza propio (NSS)** y **no** usa por
defecto el del sistema operativo. Es necesario importar el certificado
manualmente o mediante políticas corporativas:

> 💡 El instalador automático puede configurarlo por usted: en Linux con
> `--browsers` (NSS); en Windows con `-ImportBrowsers` (política `policies.json`).

**Interfaz gráfica:** *Ajustes* → *Privacidad y seguridad* → *Certificados* →
*Ver certificados* → pestaña **Autoridades** → *Importar* → seleccione
`fgtech-root-ca.crt` → marque **Confiar en esta CA para identificar sitios web**.

**Línea de comandos** (por perfil):

```bash
certutil -d sql:$HOME/.mozilla/firefox/<perfil>.default-release \
  -A -t "C,," -n "FG Tech Software Root CA" -i fgtech-root-ca.crt
```

**Mediante políticas corporativas** (`policies.json`): despliegue
`Certificates.Install` apuntando al certificado, o utilice las plantillas ADMX
de Firefox en Windows.

> Nunca modifique los perfiles personales de los navegadores sin el
> consentimiento explícito del usuario.

### 🏢 Active Directory mediante GPO

Para distribuir el certificado a todos los equipos de un dominio Windows:

1. Copie `fgtech-root-ca.cer` (DER) en un recurso compartido accesible por el
   controlador de dominio.
2. Abra **Administración de directivas de grupo** (`gpmc.msc`).
3. Cree o edite una **GPO** vinculada al dominio o a la UO deseada.
4. **Configuración del equipo** → **Directivas** → **Configuración de Windows** →
   **Seguridad** → **Directivas de clave pública** → **Entidades de
   certificación raíz de confianza**.
5. Botón derecho → **Importar** → seleccione `fgtech-root-ca.cer`.
6. Verifique con `gpupdate /force` y compruebe el almacén `Cert:\LocalMachine\Root`.

---


## ✅ Verificación

### 1. Huella digital SHA-256 (certificado X.509)

**OpenSSL** (PEM):

```bash
openssl x509 -in fgtech-root-ca.crt -noout -fingerprint -sha256
```

**OpenSSL** (DER):

```bash
openssl x509 -in fgtech-root-ca.cer -inform DER -noout -fingerprint -sha256
```

Debe coincidir con:

```text
11:79:33:77:5D:6E:E5:E0:93:50:BA:32:43:45:60:BA:15:B4:5E:05:17:63:16:47:E8:2D:E3:7B:0B:BE:16:1C
```

**Windows** (`certutil`):

```cmd
certutil -dump fgtech-root-ca.cer
```

Busque la línea `Cert Hash(sha256)`.

**Windows** (PowerShell):

```powershell
$cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new("fgtech-root-ca.cer")
$sha  = [System.Security.Cryptography.SHA256]::Create()
([System.BitConverter]::ToString($sha.ComputeHash($cert.RawData))).Replace('-','')
```

### 2. Fecha de caducidad

```bash
openssl x509 -in fgtech-root-ca.crt -noout -enddate
```

Debe mostrar `notAfter=Dec  4 05:49:15 2036 GMT` (04/12/2036).

En PowerShell: `$cert.NotAfter`.

### 3. Autoridad emisora (y datos del certificado)

```bash
openssl x509 -in fgtech-root-ca.crt -noout -subject -issuer -serial -dates
```

Debe mostrar `CN=FG Tech Software Root CA` como emisor y asunto (autofirmado) y
el número de serie `2D192E2603C87BAF`.

### 4. Instalación correcta

**Windows** (PowerShell):

```powershell
Get-ChildItem Cert:\LocalMachine\Root |
  Where-Object { $_.Subject -like "*FG Tech Software Root CA*" } |
  Select-Object Subject, NotAfter, Thumbprint
```

**Linux** (comprobación sobre el bundle del sistema):

```bash
openssl crl2pkcs7 -nocrl -certfile /etc/ssl/certs/ca-certificates.crt \
  | openssl pkcs7 -print_certs -noout | grep -A1 "FG Tech Software Root CA"
```

### 5. Cadena de confianza

Verifique un certificado de servidor emitido por la CA usando el certificado
raíz como ancla de confianza:

```bash
openssl s_client -connect servidor.interno:443 -CAfile fgtech-root-ca.crt \
  -servername servidor.interno </dev/null
```

Debe aparecer `Verify return code: 0 (ok)`.

### 6. Funcionamiento de las conexiones HTTPS

```bash
# Fuerza la validación contra nuestra CA
curl --cacert fgtech-root-ca.crt https://servidor.interno/
```

En el navegador, la barra de direcciones debe mostrar el **candado** sin
advertencias de certificado.

---


## 🗑️ Desinstalación

Los scripts de desinstalación eliminan **exclusivamente** el certificado cuya
huella SHA-256 coincide con la de FG Tech Software; nunca eliminan otros
certificados. Si el certificado no está presente, finalizan con éxito
(idempotentes).

### 🪟 Windows (script)

```powershell
# Interactiva, almacén del equipo (administrador)
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\uninstall-windows.ps1"

# Desatendida, almacén del usuario actual
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\uninstall-windows.ps1" -Store CurrentUser -Unattended

# Eliminar también de la configuración de Firefox (desatendido)
powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\uninstall-windows.ps1" -RemoveBrowsers -Unattended
```

### 🐧 Linux (script)

```bash
sudo bash /tmp/uninstall-linux.sh                    # interactiva
sudo bash /tmp/uninstall-linux.sh --yes              # desatendida (sistema)
sudo bash /tmp/uninstall-linux.sh --yes --browsers   # desatendida + navegadores
```

> En modo interactivo se pregunta si desea eliminar también el certificado de los
> navegadores (Chrome/Chromium y Firefox). Con `-RemoveBrowsers` (Windows) o
> `--browsers` (Linux) se hace de forma desatendida.

### 🧰 Desinstalación manual

**Windows** (PowerShell, administrador) — elimine sólo el certificado cuya
huella coincida:

```powershell
Get-ChildItem Cert:\LocalMachine\Root |
  Where-Object {
    $c = $_
    $sha = [System.Security.Cryptography.SHA256]::Create()
    (([System.BitConverter]::ToString($sha.ComputeHash($c.RawData))).Replace('-','')) -eq
      '117933775D6EE5E09350BA32434560BA15B45E0517631647E82DE37B0BBE161C'
  } | Remove-Item
```

**Ubuntu / Debian / Linux Mint:**

```bash
sudo rm -f /usr/local/share/ca-certificates/fgtech-root-ca.crt
sudo update-ca-certificates --fresh
```

**Fedora / RHEL / Rocky / AlmaLinux:**

```bash
sudo rm -f /etc/pki/ca-trust/source/anchors/fgtech-root-ca.crt
sudo update-ca-trust extract
```

**Arch Linux:**

```bash
sudo rm -f /etc/ca-certificates/trust-source/anchors/fgtech-root-ca.crt
sudo update-ca-trust extract
# o bien: sudo trust anchor --remove fgtech-root-ca.crt
```

**macOS:**

```bash
sudo security delete-certificate -c "FG Tech Software Root CA" /Library/Keychains/System.keychain
```

**Navegadores:** elimine el certificado desde el gestor de certificados propio
de Chrome/Chromium (almacén NSS) o de Firefox (*Autoridades* → *Eliminar*).

---


## 🛡️ Seguridad

### Qué implica confiar en una CA privada

Al instalar un certificado raíz en el almacén de **entidades de certificación
raíz de confianza**, el dispositivo aceptará como válidos **todos** los
certificados firmados por esa autoridad, presentes y futuros. Esto implica una
relación de confianza muy fuerte:

- Confiar en la CA equivale a confiar en **quien controla su clave privada**.
- Un certificado raíz comprometido permitiría emitir certificados fraudulentos
  que el dispositivo aceptaría como legítimos.
- Instale este certificado **sólo** si confía en la infraestructura de FG Tech
  Software y en el uso previsto (servicios internos, dispositivos de red, etc.).

### Cómo verificar su autenticidad

- Compruebe siempre la **huella digital SHA-256** mostrada en este documento
  tras la descarga (véase [Verificación](#-verificación)).
- Compare la huella obtenida con la publicada aquí a través de un **canal de
  confianza independiente** (por ejemplo, contacto directo con FG Tech
  Software, documentación firmada o comunicación interna verificada). No
  confíe únicamente en el mismo canal por el que descarga el certificado.
- Los scripts incluyen la huella esperada de forma **estática**; no la
  descargan dinámicamente del mismo origen del certificado, de modo que la
  verificación no puede ser sustituida de forma trivial.

### La clave privada NUNCA se distribuye

- La **clave privada** de la CA reside exclusivamente en el sistema que gestiona
  la autoridad certificadora (MikroTik RouterOS) y está **fuera** de este
  repositorio.
- Este repositorio sólo contiene el **certificado público**. Publicar la clave
  privada destruiría por completo la seguridad de la PKI: cualquiera podría
  emitir certificados válidos en nombre de la organización.
- El archivo `.gitignore` excluye claves privadas, contenedores PKCS#12, CSR y
  copias de seguridad para evitar su publicación accidental.

### Actuación ante un compromiso de la CA

Si sospecha que la **clave privada** de la CA ha sido comprometida:

1. **Desconfíe de inmediato** del certificado raíz: retírelo de todos los
   almacenes de confianza (use los [scripts de desinstalación](#-desinstalación)).
2. **Cree una nueva** autoridad certificadora con una clave nueva.
3. **Reemplace** todos los certificados emitidos por la CA comprometida.
4. **Distribuya** el nuevo certificado raíz por canales verificados y actualice
   la huella publicada en este repositorio.
5. **Investigue** el alcance del incidente y documente las acciones tomadas.

### Recomendaciones

- Descargue siempre por **HTTPS** y **verifique** la huella SHA-256.
- Revise los scripts antes de ejecutarlos; **no** canalice código remoto hacia
  intérpretes (`| bash`, `Invoke-Expression`).
- Mantenga las fechas de validez bajo vigilancia y planifique la renovación
  antes de la caducidad (04/12/2036).
- Restrinja el acceso físico y lógico al sistema que custodia la CA.
- Aplique el **principio de mínimo privilegio** en los equipos que confían en la
  CA.

---

## 🏢 Información corporativa

**FG Tech Software — Infraestructura de Clave Pública (PKI)**

🌐 [https://fgtech.es](https://fgtech.es)

> Documentación mantenida por FG Tech Software. Para cualquier duda sobre la
> autenticidad del certificado o su instalación, contacte por los canales
> oficiales de la organización.

---

*Desarrollado por FG Tech Software.*


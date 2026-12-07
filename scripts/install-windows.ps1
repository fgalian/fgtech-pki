<#
.SYNOPSIS
    Instala el certificado raíz de FG Tech Software (FG Tech Software Root CA)
    en el almacén de entidades de certificación raíz de confianza de Windows.

.DESCRIPTION
    Descarga el certificado público por HTTPS, valida la conexión TLS, verifica
    la huella digital SHA-256 del certificado X.509 contra la huella oficial
    embebida, comprueba que es una CA raíz y que está dentro de su periodo de
    validez, evita duplicados y finalmente lo instala en el almacén indicado.

    Compatible con Windows PowerShell 5.1 y PowerShell 7+ sobre Windows 10,
    Windows 11 y Windows Server.

    Opcionalmente permite importar el certificado en Mozilla Firefox mediante
    una política de empresa (policies.json). Chrome y Edge usan el almacén de
    certificados de Windows, por lo que lo confían automáticamente tras la
    instalación en el sistema.

.PARAMETER Store
    Almacén destino: 'LocalMachine' (equipo, por defecto, requiere ser
    administrador) o 'CurrentUser' (usuario actual).

.PARAMETER Unattended
    Instalación desatendida: no solicita confirmación interactiva.

.PARAMETER Detailed
    Muestra información detallada del certificado y de cada comprobación.

.PARAMETER ImportBrowsers
    Importa también el certificado en Mozilla Firefox (mediante policies.json).
    En modo interactivo se pregunta igualmente si no se especifica este parámetro.
    Requiere privilegios de administrador.

.PARAMETER CertificateUrl
    URL alternativa de descarga (debe ser HTTPS).

.EXAMPLE
    .\install-windows.ps1
    Instalación interactiva en el almacén del equipo (requiere elevación).

.EXAMPLE
    .\install-windows.ps1 -Store CurrentUser -Unattended
    Instalación desatendida sólo para el usuario actual.

.NOTES
    Proyecto    : fgtech-pki
    Versión     : 0.2
    Fecha       : 20261207
    Programador : Francisco Javier Sánchez Galián
    Web         : https://fgtech.es
    Códigos de salida:
        0 Éxito (o ya estaba instalado)
        1 Error genérico
        2 Privilegios insuficientes (se requiere administrador)
        3 Huella digital no válida / certificado ilegible
        4 El certificado no es una CA raíz
        5 Certificado fuera de su periodo de validez
        6 Error de descarga / red / TLS
        7 Cancelado por el usuario
#>
[CmdletBinding()]
param(
    [ValidateSet('LocalMachine', 'CurrentUser')]
    [string]$Store = 'LocalMachine',

    [switch]$Unattended,

    [switch]$Detailed,

    [switch]$ImportBrowsers,

    [string]$CertificateUrl = 'https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/fgtech-root-ca.cer'
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# -----------------------------------------------------------------------------
#  Constantes (huella embebida: NO se descarga dinámicamente)
# -----------------------------------------------------------------------------
$script:ExpectedFingerprint = '117933775D6EE5E09350BA32434560BA15B45E0517631647E82DE37B0BBE161C'
$script:ExpectedSubjectCN   = 'FG Tech Software Root CA'

# Códigos de salida
$script:ExitOk           = 0
$script:ExitGeneric      = 1
$script:ExitNoAdmin      = 2
$script:ExitBadCert      = 3
$script:ExitNotCa        = 4
$script:ExitNotValid     = 5
$script:ExitDownload     = 6
$script:ExitCancelled    = 7

# -----------------------------------------------------------------------------
#  Funciones de presentación (mensajes en español)
# -----------------------------------------------------------------------------
function Write-Banner {
    Write-Host ''
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host '  Instalador del certificado raíz de FG Tech Software' -ForegroundColor Cyan
    Write-Host '  FG Tech Software Root CA  ·  https://fgtech.es' -ForegroundColor Cyan
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host ''
}
function Write-Step { param([string]$Message) Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Info { param([string]$Message) Write-Host "    $Message" -ForegroundColor Gray }
function Write-Ok   { param([string]$Message) Write-Host "[ OK ] $Message" -ForegroundColor Green }
function Write-Warn { param([string]$Message) Write-Host "[AVISO] $Message" -ForegroundColor Yellow }
function Write-Err  { param([string]$Message) Write-Host "[ERROR] $Message" -ForegroundColor Red }

# Lanza una excepción que transporta el código de salida deseado.
function Fail {
    param([int]$Code, [string]$Message)
    $ex = [System.Exception]::new($Message)
    $ex.Data['ExitCode'] = $Code
    throw $ex
}

# -----------------------------------------------------------------------------
#  Funciones auxiliares
# -----------------------------------------------------------------------------
# Devuelve la extensión X.509 con el OID indicado, o $null si no existe.
function Get-CertExtension {
    param(
        [System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,
        [string]$Oid
    )
    foreach ($ext in $Certificate.Extensions) {
        if ($ext.Oid.Value -eq $Oid) { return $ext }
    }
    return $null
}

# Calcula la huella digital SHA-256 del certificado X.509 (sobre sus datos DER).
function Get-Sha256Fingerprint {
    param([System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($Certificate.RawData)
        return ([System.BitConverter]::ToString($hash)).Replace('-', '')
    }
    finally {
        $sha.Dispose()
    }
}

# Indica si el proceso se ejecuta con privilegios de administrador.
function Test-IsAdmin {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [System.Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Muestra un resumen del certificado (modo detallado).
function Show-CertificateDetails {
    param([System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)
    Write-Info "Asunto (Subject) : $($Certificate.Subject)"
    Write-Info "Emisor (Issuer)  : $($Certificate.Issuer)"
    Write-Info "Número de serie  : $($Certificate.SerialNumber)"
    Write-Info "Válido desde     : $($Certificate.NotBefore.ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss')) UTC"
    Write-Info "Válido hasta     : $($Certificate.NotAfter.ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss')) UTC"
    Write-Info "Firma            : $($Certificate.SignatureAlgorithm.FriendlyName)"
    Write-Info "Huella SHA-256   : $(Get-Sha256Fingerprint -Certificate $Certificate)"
}

# -----------------------------------------------------------------------------
#  Importación opcional en navegadores (Firefox vía política de empresa).
#  Chrome y Edge usan el almacén de certificados de Windows y no requieren acción.
# -----------------------------------------------------------------------------
# Devuelve el directorio de instalación de Firefox, o $null si no se encuentra.
function Get-FirefoxInstallDir {
    $candidates = @()
    foreach ($reg in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\firefox.exe',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\firefox.exe'
    )) {
        try {
            $exe = (Get-ItemProperty -Path $reg -ErrorAction Stop).'(default)'
            if ($exe) { $candidates += (Split-Path -Parent $exe) }
        }
        catch { }
    }
    $candidates += (Join-Path $env:ProgramFiles 'Mozilla Firefox')
    if (${env:ProgramFiles(x86)}) { $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Mozilla Firefox') }
    foreach ($dir in $candidates) {
        if ($dir -and (Test-Path (Join-Path $dir 'firefox.exe'))) { return $dir }
    }
    return $null
}

# Escribe el certificado en formato PEM (UTF-8 sin BOM).
function Export-CertificatePem {
    param(
        [System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,
        [string]$Path
    )
    $b64 = [Convert]::ToBase64String($Certificate.RawData)
    $lines = @('-----BEGIN CERTIFICATE-----')
    for ($i = 0; $i -lt $b64.Length; $i += 64) {
        $len = [Math]::Min(64, $b64.Length - $i)
        $lines += $b64.Substring($i, $len)
    }
    $lines += '-----END CERTIFICATE-----'
    $content = ($lines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText($Path, $content, [System.Text.UTF8Encoding]::new($false))
}

# Crea/actualiza distribution\policies.json de Firefox con Certificates.Install.
function Set-FirefoxPolicy {
    param([string]$FirefoxDir, [string]$CertPemPath)
    $distDir = Join-Path $FirefoxDir 'distribution'
    if (-not (Test-Path $distDir)) { New-Item -ItemType Directory -Path $distDir -Force | Out-Null }
    $policyFile = Join-Path $distDir 'policies.json'

    $doc = $null
    if (Test-Path $policyFile) {
        try { $doc = Get-Content -LiteralPath $policyFile -Raw | ConvertFrom-Json } catch { $doc = $null }
    }
    if ($null -eq $doc) { $doc = [pscustomobject]@{} }
    if (-not ($doc.PSObject.Properties.Name -contains 'policies')) {
        $doc | Add-Member -NotePropertyName 'policies' -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    if (-not ($doc.policies.PSObject.Properties.Name -contains 'Certificates')) {
        $doc.policies | Add-Member -NotePropertyName 'Certificates' -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    $install = @()
    if ($doc.policies.Certificates.PSObject.Properties.Name -contains 'Install') {
        $install = @($doc.policies.Certificates.Install)
    }
    if (-not ($install -contains $CertPemPath)) { $install += $CertPemPath }
    $doc.policies.Certificates | Add-Member -NotePropertyName 'Install' -NotePropertyValue $install -Force

    $json = $doc | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($policyFile, $json, [System.Text.UTF8Encoding]::new($false))
}

# Importa el certificado en los navegadores (según flag/prompt).
function Invoke-BrowserImport {
    param([System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)

    Write-Step 'Navegadores'
    Write-Info 'Chrome y Edge usan el almacén de certificados de Windows: ya confían en este certificado.'

    $do = $false
    if ($ImportBrowsers) { $do = $true }
    elseif ($Unattended) {
        Write-Info 'Firefox no modificado (use -ImportBrowsers para configurarlo en modo desatendido).'
        return
    }
    else {
        $resp = Read-Host '¿Desea importar el certificado en Mozilla Firefox? (S/N)'
        if ($resp -match '^(s|si|sí|y|yes)$') { $do = $true }
    }
    if (-not $do) { return }

    $ffDir = Get-FirefoxInstallDir
    if (-not $ffDir) { Write-Warn 'No se detectó Mozilla Firefox instalado; se omite.'; return }
    if (-not (Test-IsAdmin)) {
        Write-Warn 'La configuración de Firefox requiere privilegios de administrador; se omite.'
        return
    }

    try {
        $pkiDir = Join-Path $env:ProgramData 'FG Tech Software\PKI'
        if (-not (Test-Path $pkiDir)) { New-Item -ItemType Directory -Path $pkiDir -Force | Out-Null }
        $pemPath = Join-Path $pkiDir 'fgtech-root-ca.crt'
        Export-CertificatePem -Certificate $Certificate -Path $pemPath
        Set-FirefoxPolicy -FirefoxDir $ffDir -CertPemPath $pemPath
        Write-Ok "Firefox configurado para confiar en el certificado (política en $(Join-Path $ffDir 'distribution\policies.json'))."
        Write-Info 'El certificado se aplicará al reiniciar Firefox.'
    }
    catch {
        Write-Warn "No se pudo configurar Firefox: $($_.Exception.Message)"
    }
}


# -----------------------------------------------------------------------------
#  Programa principal
# -----------------------------------------------------------------------------
Write-Banner
$exitCode = $script:ExitOk
$tempFile = $null

try {
    # -------------------------------------------------------------------------
    #  Comprobación de privilegios (sólo para el almacén del equipo)
    # -------------------------------------------------------------------------
    if ($Store -eq 'LocalMachine') {
        Write-Step 'Comprobando privilegios de administrador...'
        if (-not (Test-IsAdmin)) {
            Fail $script:ExitNoAdmin "Se requieren privilegios de administrador para instalar en el almacén del equipo (LocalMachine). Ejecute PowerShell como administrador o use -Store CurrentUser."
        }
        Write-Ok 'Privilegios de administrador verificados.'
    }
    else {
        Write-Info 'Almacén seleccionado: CurrentUser (no requiere administrador).'
    }

    # -------------------------------------------------------------------------
    #  Descarga con validación TLS (sin desactivar la verificación del certificado)
    # -------------------------------------------------------------------------
    Write-Step 'Descargando el certificado desde GitHub (HTTPS)...'
    if ($CertificateUrl -notmatch '^https://') {
        Fail $script:ExitDownload "La URL debe usar HTTPS: $CertificateUrl"
    }
    # Forzar TLS 1.2+ (PowerShell 5.1 puede usar TLS 1.0 por defecto).
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $tempFile = Join-Path ([System.IO.Path]::GetTempPath()) ("fgtech-root-ca-" + [Guid]::NewGuid().ToString('N') + '.cer')
    try {
        Invoke-WebRequest -Uri $CertificateUrl -OutFile $tempFile -UseBasicParsing -MaximumRedirection 5
    }
    catch {
        Fail $script:ExitDownload "Error al descargar el certificado (conexión TLS o red): $($_.Exception.Message)"
    }
    if (-not (Test-Path $tempFile) -or (Get-Item $tempFile).Length -eq 0) {
        Fail $script:ExitDownload 'El archivo descargado está vacío o no existe.'
    }
    Write-Ok 'Descarga completada.'


    # -------------------------------------------------------------------------
    #  Carga y verificación 1: huella digital SHA-256 del certificado X.509
    # -------------------------------------------------------------------------
    Write-Step 'Verificando la huella digital SHA-256 del certificado...'
    try {
        $cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($tempFile)
    }
    catch {
        Fail $script:ExitBadCert "El archivo descargado no es un certificado X.509 válido: $($_.Exception.Message)"
    }
    $actualFp = Get-Sha256Fingerprint -Certificate $cert
    # (Diferenciamos la huella del certificado X.509 del hash SHA-256 del archivo:
    #  el archivo .cer está codificado en DER, por lo que coincide, pero se calcula
    #  siempre sobre RawData para garantizar la corrección en cualquier formato.)
    if ($Detailed) {
        $fileHash = (Get-FileHash -Path $tempFile -Algorithm SHA256).Hash.ToUpper()
        Write-Info "Hash SHA-256 del archivo : $fileHash"
        Write-Info "Huella X.509 (sobre DER) : $actualFp"
    }
    if ($actualFp -ne $script:ExpectedFingerprint) {
        Fail $script:ExitBadCert "La huella digital NO coincide.`n        esperada: $($script:ExpectedFingerprint)`n        obtenida: $actualFp"
    }
    Write-Ok 'Huella digital verificada correctamente.'

    # -------------------------------------------------------------------------
    #  Verificación 2: es una autoridad certificadora raíz (self-signed, CA:TRUE)
    # -------------------------------------------------------------------------
    Write-Step 'Comprobando que el certificado es una CA raíz...'
    if ($cert.Subject -ne $cert.Issuer) {
        Fail $script:ExitNotCa 'El certificado no es autofirmado (Subject distinto de Issuer).'
    }
    $bcExt = Get-CertExtension -Certificate $cert -Oid '2.5.29.19'
    if ($null -eq $bcExt) {
        Fail $script:ExitNotCa 'El certificado no declara Basic Constraints (CA:TRUE).'
    }
    $bc = [System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]$bcExt
    if (-not $bc.CertificateAuthority) {
        Fail $script:ExitNotCa 'El certificado no está marcado como autoridad certificadora (CA=FALSE).'
    }
    $kuExt = Get-CertExtension -Certificate $cert -Oid '2.5.29.15'
    if ($null -eq $kuExt) {
        Fail $script:ExitNotCa 'El certificado no declara Key Usage.'
    }
    $ku = [System.Security.Cryptography.X509Certificates.X509KeyUsageExtension]$kuExt
    if (-not ($ku.KeyUsages -band [System.Security.Cryptography.X509Certificates.X509KeyUsageFlags]::KeyCertSign)) {
        Fail $script:ExitNotCa 'El certificado no permite la firma de certificados (Key Usage sin Certificate Sign).'
    }
    Write-Ok 'El certificado es una autoridad certificadora raíz válida.'

    # -------------------------------------------------------------------------
    #  Verificación 3: periodo de validez
    # -------------------------------------------------------------------------
    Write-Step 'Verificando el periodo de validez...'
    $now = Get-Date
    if ($now -lt $cert.NotBefore.ToLocalTime()) {
        Fail $script:ExitNotValid "El certificado aún no es válido (NotBefore: $($cert.NotBefore))."
    }
    if ($now -gt $cert.NotAfter.ToLocalTime()) {
        Fail $script:ExitNotValid "El certificado ha caducado (NotAfter: $($cert.NotAfter))."
    }
    Write-Ok "Periodo de validez correcto (vigente hasta $($cert.NotAfter.ToString('yyyy-MM-dd')))."

    if ($Detailed) {
        Write-Step 'Detalles del certificado:'
        Show-CertificateDetails -Certificate $cert
    }


    # -------------------------------------------------------------------------
    #  Detección de instalación previa (idempotencia)
    # -------------------------------------------------------------------------
    Write-Step 'Comprobando si el certificado ya está instalado...'
    $storePath = "Cert:\$Store\Root"
    $existing = Get-ChildItem -Path $storePath -ErrorAction SilentlyContinue |
        Where-Object { $_.Thumbprint -eq $cert.Thumbprint }
    if ($existing) {
        Write-Ok "El certificado ya está instalado en $storePath. No se realizan cambios."
        # Aun así, permitir configurar el navegador Firefox si procede.
        Invoke-BrowserImport -Certificate $cert
        $exitCode = $script:ExitOk
        return
    }
    Write-Info 'El certificado no estaba instalado previamente.'

    # -------------------------------------------------------------------------
    #  Confirmación del usuario (salvo instalación desatendida)
    # -------------------------------------------------------------------------
    if (-not $Unattended) {
        $resp = Read-Host "¿Desea instalar el certificado raíz de FG Tech Software en $storePath? (S/N)"
        if ($resp -notmatch '^(s|si|sí|y|yes)$') {
            Fail $script:ExitCancelled 'Instalación cancelada por el usuario.'
        }
    }

    # -------------------------------------------------------------------------
    #  Instalación en el almacén de entidades de certificación raíz
    # -------------------------------------------------------------------------
    Write-Step "Instalando el certificado en $storePath..."
    $x509Store = [System.Security.Cryptography.X509Certificates.X509Store]::new(
        'Root', [System.Security.Cryptography.X509Certificates.StoreLocation]$Store)
    try {
        $x509Store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
        $x509Store.Add($cert)
    }
    catch {
        Fail $script:ExitGeneric "No se pudo agregar el certificado al almacén: $($_.Exception.Message)"
    }
    finally {
        $x509Store.Close()
    }
    Write-Ok 'Certificado agregado al almacén.'

    # -------------------------------------------------------------------------
    #  Verificación final de la instalación
    # -------------------------------------------------------------------------
    Write-Step 'Verificando la instalación...'
    $installed = Get-ChildItem -Path $storePath -ErrorAction SilentlyContinue |
        Where-Object { $_.Thumbprint -eq $cert.Thumbprint }
    if (-not $installed) {
        Fail $script:ExitGeneric 'La verificación posterior a la instalación ha fallado: el certificado no está presente.'
    }
    Write-Ok 'Instalación verificada correctamente.'

    # Importación opcional en navegadores (Firefox vía política; Chrome/Edge ya cubiertos)
    Invoke-BrowserImport -Certificate $cert

    Write-Host ''
    Write-Host 'Instalación completada con éxito.' -ForegroundColor Green
    Write-Info "Certificado : $($script:ExpectedSubjectCN)"
    Write-Info "Huella      : $($script:ExpectedFingerprint)"
    Write-Info "Almacén     : $storePath"
    $exitCode = $script:ExitOk
}
catch {
    Write-Err $_.Exception.Message
    $code = $_.Exception.Data['ExitCode']
    if ($null -ne $code) { $exitCode = [int]$code } else { $exitCode = $script:ExitGeneric }
}
finally {
    # Eliminación de archivos temporales en cualquier caso
    if ($tempFile -and (Test-Path -LiteralPath $tempFile)) {
        Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
    }
}

exit $exitCode


﻿<#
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

.PARAMETER TestUrl
    URL HTTPS opcional para comprobar la conexión con la validación TLS activa.
.PARAMETER Version
    Muestra la versión del instalador.
.PARAMETER Help
    Muestra la ayuda completa.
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
    Versión     : 0.3
    Fecha       : 20261208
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
        9 Error de configuración de navegadores
       10 Error en la prueba HTTPS
#>
[CmdletBinding()]
param(
    [ValidateSet('LocalMachine', 'CurrentUser')]
    [string]$Store = 'LocalMachine',

    [switch]$Unattended,

    [switch]$Detailed,

    [switch]$ImportBrowsers,

    [string]$TestUrl,

    [switch]$Version,

    [switch]$Help,

    [string]$CertificateUrl = 'https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/fgtech-root-ca.cer'
)

if ($Version) { Write-Output 'install-windows.ps1 0.3'; exit 0 }
if ($Help) { Get-Help -Full $MyInvocation.MyCommand.Path; exit 0 }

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
$script:ExitBrowser      = 9
$script:ExitTls          = 10
$script:BrowserResult    = 'No solicitado'
$script:SystemResult     = 'No verificado'
$script:TlsResult        = 'No solicitado' 

# -----------------------------------------------------------------------------
#  Funciones de presentación (mensajes en español)
# -----------------------------------------------------------------------------
function Write-Banner {
    Write-Host ''
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host '  Instalador del certificado raíz de FG Tech Software' -ForegroundColor Cyan
    Write-Host '  Versión 0.3 · FG Tech Software Root CA · https://fgtech.es' -ForegroundColor Cyan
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

# Verifica la autofirma mediante CryptoAPI, sin instalar previamente la CA.
function Test-RootSignature {
    param([System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)
    if (-not ('FgtechPki.NativeCrypto' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace FgtechPki {
    public static class NativeCrypto {
        [DllImport("crypt32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool CryptVerifyCertificateSignatureEx(
            IntPtr provider, uint encoding, uint subjectType, IntPtr subject,
            uint issuerType, IntPtr issuer, uint flags, IntPtr extra);
    }
}
'@
    }
    # X509_ASN_ENCODING=1, SUBJECT_CERT=2, ISSUER_CERT=2.
    return [FgtechPki.NativeCrypto]::CryptVerifyCertificateSignatureEx(
        [IntPtr]::Zero, 1, 2, $Certificate.Handle, 2, $Certificate.Handle,
        0, [IntPtr]::Zero)
}

function Assert-NotDisallowed {
    param([System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)
    foreach ($location in @('LocalMachine', 'CurrentUser')) {
        foreach ($blocked in @(Get-ChildItem -LiteralPath "Cert:\$location\Disallowed" -ErrorAction Stop)) {
            if ((Get-Sha256Fingerprint $blocked) -eq $script:ExpectedFingerprint) {
                Fail $script:ExitBadCert "La CA figura en Cert:\$location\Disallowed. No se modificará ese almacén."
            }
        }
    }
}

function Assert-EffectiveTrust {
    param([System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)
    $chain = [System.Security.Cryptography.X509Certificates.X509Chain]::new(($Store -eq 'LocalMachine'))
    try {
        # La CA privada no necesita consultar revocación para esta prueba local.
        $chain.ChainPolicy.RevocationMode = [System.Security.Cryptography.X509Certificates.X509RevocationMode]::NoCheck
        if (-not $chain.Build($Certificate)) {
            $detail = ($chain.ChainStatus | ForEach-Object { $_.StatusInformation.Trim() }) -join '; '
            Fail $script:ExitGeneric "Windows no reconoce la CA como confiable: $detail"
        }
        $root = $chain.ChainElements[$chain.ChainElements.Count - 1].Certificate
        if ((Get-Sha256Fingerprint $root) -ne $script:ExpectedFingerprint) {
            Fail $script:ExitGeneric 'La cadena termina en una CA diferente de la esperada.'
        }
    }
    finally { $chain.Dispose() }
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
        try { $doc = Get-Content -LiteralPath $policyFile -Raw | ConvertFrom-Json -ErrorAction Stop } catch { throw "policies.json existente ilegible; se conserva sin cambios: $($_.Exception.Message)" }
        if ($null -eq $doc -or $doc -isnot [pscustomobject]) { throw 'policies.json existente no contiene un objeto JSON válido.' }
    }
    if ($null -eq $doc) { $doc = [pscustomobject]@{} }
    if (-not ($null -ne $doc.PSObject.Properties['policies'])) {
        $doc | Add-Member -NotePropertyName 'policies' -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    if ($doc.policies -isnot [pscustomobject]) { throw 'La propiedad policies no es un objeto JSON válido.' }
    if (-not ($null -ne $doc.policies.PSObject.Properties['Certificates'])) {
        $doc.policies | Add-Member -NotePropertyName 'Certificates' -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    if ($doc.policies.Certificates -isnot [pscustomobject]) { throw 'Certificates no es un objeto JSON válido.' }
    $install = @()
    if ($null -ne $doc.policies.Certificates.PSObject.Properties['Install']) {
        $install = @($doc.policies.Certificates.Install)
    }
    if (-not ($install -contains $CertPemPath)) { $install += $CertPemPath }
    $doc.policies.Certificates | Add-Member -NotePropertyName 'Install' -NotePropertyValue $install -Force

    $json = $doc | ConvertTo-Json -Depth 100
    $tempPolicy = Join-Path $distDir ('.fgtech-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [System.IO.File]::WriteAllText($tempPolicy, $json, [System.Text.UTF8Encoding]::new($false))
        if (Test-Path -LiteralPath $policyFile) {
            $backup = $policyFile + '.fgtech-' + [Guid]::NewGuid().ToString('N') + '.bak'
            [System.IO.File]::Replace($tempPolicy, $policyFile, $backup)
            Write-Info "Copia de seguridad de políticas: $backup"
        } else {
            [System.IO.File]::Move($tempPolicy, $policyFile)
        }
        $check = Get-Content -LiteralPath $policyFile -Raw | ConvertFrom-Json -ErrorAction Stop
        if (@($check.policies.Certificates.Install) -notcontains $CertPemPath) {
            throw 'La política escrita no contiene la ruta del certificado.'
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempPolicy) { Remove-Item -LiteralPath $tempPolicy -Force }
    }
}

# Importa el certificado en los navegadores (según flag/prompt).
function Invoke-BrowserImport {
    param([System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate)

    Write-Step 'Navegadores'
    Write-Info 'Chrome y Edge usan las CA locales de Windows; la conexión real depende también del certificado del servidor y las políticas del navegador.'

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
    if (-not $ffDir) { $script:BrowserResult = 'Omitido: Firefox no detectado'; Write-Warn $script:BrowserResult; return }
    if (-not (Test-IsAdmin)) {
        $script:BrowserResult = 'Error: se requieren privilegios de administrador'
        Fail $script:ExitBrowser $script:BrowserResult
    }

    try {
        $pkiDir = Join-Path $env:ProgramData 'FG Tech Software\PKI'
        if (-not (Test-Path $pkiDir)) { New-Item -ItemType Directory -Path $pkiDir -Force | Out-Null }
        $pemPath = Join-Path $pkiDir 'fgtech-root-ca.crt'
        Export-CertificatePem -Certificate $Certificate -Path $pemPath
        Set-FirefoxPolicy -FirefoxDir $ffDir -CertPemPath $pemPath
        Write-Ok "Firefox configurado para confiar en el certificado (política en $(Join-Path $ffDir 'distribution\policies.json'))."
        $script:BrowserResult = 'Política escrita y verificada; pendiente de aplicación en Firefox'
        Write-Info 'Reinicie Firefox y compruebe about:policies y el gestor de certificados.'
    }
    catch {
        $script:BrowserResult = "Error: $($_.Exception.Message)"
        Fail $script:ExitBrowser "No se pudo configurar Firefox: $($_.Exception.Message)"
    }
}


# -----------------------------------------------------------------------------
#  Programa principal
# -----------------------------------------------------------------------------
Write-Banner
$exitCode = $script:ExitOk
$tempFile = $null
$cert = $null
$oldTls = [Net.ServicePointManager]::SecurityProtocol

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
    if ($PSVersionTable.PSVersion.Major -eq 5) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    }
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
    if ($cert.GetNameInfo([System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false) -ne $script:ExpectedSubjectCN) {
        Fail $script:ExitNotCa 'Common Name distinto del esperado.'
    }
    if (-not (Test-RootSignature $cert)) { Fail $script:ExitNotCa 'La autofirma criptográfica no es válida.' }
    Write-Ok 'CA raíz y autofirma criptográfica verificadas.'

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
    Assert-NotDisallowed $cert
    $storePath = "Cert:\$Store\Root"
    $existing = Get-ChildItem -Path $storePath -ErrorAction Stop |
        Where-Object { (Get-Sha256Fingerprint $_) -eq $script:ExpectedFingerprint }
    if ($existing) {
        Write-Ok "El certificado ya está instalado en $storePath. Se verificará igualmente."
    } else {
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
    } # Fin de instalación nueva


    # -------------------------------------------------------------------------
    #  Verificación final de la instalación
    # -------------------------------------------------------------------------
    Write-Step 'Verificando la instalación...'
    $installed = Get-ChildItem -Path $storePath -ErrorAction Stop |
        Where-Object { (Get-Sha256Fingerprint $_) -eq $script:ExpectedFingerprint }
    if (-not $installed) {
        Fail $script:ExitGeneric 'La verificación posterior a la instalación ha fallado: el certificado no está presente.'
    }
    Assert-EffectiveTrust $cert
    $script:SystemResult = 'Verificado'
    Write-Ok 'Instalación y confianza efectiva de Windows verificadas.'

    # Importación opcional en navegadores (Firefox vía política; Chrome/Edge ya cubiertos)
    Invoke-BrowserImport -Certificate $cert

    if ($TestUrl) {
        Write-Step "Probando HTTPS: $TestUrl"
        try {
            $uri = [Uri]$TestUrl
            if (-not $uri.IsAbsoluteUri -or $uri.Scheme -ne 'https') { throw 'La URL de prueba debe utilizar HTTPS.' }
            # No desactiva la validación TLS. No sigue redirecciones.
            $request = [Net.HttpWebRequest]::Create($uri)
            $request.Method = 'GET'
            $request.AllowAutoRedirect = $false
            $request.Timeout = 15000
            $request.ReadWriteTimeout = 15000
            $response = $null
            try { $response = $request.GetResponse() }
            catch [Net.WebException] {
                if ($_.Exception.Status -ne [Net.WebExceptionStatus]::ProtocolError -or $null -eq $_.Exception.Response) { throw }
                $response = $_.Exception.Response
            }
            try {
                $script:TlsResult = "TLS verificado; HTTP $([int]$response.StatusCode)"
                Write-Ok $script:TlsResult
            } finally { if ($null -ne $response) { $response.Dispose() } }
        } catch {
            $script:TlsResult = "Error: $($_.Exception.Message)"
            Fail $script:ExitTls $script:TlsResult
        }
    }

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
    Write-Host ''
    Write-Host '================ RESUMEN DE INSTALACIÓN ================' -ForegroundColor Cyan
    Write-Info "Sistema   : $script:SystemResult"
    Write-Info "Firefox   : $script:BrowserResult"
    Write-Info "Prueba TLS: $script:TlsResult"
    Write-Info "Código de salida: $exitCode"
    if ($null -ne $cert) { $cert.Dispose() }
    [Net.ServicePointManager]::SecurityProtocol = $oldTls
    # Eliminación de archivos temporales en cualquier caso
    if ($tempFile -and (Test-Path -LiteralPath $tempFile)) {
        Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
    }
}

exit $exitCode

<#
.SYNOPSIS
    Desinstala el certificado raíz de FG Tech Software (FG Tech Software Root CA)
    del almacén de entidades de certificación raíz de confianza de Windows.

.DESCRIPTION
    Localiza el certificado EXCLUSIVAMENTE por su huella digital SHA-256 (calculada
    a partir de sus datos DER) y lo elimina del almacén indicado. Nunca elimina ni
    modifica otros certificados, aunque compartan el mismo nombre.

    Compatible con Windows PowerShell 5.1 y PowerShell 7+.

.PARAMETER Store
    Almacén a limpiar: 'LocalMachine' (equipo, por defecto, requiere ser
    administrador) o 'CurrentUser' (usuario actual).

.PARAMETER Unattended
    Desinstalación desatendida: no solicita confirmación interactiva.

.PARAMETER Detailed
    Muestra información detallada de cada certificado encontrado.

.EXAMPLE
    .\uninstall-windows.ps1
    Desinstalación interactiva del almacén del equipo (requiere elevación).

.EXAMPLE
    .\uninstall-windows.ps1 -Store CurrentUser -Unattended
    Desinstalación desatendida del almacén del usuario actual.

.NOTES
    Proyecto    : fgtech-pki
    Versión     : 0.1
    Fecha       : 20261207
    Programador : Francisco Javier Sánchez Galián
    Web         : https://fgtech.es
    Códigos de salida:
        0 Éxito (o no estaba instalado)
        1 Error genérico
        2 Privilegios insuficientes (se requiere administrador)
        7 Cancelado por el usuario
#>
[CmdletBinding()]
param(
    [ValidateSet('LocalMachine', 'CurrentUser')]
    [string]$Store = 'LocalMachine',

    [switch]$Unattended,

    [switch]$Detailed
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# -----------------------------------------------------------------------------
#  Constantes (huella embebida)
# -----------------------------------------------------------------------------
$script:ExpectedFingerprint = '117933775D6EE5E09350BA32434560BA15B45E0517631647E82DE37B0BBE161C'
$script:ExpectedSubjectCN   = 'FG Tech Software Root CA'

$script:ExitOk        = 0
$script:ExitGeneric   = 1
$script:ExitNoAdmin   = 2
$script:ExitCancelled = 7

# -----------------------------------------------------------------------------
#  Funciones auxiliares
# -----------------------------------------------------------------------------
function Write-Banner {
    Write-Host ''
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host '  Desinstalador del certificado raíz de FG Tech Software' -ForegroundColor Cyan
    Write-Host '  FG Tech Software Root CA  ·  https://fgtech.es' -ForegroundColor Cyan
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host ''
}
function Write-Step { param([string]$Message) Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Info { param([string]$Message) Write-Host "    $Message" -ForegroundColor Gray }
function Write-Ok   { param([string]$Message) Write-Host "[ OK ] $Message" -ForegroundColor Green }
function Write-Warn { param([string]$Message) Write-Host "[AVISO] $Message" -ForegroundColor Yellow }
function Write-Err  { param([string]$Message) Write-Host "[ERROR] $Message" -ForegroundColor Red }

function Fail {
    param([int]$Code, [string]$Message)
    $ex = [System.Exception]::new($Message)
    $ex.Data['ExitCode'] = $Code
    throw $ex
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


# -----------------------------------------------------------------------------
#  Programa principal
# -----------------------------------------------------------------------------
Write-Banner
$exitCode = $script:ExitOk

try {
    # -------------------------------------------------------------------------
    #  Comprobación de privilegios (sólo para el almacén del equipo)
    # -------------------------------------------------------------------------
    if ($Store -eq 'LocalMachine') {
        Write-Step 'Comprobando privilegios de administrador...'
        if (-not (Test-IsAdmin)) {
            Fail $script:ExitNoAdmin 'Se requieren privilegios de administrador para modificar el almacén del equipo (LocalMachine). Ejecute PowerShell como administrador o use -Store CurrentUser.'
        }
        Write-Ok 'Privilegios de administrador verificados.'
    }
    else {
        Write-Info 'Almacén seleccionado: CurrentUser (no requiere administrador).'
    }

    # -------------------------------------------------------------------------
    #  Localización del certificado por huella SHA-256 (nunca por nombre)
    # -------------------------------------------------------------------------
    Write-Step 'Buscando el certificado raíz de FG Tech Software...'
    $storePath = "Cert:\$Store\Root"
    $foundCerts = @()
    foreach ($item in (Get-ChildItem -Path $storePath -ErrorAction SilentlyContinue)) {
        $fp = $null
        try { $fp = Get-Sha256Fingerprint -Certificate $item } catch { $fp = $null }
        if ($fp -eq $script:ExpectedFingerprint) {
            $foundCerts += $item
            if ($Detailed) {
                Write-Info "Encontrado: $($item.Subject)"
                Write-Info "Huella SHA-256: $fp"
            }
        }
    }

    if ($foundCerts.Count -eq 0) {
        Write-Ok "El certificado no está instalado en $storePath. No hay nada que desinstalar."
        $exitCode = $script:ExitOk
        return
    }
    Write-Ok "Encontrado $($foundCerts.Count) certificado(s) coincidente(s) en $storePath."

    # -------------------------------------------------------------------------
    #  Confirmación del usuario (salvo desinstalación desatendida)
    # -------------------------------------------------------------------------
    if (-not $Unattended) {
        $resp = Read-Host "¿Desea eliminar el certificado raíz de FG Tech Software de $storePath? (S/N)"
        if ($resp -notmatch '^(s|si|sí|y|yes)$') {
            Fail $script:ExitCancelled 'Desinstalación cancelada por el usuario.'
        }
    }

    # -------------------------------------------------------------------------
    #  Eliminación EXCLUSIVA de los certificados coincidentes
    # -------------------------------------------------------------------------
    Write-Step 'Eliminando el certificado...'
    foreach ($entry in $foundCerts) {
        try {
            Remove-Item -LiteralPath $entry.PSPath -Force -ErrorAction Stop
        }
        catch {
            Fail $script:ExitGeneric "No se pudo eliminar el certificado: $($_.Exception.Message)"
        }
    }
    Write-Ok 'Certificado eliminado del almacén.'

    # -------------------------------------------------------------------------
    #  Verificación final
    # -------------------------------------------------------------------------
    Write-Step 'Verificando la desinstalación...'
    $remaining = 0
    foreach ($item in (Get-ChildItem -Path $storePath -ErrorAction SilentlyContinue)) {
        $fp = $null
        try { $fp = Get-Sha256Fingerprint -Certificate $item } catch { $fp = $null }
        if ($fp -eq $script:ExpectedFingerprint) { $remaining++ }
    }
    if ($remaining -gt 0) {
        Fail $script:ExitGeneric 'La verificación ha fallado: el certificado sigue presente en el almacén.'
    }
    Write-Ok 'Desinstalación verificada correctamente.'

    Write-Host ''
    Write-Host 'Desinstalación completada con éxito.' -ForegroundColor Green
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

exit $exitCode


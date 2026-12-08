#!/usr/bin/env bash
#
# =============================================================================
#  install-linux.sh
#  Instalación del certificado raíz de FG Tech Software
#  (FG Tech Software Root CA)
# -----------------------------------------------------------------------------
#  Proyecto    : fgtech-pki
#  Versión     : 0.3
#  Fecha       : 20261208
#  Programador : Francisco Javier Sánchez Galián
#  Web         : https://fgtech.es
#  Licencia    : Uso libre para la distribución del certificado público.
# -----------------------------------------------------------------------------
#  Distribuciones soportadas:
#    - Debian / Ubuntu / Linux Mint
#    - Fedora / RHEL / Rocky / AlmaLinux
#    - Arch Linux / Manjaro
#    - openSUSE / SLES
#
#  Navegadores soportados:
#    - Google Chrome / Chromium
#    - Firefox
#    - Instalaciones nativas, Snap y Flatpak (rutas conocidas)
#    - Almacenes NSS tradicionales y Chromium 146+
#
#  Este script NO instala claves privadas.
#  Este script NO desactiva la validación TLS.
# =============================================================================

set -euo pipefail

# -----------------------------------------------------------------------------
# Constantes
# -----------------------------------------------------------------------------

readonly SCRIPT_VERSION="0.3"

CERT_URL="https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/fgtech-root-ca.crt"

readonly CERT_NAME="fgtech-root-ca"
readonly EXPECTED_CN="FG Tech Software Root CA"
readonly BROWSER_CERT_NICK="FG Tech Software Root CA"

readonly EXPECTED_FP="117933775d6ee5e09350ba32434560ba15b45e0517631647e82de37b0bbe161c"

# -----------------------------------------------------------------------------
# Códigos de salida
# -----------------------------------------------------------------------------

readonly EXIT_OK=0
readonly EXIT_GENERIC=1
readonly EXIT_NO_ROOT=2
readonly EXIT_BAD_CERT=3
readonly EXIT_NOT_CA=4
readonly EXIT_NOT_VALID=5
readonly EXIT_DOWNLOAD=6
readonly EXIT_CANCELLED=7
readonly EXIT_MISSING_DEP=8
readonly EXIT_BROWSER_ERROR=9
readonly EXIT_TLS_ERROR=10

# -----------------------------------------------------------------------------
# Variables de ejecución
# -----------------------------------------------------------------------------

ASSUME_YES=0
IMPORT_BROWSERS=0
INSTALL_DEPS=0

TARGET_USER=""
TARGET_HOME=""
TARGET_USER_OVERRIDE=""
TEST_URL=""

TMP_FILE=""
BACKUP_FILE=""

SYSTEM_OK=0
BROWSER_OK=0
BROWSER_FAILED=0
BROWSER_SKIPPED=0
BROWSER_REQUESTED=0

TLS_FAILED=0

declare -a BROWSER_RESULTS=()
declare -A PROCESSED_NSS=()

# -----------------------------------------------------------------------------
# Colores
# -----------------------------------------------------------------------------

if [ -t 1 ]; then
    C_RESET=$'\033[0m'
    C_BLUE=$'\033[1;34m'
    C_GREEN=$'\033[1;32m'
    C_YELLOW=$'\033[1;33m'
    C_RED=$'\033[1;31m'
else
    C_RESET=''
    C_BLUE=''
    C_GREEN=''
    C_YELLOW=''
    C_RED=''
fi

log_step() {
    printf '\n%s==>%s %s\n' "$C_BLUE" "$C_RESET" "$1"
}

log_info() {
    printf '    %s\n' "$1"
}

log_ok() {
    printf '%s[ OK ]%s %s\n' "$C_GREEN" "$C_RESET" "$1"
}

log_warn() {
    printf '%s[AVISO]%s %s\n' "$C_YELLOW" "$C_RESET" "$1"
}

log_err() {
    printf '%s[ERROR]%s %s\n' "$C_RED" "$C_RESET" "$1" >&2
}

die() {
    local code="$1"
    shift

    log_err "$*"
    exit "$code"
}

# -----------------------------------------------------------------------------
# Limpieza
# -----------------------------------------------------------------------------

cleanup() {
    if [ -n "$TMP_FILE" ]; then
        rm -f -- "$TMP_FILE" || true
    fi

    if [ -n "$BACKUP_FILE" ]; then
        rm -f -- "$BACKUP_FILE" || true
    fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# -----------------------------------------------------------------------------
# Ayuda
# -----------------------------------------------------------------------------

usage() {
    cat <<EOF
FG Tech Software - Instalador de certificado raíz
Versión: ${SCRIPT_VERSION}

Uso:
    sudo ./install-linux.sh [OPCIONES]

Opciones:

    -y, --yes
        Instalación desatendida.

    -b, --browsers
        Instala también el certificado en los almacenes NSS
        de Chrome, Chromium y Firefox.

    --install-deps
        Instala automáticamente las dependencias necesarias.

    --user USUARIO
        Usuario cuyos navegadores deben configurarse.

    --url URL
        URL HTTPS alternativa del certificado raíz.
        La huella SHA-256 debe seguir coincidiendo.

    --test-url URL
        Comprueba una conexión HTTPS después de instalar.

    -v, --version
        Muestra la versión.

    -h, --help
        Muestra esta ayuda.

Ejemplos:

    sudo ./install-linux.sh

    sudo ./install-linux.sh --yes

    sudo ./install-linux.sh --yes --browsers

    sudo ./install-linux.sh --yes --browsers --install-deps

    sudo ./install-linux.sh --yes --browsers --user fran

    sudo ./install-linux.sh --yes --browsers --install-deps \
        --test-url https://nube.lan/

Códigos de salida:

     0  Instalación correcta
     1  Error general
     2  Se requieren privilegios de root
     3  Certificado incorrecto
     4  Certificado no válido como CA raíz
     5  Certificado fuera del periodo de validez
     6  Error de descarga
     7  Instalación cancelada
     8  Dependencias no disponibles
     9  Error de importación en navegadores
    10  Error en la prueba HTTPS

EOF
}

# -----------------------------------------------------------------------------
# Procesamiento de argumentos
# -----------------------------------------------------------------------------

while [ "$#" -gt 0 ]; do
    case "$1" in
        -y|--yes)
            ASSUME_YES=1
            ;;

        -b|--browsers)
            IMPORT_BROWSERS=1
            ;;

        --install-deps)
            INSTALL_DEPS=1
            ;;

        --user)
            [ "$#" -ge 2 ] || die "$EXIT_GENERIC" \
                "Debe indicar un usuario."

            TARGET_USER_OVERRIDE="$2"
            shift
            ;;

        --url)
            [ "$#" -ge 2 ] || die "$EXIT_GENERIC" \
                "Debe indicar una URL."

            CERT_URL="$2"
            shift
            ;;

        --test-url)
            [ "$#" -ge 2 ] || die "$EXIT_GENERIC" \
                "Debe indicar una URL de prueba."

            TEST_URL="$2"
            shift
            ;;

        -v|--version)
            echo "install-linux.sh ${SCRIPT_VERSION}"
            exit "$EXIT_OK"
            ;;

        -h|--help)
            usage
            exit "$EXIT_OK"
            ;;

        *)
            die "$EXIT_GENERIC" "Opción desconocida: $1"
            ;;
    esac

    shift
done

# -----------------------------------------------------------------------------
# Validación inicial
# -----------------------------------------------------------------------------

[ "$(id -u)" -eq 0 ] || die "$EXIT_NO_ROOT" \
    "Ejecute el script mediante sudo."

[[ "$CERT_URL" == https://* ]] || die "$EXIT_GENERIC" \
    "La URL del certificado debe utilizar HTTPS."

if [ -n "$TEST_URL" ]; then
    [[ "$TEST_URL" == https://* ]] || die "$EXIT_GENERIC" \
        "La URL de prueba debe utilizar HTTPS."
fi

printf '\n'
printf '============================================================\n'
printf ' FG Tech Software - Instalador de certificado raíz\n'
printf ' Versión: %s\n' "$SCRIPT_VERSION"
printf '============================================================\n'

# -----------------------------------------------------------------------------
# Confirmaciones
# -----------------------------------------------------------------------------

confirm() {
    local question="$1"
    local reply=""

    printf '%s%s [s/N]: %s' \
        "$C_YELLOW" "$question" "$C_RESET"

    if [ -r /dev/tty ] && [ -t 0 ]; then
        read -r reply </dev/tty || reply=""
    else
        read -r reply || reply=""
    fi

    case "$reply" in
        s|S|si|Si|SI|sí|Sí|y|Y|yes|YES)
            return 0
            ;;

        *)
            return 1
            ;;
    esac
}

# -----------------------------------------------------------------------------
# Detección de la distribución
# -----------------------------------------------------------------------------

log_step "Detectando distribución Linux..."

[ -r /etc/os-release ] || die "$EXIT_GENERIC" \
    "No se puede leer /etc/os-release."

# shellcheck disable=SC1091
. /etc/os-release

DISTRO_ID="${ID:-desconocido}"
DISTRO_LIKE="${ID_LIKE:-}"

FAMILY=""

log_info "Distribución: ${PRETTY_NAME:-$DISTRO_ID}"

for token in $DISTRO_ID $DISTRO_LIKE; do
    case "$token" in
        debian|ubuntu|linuxmint|pop|elementary|zorin)
            FAMILY="debian"
            break
            ;;

        fedora|rhel|centos|rocky|almalinux|ol|amzn)
            FAMILY="rhel"
            break
            ;;

        arch|archarm|manjaro|endeavouros|garuda)
            FAMILY="arch"
            break
            ;;

        suse|opensuse*|sles)
            FAMILY="suse"
            break
            ;;
    esac
done

case "$FAMILY" in
    debian)
        CERT_DEST="/usr/local/share/ca-certificates/${CERT_NAME}.crt"
        SYSTEM_BUNDLE="/etc/ssl/certs/ca-certificates.crt"

        UPDATE_CMD=(update-ca-certificates)

        SYSTEM_PACKAGES=(ca-certificates openssl curl)
        NSS_PACKAGE="libnss3-tools"
        ;;

    rhel)
        CERT_DEST="/etc/pki/ca-trust/source/anchors/${CERT_NAME}.crt"
        SYSTEM_BUNDLE="/etc/pki/tls/certs/ca-bundle.crt"

        UPDATE_CMD=(update-ca-trust extract)

        SYSTEM_PACKAGES=(ca-certificates openssl curl)
        NSS_PACKAGE="nss-tools"
        ;;

    arch)
        CERT_DEST="/etc/ca-certificates/trust-source/anchors/${CERT_NAME}.crt"
        SYSTEM_BUNDLE="/etc/ssl/certs/ca-certificates.crt"

        UPDATE_CMD=(update-ca-trust extract)

        SYSTEM_PACKAGES=(ca-certificates ca-certificates-utils openssl curl)
        NSS_PACKAGE="nss"
        ;;

    suse)
        CERT_DEST="/etc/pki/trust/anchors/${CERT_NAME}.crt"
        SYSTEM_BUNDLE="/etc/ssl/ca-bundle.pem"

        UPDATE_CMD=(update-ca-certificates)

        SYSTEM_PACKAGES=(ca-certificates openssl curl)
        NSS_PACKAGE="mozilla-nss-tools"
        ;;

    *)
        die "$EXIT_GENERIC" \
            "Distribución no soportada: ${DISTRO_ID}"
        ;;
esac

log_info "Familia: ${FAMILY}"
log_info "Certificado destino: ${CERT_DEST}"
log_info "Almacén del sistema: ${SYSTEM_BUNDLE}"

# -----------------------------------------------------------------------------
# Instalación de paquetes
# -----------------------------------------------------------------------------

install_packages() {
    log_step "Instalando dependencias: $*"

    case "$FAMILY" in
        debian)
            apt-get update &&
                apt-get install -y "$@"
            ;;

        rhel)
            if command -v dnf >/dev/null 2>&1; then
                dnf install -y "$@"
            else
                yum install -y "$@"
            fi
            ;;

        arch)
            pacman -S --needed --noconfirm "$@"
            ;;

        suse)
            zypper --non-interactive install "$@"
            ;;
    esac
}

# -----------------------------------------------------------------------------
# Dependencias del sistema
# -----------------------------------------------------------------------------

log_step "Comprobando dependencias del sistema..."

NEED_SYSTEM_DEPS=0

if ! command -v openssl >/dev/null 2>&1; then
    NEED_SYSTEM_DEPS=1
fi

if ! command -v curl >/dev/null 2>&1 &&
   ! command -v wget >/dev/null 2>&1; then
    NEED_SYSTEM_DEPS=1
fi

if ! command -v "${UPDATE_CMD[0]}" >/dev/null 2>&1; then
    NEED_SYSTEM_DEPS=1
fi

if [ -n "$TEST_URL" ] &&
   ! command -v curl >/dev/null 2>&1; then
    NEED_SYSTEM_DEPS=1
fi

if [ "$NEED_SYSTEM_DEPS" -eq 1 ]; then
    if [ "$INSTALL_DEPS" -eq 1 ]; then
        install_packages "${SYSTEM_PACKAGES[@]}" ||
            die "$EXIT_MISSING_DEP" \
                "No se pudieron instalar las dependencias."
    else
        die "$EXIT_MISSING_DEP" \
            "Faltan dependencias. Ejecute con --install-deps."
    fi
fi

command -v openssl >/dev/null 2>&1 ||
    die "$EXIT_MISSING_DEP" "No se encuentra openssl."

command -v "${UPDATE_CMD[0]}" >/dev/null 2>&1 ||
    die "$EXIT_MISSING_DEP" "No se encuentra ${UPDATE_CMD[0]}."

if [ -n "$TEST_URL" ]; then
    command -v curl >/dev/null 2>&1 ||
        die "$EXIT_MISSING_DEP" "La prueba HTTPS requiere curl."
fi

if command -v curl >/dev/null 2>&1; then
    DOWNLOADER="curl"
elif command -v wget >/dev/null 2>&1; then
    DOWNLOADER="wget"
else
    die "$EXIT_MISSING_DEP" "No se encuentra curl ni wget."
fi

log_ok "Dependencias del sistema disponibles."

# -----------------------------------------------------------------------------
# Resolución del usuario de escritorio
# -----------------------------------------------------------------------------

resolve_target_user() {
    TARGET_USER="${TARGET_USER_OVERRIDE:-${SUDO_USER:-}}"

    if [ -n "$TARGET_USER_OVERRIDE" ]; then
        if ! id "$TARGET_USER_OVERRIDE" >/dev/null 2>&1 ||
           [ "$(id -u "$TARGET_USER_OVERRIDE")" -eq 0 ]; then
            return 1
        fi
    fi

    if [ -z "$TARGET_USER" ] ||
       [ "$TARGET_USER" = "root" ]; then

        if command -v loginctl >/dev/null 2>&1; then
            TARGET_USER="$(
                loginctl list-sessions --no-legend 2>/dev/null |
                    awk '$3 != "root" && !found {
                        print $3
                        found=1
                    }' || true
            )"
        fi
    fi

    if [ -z "$TARGET_USER" ] ||
       [ "$TARGET_USER" = "root" ]; then

        TARGET_USER="$(
            who 2>/dev/null |
                awk '$1 != "root" && !found {
                    print $1
                    found=1
                }' || true
        )"
    fi

    if [ -z "$TARGET_USER" ] ||
       [ "$TARGET_USER" = "root" ]; then
        return 1
    fi

    id "$TARGET_USER" >/dev/null 2>&1 || return 1

    [ "$(id -u "$TARGET_USER")" -ne 0 ] || return 1

    TARGET_HOME="$(
        getent passwd "$TARGET_USER" |
            cut -d: -f6
    )"

    [ -n "$TARGET_HOME" ] || return 1
    [ -d "$TARGET_HOME" ] || return 1

    return 0
}

run_as_target() {
    if command -v runuser >/dev/null 2>&1; then
        runuser -u "$TARGET_USER" -- \
            env HOME="$TARGET_HOME" "$@"

    elif command -v sudo >/dev/null 2>&1; then
        sudo -u "$TARGET_USER" -H -- "$@"

    else
        log_err "No se encuentra runuser ni sudo."
        return 1
    fi
}

# -----------------------------------------------------------------------------
# Cálculo de huellas digitales
# -----------------------------------------------------------------------------

certificate_fingerprint() {
    openssl x509 \
        -in "$1" \
        -noout \
        -fingerprint \
        -sha256 |
        sed -e 's/^.*=//' -e 's/://g' |
        tr 'A-F' 'a-f'
}

# -----------------------------------------------------------------------------
# Descarga del certificado
# -----------------------------------------------------------------------------

log_step "Descargando certificado raíz..."

log_info "URL: ${CERT_URL}"

TMP_FILE="$(mktemp /tmp/fgtech-root-ca.XXXXXXXX.crt)"

if [ "$DOWNLOADER" = "curl" ]; then
    curl \
        --proto '=https' \
        --proto-redir '=https' \
        --tlsv1.2 \
        --fail \
        --show-error \
        --location \
        --retry 3 \
        --connect-timeout 15 \
        --max-time 120 \
        --output "$TMP_FILE" \
        "$CERT_URL" ||
        die "$EXIT_DOWNLOAD" "Error descargando el certificado."
else
    wget \
        --https-only \
        --timeout=30 \
        --tries=3 \
        --max-redirect=3 \
        -O "$TMP_FILE" \
        "$CERT_URL" ||
        die "$EXIT_DOWNLOAD" "Error descargando el certificado."
fi

[ -s "$TMP_FILE" ] ||
    die "$EXIT_DOWNLOAD" "El certificado descargado está vacío."

log_ok "Descarga completada."

# -----------------------------------------------------------------------------
# Validación de la huella SHA-256
# -----------------------------------------------------------------------------

log_step "Verificando huella digital SHA-256..."

ACTUAL_FP="$(certificate_fingerprint "$TMP_FILE")" ||
    die "$EXIT_BAD_CERT" "El fichero no es un certificado válido."

log_info "Esperada: ${EXPECTED_FP}"
log_info "Obtenida: ${ACTUAL_FP}"

if [ "$ACTUAL_FP" != "$EXPECTED_FP" ]; then
    die "$EXIT_BAD_CERT" \
        "La huella digital del certificado NO coincide."
fi

log_ok "Huella digital correcta."

# -----------------------------------------------------------------------------
# Validación de la autoridad certificadora
# -----------------------------------------------------------------------------

log_step "Comprobando que el certificado es una CA raíz..."

CERT_TEXT="$(
    openssl x509 -in "$TMP_FILE" -noout -text
)" || die "$EXIT_BAD_CERT" \
    "No se pudo interpretar el certificado."

SUBJECT="$(
    openssl x509 -in "$TMP_FILE" -noout \
        -subject -nameopt RFC2253 |
        sed 's/^subject=//'
)"

ISSUER="$(
    openssl x509 -in "$TMP_FILE" -noout \
        -issuer -nameopt RFC2253 |
        sed 's/^issuer=//'
)"

[ "$SUBJECT" = "$ISSUER" ] ||
    die "$EXIT_NOT_CA" "Subject e Issuer no coinciden."

case "$SUBJECT" in
    *"CN=${EXPECTED_CN}"*)
        log_ok "Common Name correcto."
        ;;

    *)
        die "$EXIT_NOT_CA" \
            "Common Name distinto del esperado."
        ;;
esac

if ! grep -q "CA:TRUE" <<< "$CERT_TEXT"; then
    die "$EXIT_NOT_CA" \
        "El certificado no tiene Basic Constraints CA:TRUE."
fi

if ! grep -q "Certificate Sign" <<< "$CERT_TEXT"; then
    die "$EXIT_NOT_CA" \
        "El certificado no permite firmar otros certificados."
fi

# -----------------------------------------------------------------------------
# Validación del periodo de vigencia
# -----------------------------------------------------------------------------

log_step "Comprobando periodo de validez..."

NOT_BEFORE="$(
    openssl x509 -in "$TMP_FILE" -noout -startdate |
        sed 's/^notBefore=//'
)"

NOT_AFTER="$(
    openssl x509 -in "$TMP_FILE" -noout -enddate |
        sed 's/^notAfter=//'
)"

START_EPOCH="$(date -d "$NOT_BEFORE" +%s)" ||
    die "$EXIT_NOT_VALID" "No se pudo interpretar notBefore."

NOW_EPOCH="$(date +%s)"

if [ "$NOW_EPOCH" -lt "$START_EPOCH" ]; then
    die "$EXIT_NOT_VALID" \
        "El certificado todavía no es válido."
fi

openssl x509 -in "$TMP_FILE" -noout -checkend 0 ||
    die "$EXIT_NOT_VALID" "El certificado ha caducado."

log_info "Válido desde: ${NOT_BEFORE}"
log_info "Válido hasta: ${NOT_AFTER}"

log_ok "Periodo de validez correcto."

# -----------------------------------------------------------------------------
# Verificación criptográfica de la autofirma
# -----------------------------------------------------------------------------

log_step "Verificando la firma criptográfica de la CA..."

openssl verify \
    -check_ss_sig \
    -CAfile "$TMP_FILE" \
    "$TMP_FILE" ||
    die "$EXIT_NOT_CA" \
        "La firma criptográfica de la CA no es válida."

log_ok "Firma criptográfica correcta."

# -----------------------------------------------------------------------------
# Confirmación de instalación
# -----------------------------------------------------------------------------

if [ "$ASSUME_YES" -ne 1 ]; then
    if ! confirm "¿Desea instalar el certificado raíz?"; then
        die "$EXIT_CANCELLED" "Instalación cancelada."
    fi
fi

# -----------------------------------------------------------------------------
# Instalación en el almacén del sistema
# -----------------------------------------------------------------------------

log_step "Instalando certificado en el sistema..."

EXISTING_FP=""

if [ -f "$CERT_DEST" ]; then
    EXISTING_FP="$(
        certificate_fingerprint "$CERT_DEST" 2>/dev/null ||
            true
    )"

    BACKUP_FILE="$(mktemp /tmp/fgtech-ca-backup.XXXXXXXX.crt)"

    cp -p -- "$CERT_DEST" "$BACKUP_FILE" ||
        die "$EXIT_GENERIC" \
            "No se pudo guardar una copia del certificado anterior."

    if [ "$EXISTING_FP" = "$EXPECTED_FP" ]; then
        log_info "El certificado ya existe y su huella es correcta."
        log_info "Se actualizará igualmente el almacén de confianza."
    else
        log_warn "Existe un certificado anterior con distinta huella."
        log_warn "Se sustituirá por el certificado verificado."
    fi
fi

restore_previous_certificate() {
    log_warn "Restaurando estado anterior..."

    if [ -n "$BACKUP_FILE" ] && [ -f "$BACKUP_FILE" ]; then
        if ! cp -p -- "$BACKUP_FILE" "$CERT_DEST"; then
            log_err "No se pudo restaurar el certificado anterior."
            return 1
        fi
    else
        rm -f -- "$CERT_DEST" || return 1
    fi

    if ! "${UPDATE_CMD[@]}"; then
        log_err "No se pudo restaurar el almacén de confianza."
        return 1
    fi

    return 0
}

install -D -m 0644 "$TMP_FILE" "$CERT_DEST" ||
    die "$EXIT_GENERIC" "No se pudo copiar el certificado."

log_ok "Certificado copiado a ${CERT_DEST}."

# -----------------------------------------------------------------------------
# Actualización del almacén del sistema
# -----------------------------------------------------------------------------

log_step "Actualizando almacén de confianza..."

log_info "Comando: ${UPDATE_CMD[*]}"

if ! "${UPDATE_CMD[@]}"; then
    restore_previous_certificate || true

    die "$EXIT_GENERIC" \
        "No se pudo actualizar el almacén del sistema."
fi

log_ok "Almacén de confianza actualizado."

# -----------------------------------------------------------------------------
# Verificación efectiva del almacén del sistema
# -----------------------------------------------------------------------------

log_step "Verificando la instalación efectiva..."

INSTALLED_FP="$(
    certificate_fingerprint "$CERT_DEST"
)" || INSTALLED_FP=""

if [ "$INSTALLED_FP" != "$EXPECTED_FP" ]; then
    restore_previous_certificate || true

    die "$EXIT_GENERIC" \
        "La huella del certificado instalado es incorrecta."
fi

if [ ! -r "$SYSTEM_BUNDLE" ]; then
    restore_previous_certificate || true

    die "$EXIT_GENERIC" \
        "No se encuentra el almacén ${SYSTEM_BUNDLE}."
fi

if ! openssl verify \
    -check_ss_sig \
    -CAfile "$SYSTEM_BUNDLE" \
    "$TMP_FILE"; then

    restore_previous_certificate || true

    die "$EXIT_GENERIC" \
        "El certificado no es reconocido por el almacén del sistema."
fi

SYSTEM_OK=1

log_ok "El sistema operativo reconoce el certificado raíz."

# -----------------------------------------------------------------------------
# Registro de resultados de navegadores
# -----------------------------------------------------------------------------

browser_success() {
    BROWSER_OK=$((BROWSER_OK + 1))

    BROWSER_RESULTS+=("[ OK ] $1")

    log_ok "$1"
}

browser_failure() {
    BROWSER_FAILED=$((BROWSER_FAILED + 1))

    BROWSER_RESULTS+=("[ERROR] $1")

    log_err "$1"
}

browser_skip() {
    BROWSER_SKIPPED=$((BROWSER_SKIPPED + 1))

    BROWSER_RESULTS+=("[OMITIDO] $1")

    log_warn "$1"
}

# -----------------------------------------------------------------------------
# Importación y verificación en una base NSS
# -----------------------------------------------------------------------------

nss_add_cert() {
    local dbspec="$1"
    local label="$2"

    local result=""
    local installed_fp=""
    local trust_flags=""
    local existing_pem=""
    local canonical_path=""
    local db_path="${dbspec#*:}"

    canonical_path="$(realpath -e "$db_path" 2>/dev/null ||
        printf '%s' "$db_path")"

    # Evitar procesar dos veces la misma base NSS.
    if [ -n "${PROCESSED_NSS[$canonical_path]:-}" ]; then
        return 0
    fi

    PROCESSED_NSS["$canonical_path"]=1

    log_step "Importando en ${label}..."

    log_info "Base NSS: ${dbspec}"

    # Comprobar si existe un certificado con el mismo alias.
    if existing_pem="$(
        run_as_target certutil \
            -d "$dbspec" \
            -L \
            -n "$BROWSER_CERT_NICK" \
            -a 2>/dev/null
    )"; then

        installed_fp="$(
            printf '%s\n' "$existing_pem" |
                openssl x509 -noout -fingerprint -sha256 |
                sed -e 's/^.*=//' -e 's/://g' |
                tr 'A-F' 'a-f'
        )" || installed_fp=""

        if [ "$installed_fp" = "$EXPECTED_FP" ]; then
            log_info "El certificado ya existe en esta base NSS."

            # Restablecer explícitamente la confianza SSL.
            if ! result="$(
                run_as_target certutil \
                    -d "$dbspec" \
                    -M \
                    -n "$BROWSER_CERT_NICK" \
                    -t "C,," 2>&1
            )"; then

                log_err "$result"
                browser_failure "${label}: no se pudo actualizar la confianza."
                return 1
            fi
        else
            # No eliminar automáticamente otro certificado:
            # podría corresponder a una CA anterior aún necesaria.
            browser_failure \
                "${label}: existe el mismo alias con distinta huella."

            log_err "Revise el certificado anterior manualmente."
            return 1
        fi
    else
        # Importación de un nuevo certificado.
        if ! result="$(
            run_as_target certutil \
                -d "$dbspec" \
                -A \
                -n "$BROWSER_CERT_NICK" \
                -t "C,," \
                -i "$TMP_FILE" 2>&1
        )"; then

            log_err "$result"
            browser_failure "${label}: error de importación."
            return 1
        fi
    fi

    # Exportar el certificado recién instalado para verificarlo.
    if ! existing_pem="$(
        run_as_target certutil \
            -d "$dbspec" \
            -L \
            -n "$BROWSER_CERT_NICK" \
            -a
    )"; then

        browser_failure \
            "${label}: no se puede recuperar el certificado instalado."

        return 1
    fi

    installed_fp="$(
        printf '%s\n' "$existing_pem" |
            openssl x509 -noout -fingerprint -sha256 |
            sed -e 's/^.*=//' -e 's/://g' |
            tr 'A-F' 'a-f'
    )" || installed_fp=""

    if [ "$installed_fp" != "$EXPECTED_FP" ]; then
        browser_failure \
            "${label}: la huella instalada no coincide."

        return 1
    fi

    # Comprobar los indicadores de confianza NSS.
    trust_flags="$(
        run_as_target certutil -d "$dbspec" -L |
            awk -v nick="$BROWSER_CERT_NICK" '
                index($0, nick) == 1 {
                    line=$0
                    sub(/^[[:space:]]+/, "", line)
                    sub(/[[:space:]]+$/, "", line)
                    n=split(line, fields, /[[:space:]]+/)
                    print fields[n]
                }
            '
    )" || trust_flags=""

    # El indicador C en la primera sección significa
    # CA de confianza para certificados SSL de servidor.
    local ssl_flags="${trust_flags%%,*}"

    if [[ "$ssl_flags" != *C* ]]; then
        browser_failure \
            "${label}: el certificado no tiene confianza SSL."

        return 1
    fi

    log_info "Huella verificada: ${installed_fp}"
    log_info "Confianza NSS: ${trust_flags}"

    browser_success "${label}: certificado importado y verificado."

    return 0
}

# -----------------------------------------------------------------------------
# Creación de una base NSS
# -----------------------------------------------------------------------------

create_nss_database() {
    local path="$1"
    local label="$2"
    local result=""

    log_info "Creando base NSS: ${path}"

    if ! run_as_target mkdir -p -- "$path"; then
        browser_failure \
            "${label}: no se pudo crear el directorio NSS."

        return 1
    fi

    if ! result="$(
        run_as_target certutil \
            -d "sql:${path}" \
            -N \
            --empty-password 2>&1
    )"; then

        log_err "$result"

        browser_failure \
            "${label}: no se pudo inicializar la base NSS."

        return 1
    fi

    if [ ! -f "${path}/cert9.db" ]; then
        browser_failure \
            "${label}: no se ha creado cert9.db."

        return 1
    fi

    return 0
}

# -----------------------------------------------------------------------------
# Importación Chrome / Chromium nativos
# -----------------------------------------------------------------------------

import_chromium_native() {
    local old_path="${TARGET_HOME}/.pki/nssdb"
    local new_path="${TARGET_HOME}/.local/share/pki/nssdb"

    local browser=""
    local version_output=""
    local major_version=0
    local destination=""
    local found=0
    local candidate_version=""

    # Detectar navegadores nativos conocidos.
    for browser in \
        google-chrome \
        google-chrome-stable \
        chromium \
        chromium-browser
    do
        if command -v "$browser" >/dev/null 2>&1; then

            # Evitar tratar como nativo un ejecutable de /snap/bin.
            if [[ "$(command -v "$browser")" == /snap/bin/* ]]; then
                continue
            fi

            version_output="$(
                run_as_target "$browser" --version 2>/dev/null ||
                    true
            )"

            if [[ "$version_output" =~ ([0-9]+)\. ]]; then
                candidate_version="${BASH_REMATCH[1]}"

                if [ "$candidate_version" -gt "$major_version" ]; then
                    major_version="$candidate_version"
                fi
            fi

            log_info "Navegador detectado: ${version_output:-$browser}"
        fi
    done

    # Importar en todas las bases nativas existentes.
    if [ -f "${old_path}/cert9.db" ]; then
        found=1

        nss_add_cert \
            "sql:${old_path}" \
            "Chrome/Chromium NSS tradicional" || true
    fi

    if [ -f "${new_path}/cert9.db" ]; then
        found=1

        nss_add_cert \
            "sql:${new_path}" \
            "Chrome/Chromium NSS moderno" || true
    fi

    # Si existe alguna base, no crear otras innecesariamente.
    if [ "$found" -eq 1 ]; then
        return 0
    fi

    # Si no se conoce ningún navegador nativo, no crear una base.
    if [ "$major_version" -eq 0 ]; then
        log_info "No se detectó Chrome/Chromium nativo con versión conocida."
        return 0
    fi

    # Chromium 146+ utiliza por defecto la nueva ubicación.
    if [ "$major_version" -ge 146 ]; then
        destination="$new_path"
    else
        destination="$old_path"
    fi

    if create_nss_database "$destination" "Chrome/Chromium"; then
        nss_add_cert \
            "sql:${destination}" \
            "Chrome/Chromium" || true
    fi
}

# -----------------------------------------------------------------------------
# Importación Chrome / Chromium Snap y Flatpak
# -----------------------------------------------------------------------------

import_chromium_sandboxed() {
    local path=""

    local -a paths=(
        "${TARGET_HOME}/snap/chromium/current/.pki/nssdb"
        "${TARGET_HOME}/snap/chromium/common/.pki/nssdb"
        "${TARGET_HOME}/snap/chromium/current/.local/share/pki/nssdb"
        "${TARGET_HOME}/snap/chromium/common/.local/share/pki/nssdb"

        "${TARGET_HOME}/.var/app/org.chromium.Chromium/.pki/nssdb"
        "${TARGET_HOME}/.var/app/org.chromium.Chromium/.local/share/pki/nssdb"
        "${TARGET_HOME}/.var/app/org.chromium.Chromium/data/pki/nssdb"

        "${TARGET_HOME}/.var/app/com.google.Chrome/.pki/nssdb"
        "${TARGET_HOME}/.var/app/com.google.Chrome/.local/share/pki/nssdb"
        "${TARGET_HOME}/.var/app/com.google.Chrome/data/pki/nssdb"
    )

    for path in "${paths[@]}"; do
        if [ -f "${path}/cert9.db" ]; then
            nss_add_cert \
                "sql:${path}" \
                "Chrome/Chromium Snap o Flatpak (${path})" ||
                true
        fi
    done
}

# -----------------------------------------------------------------------------
# Importación Firefox
# -----------------------------------------------------------------------------

import_firefox() {
    local ff_dir=""
    local prof=""
    local found=0
    local profile_name=""

    local -a firefox_paths=(
        "${TARGET_HOME}/.mozilla/firefox"
        "${TARGET_HOME}/snap/firefox/common/.mozilla/firefox"
        "${TARGET_HOME}/snap/firefox/current/.mozilla/firefox"
        "${TARGET_HOME}/.var/app/org.mozilla.firefox/.mozilla/firefox"
    )

    for ff_dir in "${firefox_paths[@]}"; do

        [ -d "$ff_dir" ] || continue

        # Busca bases NSS existentes, incluso en perfiles
        # ubicados en subdirectorios.
        while IFS= read -r -d '' db_file; do

            prof="$(dirname "$db_file")"
            profile_name="$(basename "$prof")"

            if [ -f "${prof}/cert9.db" ]; then
                found=1

                nss_add_cert \
                    "sql:${prof}" \
                    "Firefox (${profile_name})" || true

            elif [ -f "${prof}/cert8.db" ]; then
                found=1

                nss_add_cert \
                    "dbm:${prof}" \
                    "Firefox NSS antiguo (${profile_name})" || true
            fi

        done < <(
            run_as_target find "$ff_dir" \
                -maxdepth 4 \
                -type f \
                \( -name cert9.db -o -name cert8.db \) \
                -print0
        )
    done

    if [ "$found" -eq 0 ]; then
        log_info "No se encontraron perfiles NSS de Firefox."
        log_info "Si acaba de instalar Firefox, ábralo primero."
    fi
}

# -----------------------------------------------------------------------------
# Importación general en navegadores
# -----------------------------------------------------------------------------

import_browsers() {

    BROWSER_REQUESTED=1

    log_step "Preparando importación en navegadores..."

    if ! resolve_target_user; then
        browser_failure "No se pudo determinar el usuario de escritorio."

        log_info "Utilice la opción --user USUARIO."
        return 1
    fi

    log_info "Usuario: ${TARGET_USER}"
    log_info "Directorio HOME: ${TARGET_HOME}"

    if ! command -v certutil >/dev/null 2>&1; then
        log_warn "No se encuentra certutil."

        if [ "$INSTALL_DEPS" -eq 1 ]; then

            if ! install_packages "$NSS_PACKAGE"; then
                browser_failure \
                    "No se pudo instalar ${NSS_PACKAGE}."

                return 1
            fi

        elif [ "$ASSUME_YES" -eq 0 ]; then

            if confirm "¿Desea instalar ${NSS_PACKAGE}?"; then
                if ! install_packages "$NSS_PACKAGE"; then
                    browser_failure \
                        "No se pudo instalar ${NSS_PACKAGE}."

                    return 1
                fi
            fi
        fi
    fi

    if ! command -v certutil >/dev/null 2>&1; then
        browser_failure \
            "Falta certutil. Instale el paquete ${NSS_PACKAGE}."

        return 1
    fi

    # El fichero solo contiene el certificado PÚBLICO.
    # El usuario de escritorio necesita permiso de lectura.
    if ! chmod 0644 "$TMP_FILE"; then
        browser_failure \
            "No se pudieron establecer permisos del certificado temporal."

        return 1
    fi

    import_chromium_native
    import_chromium_sandboxed
    import_firefox

    if [ "$BROWSER_OK" -eq 0 ] &&
       [ "$BROWSER_FAILED" -eq 0 ]; then

        browser_skip \
            "No se encontró ningún almacén NSS de navegador."

        return 1
    fi

    return 0
}

# -----------------------------------------------------------------------------
# Decidir si se importan los navegadores
# -----------------------------------------------------------------------------

if [ "$IMPORT_BROWSERS" -eq 1 ]; then

    import_browsers || true

elif [ "$ASSUME_YES" -eq 0 ]; then

    if confirm "¿Desea importar también el certificado en los navegadores?"; then
        import_browsers || true
    else
        log_info "No se modificarán los navegadores."
    fi

else
    log_info "Navegadores no modificados."
    log_info "Utilice --browsers para importar en modo desatendido."
fi

# -----------------------------------------------------------------------------
# Prueba HTTPS opcional
# -----------------------------------------------------------------------------

if [ -n "$TEST_URL" ]; then

    log_step "Realizando prueba de conexión HTTPS..."

    log_info "URL: ${TEST_URL}"

    if curl \
        --proto '=https' \
        --proto-redir '=https' \
        --cacert "$SYSTEM_BUNDLE" \
        --connect-timeout 10 \
        --max-time 30 \
        --silent \
        --show-error \
        --output /dev/null \
        --write-out 'HTTP: %{http_code}\nTLS verify: %{ssl_verify_result}\n' \
        "$TEST_URL"; then

        log_ok "Conexión HTTPS verificada correctamente."

    else
        TLS_FAILED=1

        log_err "La conexión HTTPS no pudo verificarse."

        log_info "Revise DNS, conectividad, SAN, fechas y cadena TLS."
    fi
fi

# -----------------------------------------------------------------------------
# Resumen final
# -----------------------------------------------------------------------------

printf '\n'
printf '============================================================\n'
printf ' RESUMEN DE INSTALACIÓN\n'
printf '============================================================\n'

printf 'Proyecto     : fgtech-pki\n'
printf 'Versión      : %s\n' "$SCRIPT_VERSION"
printf 'Certificado  : %s\n' "$EXPECTED_CN"
printf 'Huella       : %s\n' "$EXPECTED_FP"
printf 'Ubicación    : %s\n' "$CERT_DEST"
printf 'Caducidad    : %s\n' "$NOT_AFTER"

printf '\n'

if [ "$SYSTEM_OK" -eq 1 ]; then
    log_ok "Almacén de confianza del sistema."
else
    log_err "Almacén de confianza del sistema."
fi

if [ "$BROWSER_REQUESTED" -eq 1 ]; then

    printf '\n'
    printf 'Usuario de escritorio: %s\n' "${TARGET_USER:-desconocido}"
    printf 'Importaciones correctas : %s\n' "$BROWSER_OK"
    printf 'Importaciones fallidas  : %s\n' "$BROWSER_FAILED"
    printf 'Importaciones omitidas  : %s\n' "$BROWSER_SKIPPED"

    printf '\n'

    for result in "${BROWSER_RESULTS[@]}"; do
        printf '    %s\n' "$result"
    done

else
    printf '\n'
    log_info "No se solicitó importación en navegadores."
fi

if [ -n "$TEST_URL" ]; then
    printf '\n'

    if [ "$TLS_FAILED" -eq 0 ]; then
        log_ok "Prueba HTTPS: ${TEST_URL}"
    else
        log_err "Prueba HTTPS: ${TEST_URL}"
    fi
fi

printf '\n'
printf '============================================================\n'

# -----------------------------------------------------------------------------
# Código de salida final
# -----------------------------------------------------------------------------

if [ "$BROWSER_REQUESTED" -eq 1 ]; then

    if [ "$BROWSER_FAILED" -gt 0 ] ||
       [ "$BROWSER_OK" -eq 0 ]; then

        log_warn "El certificado del sistema está instalado."
        log_err "La importación en navegadores no se completó."

        exit "$EXIT_BROWSER_ERROR"
    fi
fi

if [ "$TLS_FAILED" -eq 1 ]; then
    log_warn "El certificado está instalado."
    log_err "La prueba de conexión HTTPS ha fallado."

    exit "$EXIT_TLS_ERROR"
fi

log_ok "Instalación completada correctamente."

if [ "$BROWSER_REQUESTED" -eq 1 ]; then
    log_info "Cierre completamente los navegadores y vuelva a abrirlos."
fi

exit "$EXIT_OK"

#!/usr/bin/env bash
#
# =============================================================================
#  install-linux.sh
#  Instalación del certificado raíz de FG Tech Software (FG Tech Software Root CA)
#  en el almacén de confianza del sistema en distribuciones Linux.
# -----------------------------------------------------------------------------
#  Proyecto    : fgtech-pki
#  Versión     : 0.1
#  Fecha       : 20261207
#  Programador : Francisco Javier Sánchez Galián
#  Web         : https://fgtech.es
#  Licencia : Uso libre para la distribución del certificado público de FG Tech.
# -----------------------------------------------------------------------------
#  Distribuciones soportadas:
#    - Debian / Ubuntu / Linux Mint        (update-ca-certificates)
#    - Fedora / RHEL / Rocky / AlmaLinux   (update-ca-trust)
#    - Arch Linux                          (update-ca-trust / p11-kit trust)
#
#  Este script NO instala claves privadas, NO modifica navegadores y NO
#  desactiva la validación TLS en ningún momento.
# =============================================================================

set -euo pipefail

# -----------------------------------------------------------------------------
#  Constantes (la huella está embebida; NO se descarga dinámicamente)
# -----------------------------------------------------------------------------
# URL por defecto (puede sobrescribirse con --url; por eso NO es readonly)
CERT_URL="https://raw.githubusercontent.com/fgalian/fgtech-pki/main/certificates/fgtech-root-ca.crt"
readonly CERT_NAME="fgtech-root-ca"
# Huella digital SHA-256 del certificado X.509 (calculada sobre la codificación DER),
# en minúsculas y sin separadores.
readonly EXPECTED_FP="117933775d6ee5e09350ba32434560ba15b45e0517631647e82de37b0bbe161c"
readonly EXPECTED_CN="FG Tech Software Root CA"

# Códigos de salida (documentados en el README)
readonly EXIT_OK=0
readonly EXIT_GENERIC=1
readonly EXIT_NO_ROOT=2
readonly EXIT_BAD_CERT=3
readonly EXIT_NOT_CA=4
readonly EXIT_NOT_VALID=5
readonly EXIT_DOWNLOAD=6
readonly EXIT_CANCELLED=7
readonly EXIT_MISSING_DEP=8

# -----------------------------------------------------------------------------
#  Colores (sólo si la salida es una terminal)
# -----------------------------------------------------------------------------
if [ -t 1 ]; then
  C_RESET=$'\033[0m'; C_BLUE=$'\033[1;34m'; C_GREEN=$'\033[1;32m'
  C_YELLOW=$'\033[1;33m'; C_RED=$'\033[1;31m'
else
  C_RESET=''; C_BLUE=''; C_GREEN=''; C_YELLOW=''; C_RED=''
fi

log_step() { printf '%s==>%s %s\n' "$C_BLUE" "$C_RESET" "$1"; }
log_info() { printf '    %s\n' "$1"; }
log_ok()   { printf '%s[ OK ]%s %s\n' "$C_GREEN" "$C_RESET" "$1"; }
log_warn() { printf '%s[AVISO]%s %s\n' "$C_YELLOW" "$C_RESET" "$1"; }
log_err()  { printf '%s[ERROR]%s %s\n' "$C_RED" "$C_RESET" "$1" >&2; }

# -----------------------------------------------------------------------------
#  Gestión de archivos temporales (limpieza garantizada)
# -----------------------------------------------------------------------------
TMP_FILE=""
cleanup() {
  if [ -n "${TMP_FILE}" ] && [ -f "${TMP_FILE}" ]; then
    rm -f -- "${TMP_FILE}" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

die() {
  local code="$1"; shift
  log_err "$*"
  exit "${code}"
}

usage() {
  cat <<EOF
Uso: sudo ./install-linux.sh [OPCIONES]

Instala el certificado raíz de FG Tech Software en el almacén de confianza
del sistema. Requiere privilegios de superusuario (root).

Opciones:
  -y, --yes        Instalación desatendida (no solicita confirmación).
      --url URL    URL alternativa de descarga del certificado (HTTPS).
  -h, --help       Muestra esta ayuda y finaliza.

Ejemplo:
  sudo ./install-linux.sh            # instalación interactiva
  sudo ./install-linux.sh --yes      # instalación desatendida
EOF
}

# -----------------------------------------------------------------------------
#  Parseo de argumentos
# -----------------------------------------------------------------------------
ASSUME_YES=0
CERT_URL_OVERRIDE=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -y|--yes) ASSUME_YES=1 ;;
    --url)    shift; CERT_URL_OVERRIDE="${1:-}" ;;
    -h|--help) usage; exit "$EXIT_OK" ;;
    *) die "$EXIT_GENERIC" "Opción no reconocida: $1 (use --help)" ;;
  esac
  shift
done
if [ -n "$CERT_URL_OVERRIDE" ]; then
  CERT_URL="$CERT_URL_OVERRIDE"
fi

# -----------------------------------------------------------------------------
#  Comprobación de privilegios
# -----------------------------------------------------------------------------
if [ "$(id -u)" -ne 0 ]; then
  die "$EXIT_NO_ROOT" "Se requieren privilegios de root. Ejecute con: sudo $0"
fi

# -----------------------------------------------------------------------------
#  Detección de la distribución y configuración de rutas/herramientas
# -----------------------------------------------------------------------------
log_step "Detectando la distribución Linux..."
[ -r /etc/os-release ] || die "$EXIT_GENERIC" "No se pudo leer /etc/os-release"
# shellcheck disable=SC1091
. /etc/os-release
DISTRO_ID="${ID:-desconocido}"
DISTRO_LIKE="${ID_LIKE:-}"
log_info "Distribución detectada: ${PRETTY_NAME:-$DISTRO_ID}"

FAMILY=""
for token in $DISTRO_ID $DISTRO_LIKE; do
  case "$token" in
    debian|ubuntu|linuxmint|pop|elementary|zorin) FAMILY="debian"; break ;;
    fedora|rhel|centos|rocky|almalinux|ol|amzn)    FAMILY="rhel";   break ;;
    arch|archarm|manjaro|endeavouros|garuda)         FAMILY="arch";   break ;;
    suse|opensuse*|sles)                             FAMILY="suse";   break ;;
  esac
done

case "$FAMILY" in
  debian)
    CERT_DEST="/usr/local/share/ca-certificates/${CERT_NAME}.crt"
    UPDATE_CMD=(update-ca-certificates)
    PKG_HINT="ca-certificates"
    ;;
  rhel)
    CERT_DEST="/etc/pki/ca-trust/source/anchors/${CERT_NAME}.crt"
    UPDATE_CMD=(update-ca-trust extract)
    PKG_HINT="ca-certificates"
    ;;
  arch)
    CERT_DEST="/etc/ca-certificates/trust-source/anchors/${CERT_NAME}.crt"
    UPDATE_CMD=(update-ca-trust extract)
    PKG_HINT="ca-certificates-utils (update-ca-trust) o p11-kit (trust)"
    ;;
  suse)
    CERT_DEST="/etc/pki/trust/anchors/${CERT_NAME}.crt"
    UPDATE_CMD=(update-ca-certificates)
    PKG_HINT="ca-certificates"
    ;;
  *)
    die "$EXIT_GENERIC" "Distribución no soportada automáticamente (ID=${DISTRO_ID}, ID_LIKE=${DISTRO_LIKE}). Consulte el README para la instalación manual."
    ;;
esac


# -----------------------------------------------------------------------------
#  Comprobación de dependencias ANTES de realizar modificaciones
# -----------------------------------------------------------------------------
log_step "Comprobando dependencias..."
command -v openssl >/dev/null 2>&1 || die "$EXIT_MISSING_DEP" "Falta 'openssl' (necesario para verificar el certificado)."

if command -v curl >/dev/null 2>&1; then
  DOWNLOADER="curl"
elif command -v wget >/dev/null 2>&1; then
  DOWNLOADER="wget"
else
  die "$EXIT_MISSING_DEP" "Se requiere 'curl' o 'wget' para la descarga."
fi

if ! command -v "${UPDATE_CMD[0]}" >/dev/null 2>&1; then
  die "$EXIT_MISSING_DEP" "No se encontró '${UPDATE_CMD[0]}'. Instale el paquete: ${PKG_HINT}"
fi
log_ok "Dependencias disponibles (${DOWNLOADER}, openssl, ${UPDATE_CMD[0]})."

# -----------------------------------------------------------------------------
#  Descarga con validación TLS (sin desactivar la verificación del certificado)
# -----------------------------------------------------------------------------
log_step "Descargando el certificado desde GitHub (HTTPS)..."
TMP_FILE="$(mktemp "${TMPDIR:-/tmp}/fgtech-root-ca.XXXXXX.cer")"
if [ "$DOWNLOADER" = "curl" ]; then
  curl --proto '=https' --tlsv1.2 -fSL --retry 3 --output "$TMP_FILE" "$CERT_URL" \
    || die "$EXIT_DOWNLOAD" "Error al descargar el certificado con curl (conexión TLS o red)."
else
  wget --https-only --max-redirect=3 -O "$TMP_FILE" "$CERT_URL" \
    || die "$EXIT_DOWNLOAD" "Error al descargar el certificado con wget (conexión TLS o red)."
fi
[ -s "$TMP_FILE" ] || die "$EXIT_DOWNLOAD" "El archivo descargado está vacío."
log_ok "Descarga completada."


# -----------------------------------------------------------------------------
#  Verificación 1: huella digital SHA-256 del certificado X.509 (sobre DER)
# -----------------------------------------------------------------------------
log_step "Verificando la huella digital SHA-256 del certificado..."
ACTUAL_FP="$(openssl x509 -in "$TMP_FILE" -noout -fingerprint -sha256 2>/dev/null \
  | sed -e 's/^.*=//' -e 's/://g' | tr 'A-F' 'a-f')" \
  || die "$EXIT_BAD_CERT" "El archivo descargado no es un certificado X.509 válido."

if [ "$ACTUAL_FP" != "$EXPECTED_FP" ]; then
  die "$EXIT_BAD_CERT" "La huella digital NO coincide (esperada ${EXPECTED_FP}, obtenida ${ACTUAL_FP})."
fi
log_ok "Huella digital verificada correctamente."

# -----------------------------------------------------------------------------
#  Verificación 2: es una autoridad certificadora raíz (self-signed, CA:TRUE)
# -----------------------------------------------------------------------------
log_step "Comprobando que el certificado es una CA raíz..."
CERT_TEXT="$(openssl x509 -in "$TMP_FILE" -noout -text 2>/dev/null)" \
  || die "$EXIT_BAD_CERT" "No se pudo leer el certificado."

SUBJECT="$(openssl x509 -in "$TMP_FILE" -noout -subject -nameopt RFC2253 2>/dev/null | sed 's/^subject=//')"
ISSUER="$(openssl x509 -in "$TMP_FILE" -noout -issuer  -nameopt RFC2253 2>/dev/null | sed 's/^issuer=//')"
if [ "$SUBJECT" != "$ISSUER" ]; then
  die "$EXIT_NOT_CA" "El certificado no es autofirmado (Subject != Issuer)."
fi
case "$SUBJECT" in
  *"CN=${EXPECTED_CN}"*) : ;;
  *) log_warn "El CN del certificado no es '${EXPECTED_CN}' (se continúa: la huella ya fue validada)." ;;
esac
printf '%s\n' "$CERT_TEXT" | grep -q "CA:TRUE"     || die "$EXIT_NOT_CA" "El certificado no declara Basic Constraints CA:TRUE."
printf '%s\n' "$CERT_TEXT" | grep -q "Certificate Sign" || die "$EXIT_NOT_CA" "El certificado no permite la firma de certificados (Key Usage)."
log_ok "El certificado es una autoridad certificadora raíz válida."

# -----------------------------------------------------------------------------
#  Verificación 3: periodo de validez
# -----------------------------------------------------------------------------
log_step "Verificando el periodo de validez..."
NOT_AFTER="$(openssl x509 -in "$TMP_FILE" -noout -enddate 2>/dev/null | sed 's/^notAfter=//')"
if ! openssl x509 -in "$TMP_FILE" -noout -checkend 0 >/dev/null 2>&1; then
  die "$EXIT_NOT_VALID" "El certificado ha caducado (notAfter: ${NOT_AFTER})."
fi
NOT_BEFORE="$(openssl x509 -in "$TMP_FILE" -noout -startdate 2>/dev/null | sed 's/^notBefore=//')"
START_EPOCH="$(date -d "$NOT_BEFORE" +%s 2>/dev/null || echo "")"
NOW_EPOCH="$(date +%s)"
if [ -n "$START_EPOCH" ] && [ "$NOW_EPOCH" -lt "$START_EPOCH" ]; then
  die "$EXIT_NOT_VALID" "El certificado aún no es válido (notBefore: ${NOT_BEFORE})."
fi
log_ok "Periodo de validez correcto (vigente hasta ${NOT_AFTER})."


# -----------------------------------------------------------------------------
#  Detección de instalación previa (idempotencia)
# -----------------------------------------------------------------------------
if [ -f "$CERT_DEST" ]; then
  EXISTING_FP="$(openssl x509 -in "$CERT_DEST" -noout -fingerprint -sha256 2>/dev/null \
    | sed -e 's/^.*=//' -e 's/://g' | tr 'A-F' 'a-f' || true)"
  if [ "$EXISTING_FP" = "$EXPECTED_FP" ]; then
    log_ok "El certificado ya está instalado en ${CERT_DEST}. No se realizan cambios."
    exit "$EXIT_OK"
  fi
  log_warn "Existe un archivo en ${CERT_DEST} con huella distinta. Se sobrescribirá."
fi

# -----------------------------------------------------------------------------
#  Confirmación del usuario (salvo instalación desatendida)
# -----------------------------------------------------------------------------
if [ "$ASSUME_YES" -ne 1 ]; then
  printf '%s¿Desea instalar el certificado raíz de FG Tech Software en %s? [s/N]: %s' \
    "$C_YELLOW" "$CERT_DEST" "$C_RESET"
  REPLY=""
  if [ -r /dev/tty ]; then
    read -r REPLY </dev/tty || REPLY=""
  else
    read -r REPLY || REPLY=""
  fi
  case "$REPLY" in
    s|S|si|Si|SI|y|Y|yes|YES) : ;;
    *) die "$EXIT_CANCELLED" "Instalación cancelada por el usuario." ;;
  esac
fi

# -----------------------------------------------------------------------------
#  Instalación: copia del certificado y actualización del almacén de confianza
# -----------------------------------------------------------------------------
log_step "Instalando el certificado..."
install -D -m 0644 "$TMP_FILE" "$CERT_DEST" \
  || die "$EXIT_GENERIC" "No se pudo copiar el certificado a ${CERT_DEST}."
log_info "Certificado copiado a ${CERT_DEST}."

log_info "Actualizando el almacén de confianza (${UPDATE_CMD[*]})..."
if ! "${UPDATE_CMD[@]}" >/dev/null 2>&1; then
  # Si la actualización falla, retiramos el archivo para no dejar el sistema a medias.
  rm -f -- "$CERT_DEST" 2>/dev/null || true
  die "$EXIT_GENERIC" "Falló la actualización del almacén de confianza (${UPDATE_CMD[*]}). Se ha revertido la copia."
fi
log_ok "Almacén de confianza actualizado."

# -----------------------------------------------------------------------------
#  Verificación final de la instalación
# -----------------------------------------------------------------------------
log_step "Verificando la instalación..."
[ -f "$CERT_DEST" ] || die "$EXIT_GENERIC" "El certificado no se encuentra en ${CERT_DEST} tras la instalación."
INSTALLED_FP="$(openssl x509 -in "$CERT_DEST" -noout -fingerprint -sha256 2>/dev/null \
  | sed -e 's/^.*=//' -e 's/://g' | tr 'A-F' 'a-f' || true)"
[ "$INSTALLED_FP" = "$EXPECTED_FP" ] || die "$EXIT_GENERIC" "La verificación posterior a la instalación ha fallado."

printf '\n%s✔ Instalación completada con éxito.%s\n' "$C_GREEN" "$C_RESET"
cat <<EOF
   Certificado : ${EXPECTED_CN}
   Huella      : ${EXPECTED_FP}
   Ubicación   : ${CERT_DEST}

   Nota: Chrome/Chromium y Firefox pueden utilizar almacenes de confianza
   propios. Consulte el README para instalarlos en esos navegadores.
EOF
exit "$EXIT_OK"


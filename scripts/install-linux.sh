#!/usr/bin/env bash
#
# =============================================================================
#  install-linux.sh
#  Instalación del certificado raíz de FG Tech Software (FG Tech Software Root CA)
#  en el almacén de confianza del sistema en distribuciones Linux.
# -----------------------------------------------------------------------------
#  Proyecto    : fgtech-pki
#  Versión     : 0.2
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
  -b, --browsers   Importa también el certificado en los navegadores del
                   usuario (Chrome/Chromium y Firefox) vía NSS.
      --url URL    URL alternativa de descarga del certificado (HTTPS).
  -h, --help       Muestra esta ayuda y finaliza.

Nota: en modo interactivo se le preguntará si desea importar en navegadores.
      En modo desatendido (--yes) NO se tocan los navegadores salvo que
      indique --browsers.

Ejemplo:
  sudo ./install-linux.sh                 # instalación interactiva
  sudo ./install-linux.sh --yes           # instalación desatendida (sistema)
  sudo ./install-linux.sh --yes --browsers  # desatendida + navegadores
EOF
}

# -----------------------------------------------------------------------------
#  Importación del certificado en navegadores basados en NSS (Chrome/Chromium
#  y Firefox). Requiere 'certutil' (paquete libnss3-tools / nss-tools).
# -----------------------------------------------------------------------------
readonly BROWSER_CERT_NICK="FG Tech Software Root CA"

# Ejecuta un comando como el usuario de escritorio para que los ficheros NSS
# creados/modificados le pertenezcan (no a root).
run_as_target() {
  if [ "$(id -u)" -eq 0 ] && [ -n "${TARGET_USER:-}" ] && [ "$TARGET_USER" != "root" ]; then
    if command -v runuser >/dev/null 2>&1; then
      runuser -u "$TARGET_USER" -- "$@"
    elif command -v sudo >/dev/null 2>&1; then
      sudo -u "$TARGET_USER" -- "$@"
    else
      "$@"
    fi
  else
    "$@"
  fi
}

# Determina el usuario de escritorio (el que invocó sudo) y su directorio HOME.
resolve_target_user() {
  TARGET_USER="${SUDO_USER:-}"
  TARGET_HOME=""
  # Si se ejecuta como root sin 'sudo', intentar detectar el usuario de escritorio.
  if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
    if command -v loginctl >/dev/null 2>&1; then
      TARGET_USER="$(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $3}' | grep -vE '^(root)?$' | head -n1)"
    fi
    if [ -z "$TARGET_USER" ] && command -v who >/dev/null 2>&1; then
      TARGET_USER="$(who 2>/dev/null | awk '{print $1}' | grep -vE '^(root)?$' | head -n1)"
    fi
  fi
  if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
    TARGET_USER=""
    return 1
  fi
  TARGET_HOME="$(getent passwd "$TARGET_USER" 2>/dev/null | cut -d: -f6 || true)"
  [ -n "$TARGET_HOME" ] || TARGET_HOME="/home/${TARGET_USER}"
  return 0
}

# Añade el certificado a una base de datos NSS concreta.
#   $1 = especificación para 'certutil -d' (p. ej. sql:/ruta/nssdb)
#   $2 = etiqueta legible del navegador/perfil
nss_add_cert() {
  local dbspec="$1" label="$2"
  if run_as_target certutil -d "$dbspec" -A -t "C,," -n "$BROWSER_CERT_NICK" -i "${TMP_FILE}" >/dev/null 2>&1; then
    log_ok "Importado en ${label}."
  else
    log_warn "No se pudo importar en ${label} (puede requerir cerrar el navegador)."
  fi
}

# Importa el certificado (${TMP_FILE}, PEM) en Chrome/Chromium y Firefox.
import_browsers() {
  local chrome_nss ff_dir prof found_ff=0 chrome_found=0
  # El fichero temporal lo creó root (0600). El usuario destino debe poder leerlo
  # (solo contiene el certificado PÚBLICO, no es sensible).
  chmod 0644 "${TMP_FILE}" 2>/dev/null || true

  # --- Chrome / Chromium (NSS): rutas estándar, Snap y Flatpak ---
  for chrome_nss in \
      "${TARGET_HOME}/.pki/nssdb" \
      "${TARGET_HOME}/snap/chromium/current/.pki/nssdb" \
      "${TARGET_HOME}/.var/app/org.chromium.Chromium/.pki/nssdb"; do
    if [ -f "${chrome_nss}/cert9.db" ]; then
      nss_add_cert "sql:${chrome_nss}" "Chrome/Chromium"
      chrome_found=1
    fi
  done
  if [ "$chrome_found" -eq 0 ]; then
    chrome_nss="${TARGET_HOME}/.pki/nssdb"
    run_as_target mkdir -p "${chrome_nss}" 2>/dev/null || true
    run_as_target certutil -d "sql:${chrome_nss}" -N --empty-password >/dev/null 2>&1 || true
    if [ -f "${chrome_nss}/cert9.db" ]; then
      nss_add_cert "sql:${chrome_nss}" "Chrome/Chromium (~/.pki/nssdb)"
    else
      log_warn "No se pudo preparar la base NSS de Chrome/Chromium."
    fi
  fi

  # --- Firefox (NSS por perfil): incluye rutas de Snap y Flatpak ---
  for ff_dir in \
      "${TARGET_HOME}/.mozilla/firefox" \
      "${TARGET_HOME}/snap/firefox/common/.mozilla/firefox" \
      "${TARGET_HOME}/.var/app/org.mozilla.firefox/.mozilla/firefox"; do
    [ -d "$ff_dir" ] || continue
    for prof in "$ff_dir"/*/; do
      [ -d "$prof" ] || continue
      prof="${prof%/}"
      if [ -f "${prof}/cert9.db" ]; then
        nss_add_cert "sql:${prof}" "Firefox ($(basename "$prof"))"
        found_ff=1
      elif [ -f "${prof}/cert8.db" ]; then
        nss_add_cert "${prof}" "Firefox ($(basename "$prof"))"
        found_ff=1
      fi
    done
  done
  if [ "$found_ff" -eq 0 ]; then
    log_info "No se encontraron perfiles de Firefox con almacén de certificados para ${TARGET_USER}."
  fi

  # Si se ejecutó como root sin poder cambiar de usuario, ajustar propietario.
  if [ "$(id -u)" -eq 0 ] && [ -n "${TARGET_USER:-}" ] && [ "$TARGET_USER" != "root" ] \
     && ! command -v runuser >/dev/null 2>&1 && ! command -v sudo >/dev/null 2>&1; then
    chown -R "${TARGET_USER}:${TARGET_USER}" "${chrome_nss}" 2>/dev/null || true
  fi
}

# Decide (según flags/prompt) si importar en navegadores y lo hace.
maybe_import_browsers() {
  local do_import=0 reply=""
  if [ "${IMPORT_BROWSERS:-0}" -eq 1 ]; then
    do_import=1
  elif [ "${ASSUME_YES:-0}" -eq 1 ]; then
    log_info "Navegadores no modificados (use --browsers para importarlos en modo desatendido)."
    return 0
  else
    if ! resolve_target_user; then
      log_warn "No se pudo determinar el usuario de escritorio; ejecute con 'sudo' desde su sesión para importar en navegadores."
      return 0
    fi
    printf '%s¿Desea importar el certificado en los navegadores (Chrome/Chromium, Firefox) del usuario %s? [s/N]: %s' \
      "$C_YELLOW" "$TARGET_USER" "$C_RESET"
    if [ -r /dev/tty ]; then read -r reply </dev/tty || reply=""; else read -r reply || reply=""; fi
    case "$reply" in
      s|S|si|Si|SI|y|Y|yes|YES) do_import=1 ;;
      *) do_import=0 ;;
    esac
  fi
  [ "$do_import" -eq 1 ] || return 0

  if ! command -v certutil >/dev/null 2>&1; then
    log_warn "No se encontró 'certutil'. Instale 'libnss3-tools' (Debian/Ubuntu/Mint) o 'nss-tools' (Fedora/RHEL/Rocky/Alma) para importar en navegadores."
    return 0
  fi
  resolve_target_user || { log_warn "No se pudo determinar el usuario destino."; return 0; }

  log_step "Importando el certificado en los navegadores del usuario ${TARGET_USER}..."
  import_browsers
}

# -----------------------------------------------------------------------------
#  Parseo de argumentos
# -----------------------------------------------------------------------------
ASSUME_YES=0
IMPORT_BROWSERS=0
CERT_URL_OVERRIDE=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -y|--yes)      ASSUME_YES=1 ;;
    -b|--browsers) IMPORT_BROWSERS=1 ;;
    --url)         shift; CERT_URL_OVERRIDE="${1:-}" ;;
    -h|--help)     usage; exit "$EXIT_OK" ;;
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
    log_ok "El certificado ya está instalado en ${CERT_DEST}. No se reinstala en el sistema."
    # Aunque ya esté en el sistema, ofrecer importarlo en los navegadores.
    maybe_import_browsers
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

# Importación opcional en navegadores basados en NSS (Chrome/Chromium y Firefox)
maybe_import_browsers

printf '\n%s✔ Instalación completada con éxito.%s\n' "$C_GREEN" "$C_RESET"
cat <<EOF
   Certificado : ${EXPECTED_CN}
   Huella      : ${EXPECTED_FP}
   Ubicación   : ${CERT_DEST}

   Nota: Chrome/Chromium y Firefox usan almacenes NSS propios. La importación
   en navegadores es opcional (opción --browsers o confirmación interactiva).
   Consulte el README para gestionarla manualmente.
EOF
exit "$EXIT_OK"


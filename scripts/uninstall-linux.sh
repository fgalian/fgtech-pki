#!/usr/bin/env bash
#
# =============================================================================
#  uninstall-linux.sh
#  Desinstalación del certificado raíz de FG Tech Software (FG Tech Software Root CA)
#  del almacén de confianza del sistema en distribuciones Linux.
# -----------------------------------------------------------------------------
#  Proyecto    : fgtech-pki
#  Versión     : 0.2
#  Fecha       : 20261207
#  Programador : Francisco Javier Sánchez Galián
#  Web         : https://fgtech.es
# -----------------------------------------------------------------------------
#  Este script elimina EXCLUSIVAMENTE el certificado cuya huella SHA-256 coincide
#  con la de FG Tech Software. Nunca elimina ni modifica otros certificados.
# =============================================================================

set -euo pipefail

# -----------------------------------------------------------------------------
#  Constantes
# -----------------------------------------------------------------------------
readonly CERT_NAME="fgtech-root-ca"
readonly EXPECTED_FP="117933775d6ee5e09350ba32434560ba15b45e0517631647e82de37b0bbe161c"
readonly EXPECTED_CN="FG Tech Software Root CA"

# Códigos de salida (documentados en el README)
readonly EXIT_OK=0
readonly EXIT_GENERIC=1
readonly EXIT_NO_ROOT=2
readonly EXIT_MISMATCH=3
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

die() {
  local code="$1"; shift
  log_err "$*"
  exit "${code}"
}

usage() {
  cat <<EOF
Uso: sudo ./uninstall-linux.sh [OPCIONES]

Elimina el certificado raíz de FG Tech Software del almacén de confianza del
sistema. Requiere privilegios de superusuario (root).

Opciones:
  -y, --yes        Desinstalación desatendida (no solicita confirmación).
  -b, --browsers   Elimina también el certificado de los navegadores del
                   usuario (Chrome/Chromium y Firefox) vía NSS.
  -h, --help       Muestra esta ayuda y finaliza.

Nota: en modo interactivo se le preguntará si desea eliminarlo de los navegadores.
      En modo desatendido (--yes) NO se tocan los navegadores salvo que indique
      --browsers.

Ejemplo:
  sudo ./uninstall-linux.sh                 # desinstalación interactiva
  sudo ./uninstall-linux.sh --yes           # desinstalación desatendida (sistema)
  sudo ./uninstall-linux.sh --yes --browsers  # desatendida + navegadores
EOF
}

# -----------------------------------------------------------------------------
#  Eliminación del certificado en navegadores basados en NSS (Chrome/Chromium
#  y Firefox). Requiere 'certutil' (paquete libnss3-tools / nss-tools).
# -----------------------------------------------------------------------------
readonly BROWSER_CERT_NICK="FG Tech Software Root CA"

# Ejecuta un comando como el usuario de escritorio (no como root).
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

# Elimina el certificado de Chrome/Chromium y Firefox (por apodo/NICK).
remove_browsers() {
  local chrome_nss ff_dir prof found=0

  # Chrome / Chromium: rutas estándar, Snap y Flatpak
  for chrome_nss in \
      "${TARGET_HOME}/.pki/nssdb" \
      "${TARGET_HOME}/snap/chromium/current/.pki/nssdb" \
      "${TARGET_HOME}/.var/app/org.chromium.Chromium/.pki/nssdb"; do
    if [ -f "${chrome_nss}/cert9.db" ]; then
      if run_as_target certutil -d "sql:${chrome_nss}" -D -n "$BROWSER_CERT_NICK" >/dev/null 2>&1; then
        log_ok "Eliminado de Chrome/Chromium."
      else
        log_info "No estaba presente en Chrome/Chromium."
      fi
      found=1
    fi
  done

  # Firefox: rutas estándar, Snap y Flatpak
  for ff_dir in \
      "${TARGET_HOME}/.mozilla/firefox" \
      "${TARGET_HOME}/snap/firefox/common/.mozilla/firefox" \
      "${TARGET_HOME}/.var/app/org.mozilla.firefox/.mozilla/firefox"; do
    [ -d "$ff_dir" ] || continue
    for prof in "$ff_dir"/*/; do
      [ -d "$prof" ] || continue
      prof="${prof%/}"
      if [ -f "${prof}/cert9.db" ]; then
        run_as_target certutil -d "sql:${prof}" -D -n "$BROWSER_CERT_NICK" >/dev/null 2>&1 \
          && log_ok "Eliminado de Firefox ($(basename "$prof"))." || true
        found=1
      elif [ -f "${prof}/cert8.db" ]; then
        run_as_target certutil -d "${prof}" -D -n "$BROWSER_CERT_NICK" >/dev/null 2>&1 \
          && log_ok "Eliminado de Firefox ($(basename "$prof"))." || true
        found=1
      fi
    done
  done

  if [ "$found" -eq 0 ]; then
    log_info "No se encontraron bases NSS de navegadores para ${TARGET_USER}."
  fi
}

# Decide (según flags/prompt) si eliminar de navegadores y lo hace.
maybe_remove_browsers() {
  local do_remove=0 reply=""
  if [ "${REMOVE_BROWSERS:-0}" -eq 1 ]; then
    do_remove=1
  elif [ "${ASSUME_YES:-0}" -eq 1 ]; then
    log_info "Navegadores no modificados (use --browsers para desinstalarlos en modo desatendido)."
    return 0
  else
    if ! resolve_target_user; then
      log_warn "No se pudo determinar el usuario de escritorio para limpiar navegadores."
      return 0
    fi
    printf '%s¿Desea eliminar el certificado de los navegadores (Chrome/Chromium, Firefox) del usuario %s? [s/N]: %s' \
      "$C_YELLOW" "$TARGET_USER" "$C_RESET"
    if [ -r /dev/tty ]; then read -r reply </dev/tty || reply=""; else read -r reply || reply=""; fi
    case "$reply" in
      s|S|si|Si|SI|y|Y|yes|YES) do_remove=1 ;;
      *) do_remove=0 ;;
    esac
  fi
  [ "$do_remove" -eq 1 ] || return 0

  if ! command -v certutil >/dev/null 2>&1; then
    log_warn "No se encontró 'certutil' (libnss3-tools / nss-tools); no se pueden limpiar navegadores."
    return 0
  fi
  resolve_target_user || { log_warn "No se pudo determinar el usuario destino."; return 0; }

  log_step "Eliminando el certificado de los navegadores del usuario ${TARGET_USER}..."
  remove_browsers
}

# -----------------------------------------------------------------------------
#  Parseo de argumentos
# -----------------------------------------------------------------------------
ASSUME_YES=0
REMOVE_BROWSERS=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    -y|--yes)      ASSUME_YES=1 ;;
    -b|--browsers) REMOVE_BROWSERS=1 ;;
    -h|--help)     usage; exit "$EXIT_OK" ;;
    *) die "$EXIT_GENERIC" "Opción no reconocida: $1 (use --help)" ;;
  esac
  shift
done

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
  debian) CERT_DEST="/usr/local/share/ca-certificates/${CERT_NAME}.crt"; UPDATE_CMD=(update-ca-certificates) ;;
  rhel)   CERT_DEST="/etc/pki/ca-trust/source/anchors/${CERT_NAME}.crt"; UPDATE_CMD=(update-ca-trust extract) ;;
  arch)   CERT_DEST="/etc/ca-certificates/trust-source/anchors/${CERT_NAME}.crt"; UPDATE_CMD=(update-ca-trust extract) ;;
  suse)   CERT_DEST="/etc/pki/trust/anchors/${CERT_NAME}.crt"; UPDATE_CMD=(update-ca-certificates) ;;
  *)      die "$EXIT_GENERIC" "Distribución no soportada automáticamente (ID=${DISTRO_ID}). Consulte el README." ;;
esac

# -----------------------------------------------------------------------------
#  Comprobación de dependencias
# -----------------------------------------------------------------------------
log_step "Comprobando dependencias..."
command -v openssl >/dev/null 2>&1 || die "$EXIT_MISSING_DEP" "Falta 'openssl' (necesario para verificar el certificado)."
if ! command -v "${UPDATE_CMD[0]}" >/dev/null 2>&1; then
  log_warn "No se encontró '${UPDATE_CMD[0]}'; el certificado se eliminará pero no se podrá refrescar el almacén."
fi

# -----------------------------------------------------------------------------
#  Comprobación de existencia e identidad del certificado
# -----------------------------------------------------------------------------
if [ ! -f "$CERT_DEST" ]; then
  log_ok "El certificado no está instalado en ${CERT_DEST}. No hay nada que desinstalar del sistema."
  # Aun así, ofrecer eliminarlo de los navegadores si estuviera allí.
  maybe_remove_browsers
  exit "$EXIT_OK"
fi

log_step "Verificando que el certificado instalado es el de FG Tech Software..."
ACTUAL_FP="$(openssl x509 -in "$CERT_DEST" -noout -fingerprint -sha256 2>/dev/null \
  | sed -e 's/^.*=//' -e 's/://g' | tr 'A-F' 'a-f' || true)"
if [ "$ACTUAL_FP" != "$EXPECTED_FP" ]; then
  die "$EXIT_MISMATCH" "La huella del certificado en ${CERT_DEST} NO coincide con la de FG Tech Software. Se aborta para no eliminar un certificado ajeno (obtenida: ${ACTUAL_FP:-desconocida})."
fi
log_ok "Identidad verificada: corresponde a FG Tech Software Root CA."


# -----------------------------------------------------------------------------
#  Confirmación del usuario (salvo desinstalación desatendida)
# -----------------------------------------------------------------------------
if [ "$ASSUME_YES" -ne 1 ]; then
  printf '%s¿Desea eliminar el certificado raíz de FG Tech Software de %s? [s/N]: %s' \
    "$C_YELLOW" "$CERT_DEST" "$C_RESET"
  REPLY=""
  if [ -r /dev/tty ]; then
    read -r REPLY </dev/tty || REPLY=""
  else
    read -r REPLY || REPLY=""
  fi
  case "$REPLY" in
    s|S|si|Si|SI|y|Y|yes|YES) : ;;
    *) die "$EXIT_CANCELLED" "Desinstalación cancelada por el usuario." ;;
  esac
fi

# -----------------------------------------------------------------------------
#  Eliminación del certificado y actualización del almacén de confianza
# -----------------------------------------------------------------------------
log_step "Eliminando el certificado..."
rm -f -- "$CERT_DEST" || die "$EXIT_GENERIC" "No se pudo eliminar ${CERT_DEST}."
log_ok "Certificado eliminado de ${CERT_DEST}."

if command -v "${UPDATE_CMD[0]}" >/dev/null 2>&1; then
  log_info "Actualizando el almacén de confianza (${UPDATE_CMD[*]})..."
  if ! "${UPDATE_CMD[@]}" >/dev/null 2>&1; then
    log_warn "No se pudo refrescar el almacén de confianza (${UPDATE_CMD[*]}). El certificado ya fue eliminado."
  else
    log_ok "Almacén de confianza actualizado."
  fi
fi

# -----------------------------------------------------------------------------
#  Verificación final
# -----------------------------------------------------------------------------
if [ -f "$CERT_DEST" ]; then
  die "$EXIT_GENERIC" "El certificado sigue presente en ${CERT_DEST} tras la desinstalación."
fi

# Eliminación opcional en navegadores basados en NSS (Chrome/Chromium y Firefox)
maybe_remove_browsers

printf '\n%s✔ Desinstalación completada con éxito.%s\n' "$C_GREEN" "$C_RESET"
cat <<EOF
   Certificado : ${EXPECTED_CN}
   Huella      : ${EXPECTED_FP}
   Estado      : eliminado de ${CERT_DEST}
EOF
exit "$EXIT_OK"


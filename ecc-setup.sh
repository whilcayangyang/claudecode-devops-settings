#!/usr/bin/env bash
# =============================================================================
# ecc-setup.sh — Everything Claude Code setup for IaC/DevOps
# Usage: ./ecc-setup.sh [--install | --uninstall | --link-settings | --help]
# =============================================================================

set -euo pipefail

# ── Colors ────────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

# ── Config ────────────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ECC_REPO="https://github.com/affaan-m/ECC"
ECC_PLUGIN_ID="ecc@ecc"
ECC_CLONE_DIR="${SCRIPT_DIR}/everything-claude-code"
CLAUDE_DIR="${HOME}/.claude"
ECC_RULES_DIR="${CLAUDE_DIR}/rules/ecc"
# Legacy manual copies (pre-plugin-only layout); removed on --uninstall only.
LEGACY_SKILLS_DIR="${CLAUDE_DIR}/skills/ecc"
LEGACY_AGENTS=(python-reviewer security-reviewer code-reviewer architect planner build-error-resolver homelab-architect network-architect network-config-reviewer network-troubleshooter harness-optimizer)

# ── Helpers ───────────────────────────────────────────────────────────────────
log()     { echo -e "${GREEN}[✔]${RESET} $*"; }
info()    { echo -e "${BLUE}[i]${RESET} $*"; }
warn()    { echo -e "${YELLOW}[!]${RESET} $*"; }
error()   { echo -e "${RED}[✘]${RESET} $*"; }
section() { echo -e "\n${BOLD}${CYAN}══ $* ══${RESET}"; }

# ── Usage ─────────────────────────────────────────────────────────────────────
usage() {
  echo -e "
${BOLD}ecc-setup.sh${RESET} — Everything Claude Code for IaC/DevOps

${BOLD}Usage:${RESET}
  ./ecc-setup.sh ${CYAN}--install${RESET}        Update submodule, install rules; plugin supplies skills/agents
  ./ecc-setup.sh ${CYAN}--uninstall${RESET}      Remove ECC rules and legacy skill/agent copies
  ./ecc-setup.sh ${CYAN}--link-settings${RESET}  Symlink settings.json and CLAUDE.md into ~/.claude/
  ./ecc-setup.sh ${CYAN}--help${RESET}           Show this help
"
}

# ── Link settings ─────────────────────────────────────────────────────────────
_link() {
  local src="${SCRIPT_DIR}/$1"
  local dst="${CLAUDE_DIR}/$2"

  if [[ ! -e "${src}" && ! -d "${src}" ]]; then
    warn "SKIP  $2 (source not found: ${src})"
    return
  fi

  if [[ -L "${dst}" && "$(readlink "${dst}")" == "${src}" ]]; then
    info "OK    $2 (already linked)"
    return
  fi

  ln -sf "${src}" "${dst}"
  log "LINKED $2 -> ${src}"
}

cmd_link_settings() {
  section "Linking settings into ${CLAUDE_DIR}"
  mkdir -p "${CLAUDE_DIR}"
  _link "settings.json" "settings.json"
  _link "CLAUDE.md"     "CLAUDE.md"
  log "Done."
}

# ── Install ───────────────────────────────────────────────────────────────────
cmd_install() {
  section "Installing ECC (IaC/DevOps profile)"

  # Check dependencies
  for dep in git; do
    if ! command -v "$dep" &>/dev/null; then
      error "Missing dependency: ${dep}"
      exit 1
    fi
  done

  # Init and update submodule — skip if already at remote HEAD
  local submodule_dir="${SCRIPT_DIR}/everything-claude-code"
  local needs_update=true

  if [[ -f "${submodule_dir}/.git" ]] || [[ -d "${submodule_dir}/.git" ]]; then
    # Submodule is initialized — fetch and compare
    git -C "${submodule_dir}" fetch origin --quiet 2>/dev/null || true

    local current_commit remote_commit
    current_commit=$(git -C "${submodule_dir}" rev-parse HEAD 2>/dev/null || echo "")
    remote_commit=$(git -C "${submodule_dir}" rev-parse origin/HEAD 2>/dev/null || echo "unknown")

    if [[ -n "${current_commit}" && "${current_commit}" == "${remote_commit}" ]]; then
      local tag
      tag=$(git -C "${submodule_dir}" describe --tags 2>/dev/null || echo "${current_commit:0:8}")
      info "ECC submodule already up to date (${tag}), skipping"
      needs_update=false
    fi
  fi

  if [[ "${needs_update}" == true ]]; then
    git -C "${SCRIPT_DIR}" submodule update --init --remote everything-claude-code
    log "ECC submodule updated"
  fi

  cd "${ECC_CLONE_DIR}"

  # Rules — the plugin cannot distribute rules, so this is the only manual copy.
  # Skills, agents and commands come from the plugin; copying them too would
  # duplicate them in context (do not stack install methods).
  section "Installing rules (common only)"
  mkdir -p "$ECC_RULES_DIR"
  cp -R rules/common "$ECC_RULES_DIR/"
  log "Rules installed → ${ECC_RULES_DIR}/common"
  warn "Skipped: language-specific rule dirs (not relevant to IaC stack)"

  cd - >/dev/null

  # Plugin install instructions (must be done inside Claude Code)
  section "Plugin install (manual step required)"
  echo -e "
${YELLOW}Run these commands inside Claude Code:${RESET}

  ${CYAN}/plugin marketplace add ${ECC_REPO}${RESET}
  ${CYAN}/plugin install ${ECC_PLUGIN_ID}${RESET}

Plugin identifier: ${BOLD}${ECC_PLUGIN_ID}${RESET}
Plugin distributes skills, agents, commands and the hooks engine.
Rules above are installed directly (plugin cannot distribute rules).

Already installed? Update it to pick up new skills (terraform-patterns,
mcp-dependency-review, config-health):
  ${CYAN}/plugin${RESET} → Marketplaces → ecc → Update, then update ${ECC_PLUGIN_ID}

${YELLOW}Do NOT stack install methods.${RESET}
Do not also run install.sh / ecc install --profile (duplicates skills and agents).
"

  log "Install complete."
  echo -e "\n${YELLOW}Next:${RESET} Configure MCP servers via ${CYAN}/mcp${RESET} inside Claude Code.\n  ECC catalog: ${CYAN}${ECC_CLONE_DIR}/mcp-configs/mcp-servers.json${RESET}"
}

# ── Uninstall ─────────────────────────────────────────────────────────────────
cmd_uninstall() {
  section "Uninstalling ECC"

  # Rules
  if [[ -d "$ECC_RULES_DIR" ]]; then
    rm -rf "$ECC_RULES_DIR"
    log "Removed rules: ${ECC_RULES_DIR}"
  else
    info "Rules dir not found, skipping: ${ECC_RULES_DIR}"
  fi

  # Legacy skill copies from earlier versions of this script
  if [[ -d "$LEGACY_SKILLS_DIR" ]]; then
    rm -rf "$LEGACY_SKILLS_DIR"
    log "Removed legacy skills: ${LEGACY_SKILLS_DIR}"
  fi

  # Legacy agent copies (only the files this script used to install)
  for agent in "${LEGACY_AGENTS[@]}"; do
    if [[ -f "${CLAUDE_DIR}/agents/${agent}.md" ]]; then
      rm -f "${CLAUDE_DIR}/agents/${agent}.md"
      log "Removed legacy agent: ${agent}.md"
    fi
  done

  # Script-based uninstall if repo is present
  if [[ -d "${ECC_CLONE_DIR}" ]]; then
    info "Running ECC uninstaller (dry-run first)..."
    cd "${ECC_CLONE_DIR}"
    node scripts/uninstall.js --dry-run || true
    echo ""
    read -r -p "$(echo -e "${YELLOW}Proceed with ECC uninstall script?${RESET} [y/N] ")" confirm
    if [[ "${confirm,,}" == "y" ]]; then
      node scripts/uninstall.js || warn "uninstall.js failed (run npm install in ${ECC_CLONE_DIR} if deps are missing)"
      log "ECC uninstall script finished"
    else
      warn "Skipped ECC uninstall script"
    fi
    cd - >/dev/null
  fi

  echo -e "
${YELLOW}Manual step required — inside Claude Code:${RESET}

  ${CYAN}/plugin uninstall ${ECC_PLUGIN_ID}${RESET}
"
  log "Uninstall complete."
}

# ── Main ──────────────────────────────────────────────────────────────────────
[[ $# -eq 0 ]] && usage && exit 0

case "${1}" in
  --install)        cmd_install        ;;
  --uninstall)      cmd_uninstall      ;;
  --link-settings)  cmd_link_settings  ;;
  --help|-h)   usage         ;;
  *)
    error "Unknown option: ${1}"
    usage
    exit 1
    ;;
esac

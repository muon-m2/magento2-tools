#!/usr/bin/env bash
# create-dirs.sh — create the directory structure for a new Magento 2 module.
#
# Usage:
#   create-dirs.sh VendorName ModuleName [surface...]
#
# VendorName — PascalCase vendor prefix (e.g. Acme). Derived from CLAUDE.md or provided by the
#              skill after resolving context; never hardcoded.
#
# Surfaces:
#   core (always included), persistence, service_contracts, admin_config,
#   admin_ui, frontend_ui, rest_api, graphql, cron, queue
#
# Flags:
#   --augment   Add surfaces to an existing module.
#   --verbose   Print the per-surface lines, the directory tree and the follow-up notes
#               (same as VERBOSE=1). Default output is a summary only.
#
# Environment (optional):
#   VERBOSE=1   Per-surface lines + directory tree + notes (see --verbose).
#   MODULE_DIR  Module directory root on the host. Defaults to the context's `module_dir`
#               ($CONTEXT_FILE, default .claude/.cache/context.json), else `src/app/code` when
#               that exists, otherwise `app/code`.
#
# Example:
#   create-dirs.sh Acme OrderExport persistence service_contracts admin_ui
#   MODULE_DIR=app/code create-dirs.sh Acme OrderExport core
#
# Exits: 0 ok; 1 the module already exists and --augment is not set; 2 usage or environment error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

if [[ -z "${1:-}" || -z "${2:-}" ]]; then
    m2_usage_error "Usage: create-dirs.sh <VendorName> <ModuleName> [surface...], see --help"
fi

VENDOR="$1"
MODULE_NAME="$2"

# Determine module root. Honour MODULE_DIR if supplied, then the context's module_dir; otherwise auto-detect.
MODULE_DIR="${MODULE_DIR:-}"
m2_context_default MODULE_DIR
if [[ -z "${MODULE_DIR:-}" ]]; then
    if [[ -d "src/app/code" ]]; then
        MODULE_DIR="src/app/code"
    elif [[ -d "app/code" ]]; then
        MODULE_DIR="app/code"
    else
        m2_usage_error "cannot find a module directory ('src/app/code' or 'app/code')." \
            "Pass MODULE_DIR=<path> or run from a Magento project root. Current directory: $(pwd)"
    fi
fi

if [[ ! -d "$MODULE_DIR" ]]; then
    m2_usage_error "MODULE_DIR='${MODULE_DIR}' does not exist."
fi

MODULE_PATH="${MODULE_DIR}/${VENDOR}/${MODULE_NAME}"

# --- Validate vendor name ---
if ! [[ "$VENDOR" =~ ^[A-Z][a-zA-Z]{1,49}$ ]]; then
    m2_usage_error "VendorName must be PascalCase, letters only, 2–50 characters."
fi

# --- Validate module name ---
if ! [[ "$MODULE_NAME" =~ ^[A-Z][a-zA-Z]{1,49}$ ]]; then
    m2_usage_error "ModuleName must be PascalCase, letters only, 2–50 characters." \
        "Valid: OrderExport, CustomerSegment, ConnectorCore. Invalid: order_export, 123Module, helper"
fi

# --- Check for existing module ---
# Accept --augment as a flag to allow adding surfaces to an existing module.
AUGMENT=false
VERBOSE="${VERBOSE:-0}"
shift 2
SURFACES=()
for arg in "$@"; do
    if [[ "$arg" == "--augment" ]]; then
        AUGMENT=true
    elif [[ "$arg" == "--verbose" ]]; then
        VERBOSE=1
    else
        case "$arg" in
            core|persistence|service_contracts|admin_config|admin_ui|frontend_ui|rest_api|graphql|cron|queue) ;;
            i18n|tests|extensions) ;;   # sections of references/surfaces.md, always or automatically handled
            *) m2_usage_error "unknown surface '$arg', nothing was created. See --help" ;;
        esac
        SURFACES+=("$arg")
    fi
done

if [[ -d "$MODULE_PATH" ]]; then
    if [[ "$AUGMENT" != "true" ]]; then
        m2_die "${VENDOR}_${MODULE_NAME} already exists at ${MODULE_PATH}." \
            "Pass --augment to add surfaces to an existing module."
    fi
    echo "Augment mode: adding surfaces to existing ${VENDOR}_${MODULE_NAME}"
fi

# Default to core if no surfaces given
if [[ ${#SURFACES[@]} -eq 0 ]]; then
    SURFACES=("core")
fi

# --- Helper: per-item output, only with VERBOSE=1 / --verbose ---
say() { [[ "$VERBOSE" == "1" ]] && echo "$@"; return 0; }

# --- Helper: check if a surface is declared ---
has_surface() {
    local s
    for s in "${SURFACES[@]}"; do
        [[ "$s" == "$1" ]] && return 0
    done
    return 1
}

# --- Helper: add surface if not already present ---
add_surface() {
    has_surface "$1" || SURFACES+=("$1")
}

# --- Auto-resolve surface dependencies ---
# The admin grid and form read the entity collection and save through the repository.
has_surface "admin_ui"    && add_surface "persistence"
has_surface "persistence" && add_surface "service_contracts"
has_surface "admin_ui"    && add_surface "admin_config"
has_surface "rest_api"    && add_surface "service_contracts"
has_surface "graphql"     && add_surface "service_contracts"
( has_surface "admin_ui" || has_surface "frontend_ui" ) && add_surface "i18n"

say "Scaffolding ${VENDOR}_${MODULE_NAME}"
say "Path: ${MODULE_PATH}"
say "Surfaces: ${SURFACES[*]}"
say ""

# =============================================================================
# Core — always created
# =============================================================================
mkdir -p "${MODULE_PATH}/etc"
say "  ✓ core       (etc/)"

# =============================================================================
# Persistence
# =============================================================================
if has_surface "persistence"; then
    mkdir -p "${MODULE_PATH}/Model/ResourceModel"
    mkdir -p "${MODULE_PATH}/Setup/Patch/Data"
    say "  ✓ persistence (Model/, Model/ResourceModel/, Setup/Patch/Data/)"
fi

# =============================================================================
# Service Contracts
# =============================================================================
if has_surface "service_contracts"; then
    mkdir -p "${MODULE_PATH}/Api/Data"
    mkdir -p "${MODULE_PATH}/Service"
    say "  ✓ service_contracts (Api/, Api/Data/, Service/)"
fi

# =============================================================================
# Admin Config
# =============================================================================
if has_surface "admin_config"; then
    mkdir -p "${MODULE_PATH}/etc/adminhtml"
    say "  ✓ admin_config (etc/adminhtml/)"
fi

# =============================================================================
# Admin UI
# =============================================================================
if has_surface "admin_ui"; then
    mkdir -p "${MODULE_PATH}/Controller/Adminhtml"
    mkdir -p "${MODULE_PATH}/view/adminhtml/layout"
    mkdir -p "${MODULE_PATH}/view/adminhtml/templates"
    mkdir -p "${MODULE_PATH}/view/adminhtml/ui_component"
    mkdir -p "${MODULE_PATH}/Ui/Component/Listing/Column"
    mkdir -p "${MODULE_PATH}/Ui/DataProvider"
    mkdir -p "${MODULE_PATH}/Block/Adminhtml"
    say "  ✓ admin_ui (Controller/Adminhtml/, view/adminhtml/, Ui/Component/, Ui/DataProvider/, Block/Adminhtml/)"
fi

# =============================================================================
# Frontend UI
# =============================================================================
if has_surface "frontend_ui"; then
    mkdir -p "${MODULE_PATH}/Controller"
    mkdir -p "${MODULE_PATH}/view/frontend/layout"
    mkdir -p "${MODULE_PATH}/view/frontend/templates"
    mkdir -p "${MODULE_PATH}/ViewModel"
    say "  ✓ frontend_ui (Controller/, view/frontend/, ViewModel/)"
fi

# =============================================================================
# REST API — no extra dirs; webapi.xml lives in etc/
# =============================================================================
if has_surface "rest_api"; then
    say "  ✓ rest_api (etc/webapi.xml — no extra dirs)"
fi

# =============================================================================
# GraphQL
# =============================================================================
if has_surface "graphql"; then
    mkdir -p "${MODULE_PATH}/Model/Resolver/Mutation"
    mkdir -p "${MODULE_PATH}/Model/Resolver/Batch"
    say "  ✓ graphql (Model/Resolver/, Model/Resolver/Mutation/, Model/Resolver/Batch/)"
fi

# =============================================================================
# Cron
# =============================================================================
if has_surface "cron"; then
    mkdir -p "${MODULE_PATH}/Cron"
    say "  ✓ cron (Cron/)"
fi

# =============================================================================
# Queue
# =============================================================================
if has_surface "queue"; then
    mkdir -p "${MODULE_PATH}/Model/Consumer"
    mkdir -p "${MODULE_PATH}/Api/Data"
    mkdir -p "${MODULE_PATH}/Service"
    say "  ✓ queue (Model/Consumer/, Api/Data/, Service/)"
fi

# =============================================================================
# i18n (auto-included with UI surfaces)
# =============================================================================
if has_surface "i18n"; then
    mkdir -p "${MODULE_PATH}/i18n"
    say "  ✓ i18n (i18n/)"
fi

# =============================================================================
# Tests (always included for non-vendor modules)
# =============================================================================
mkdir -p "${MODULE_PATH}/Test/Unit"
mkdir -p "${MODULE_PATH}/Test/Integration"
say "  ✓ tests (Test/Unit/, Test/Integration/)"

# Summary
# =============================================================================
DIR_COUNT="$(find "${MODULE_PATH}" -type d | wc -l | tr -d ' ')"
echo "Scaffolded ${VENDOR}_${MODULE_NAME} at ${MODULE_PATH} — ${DIR_COUNT} directories; surfaces: ${SURFACES[*]}"
if [[ "$VERBOSE" == "1" ]]; then
    echo ""
    echo "Directory structure:"
    find "${MODULE_PATH}" -type d | sort | sed "s|${MODULE_PATH}|  ${MODULE_PATH}|"
    echo ""
    echo "Next: generate implementation files for each surface."
    echo ""
    echo "Note: entity-specific subdirectories (Model/ResourceModel/{Entity}/,"
    echo "  Controller/Adminhtml/{Entity}/) are created during Step 4 file generation,"
    echo "  not by this script — the entity name is not known at scaffold time."
    echo ""
fi
echo "Run scripts/verify-created.sh ${MODULE_PATH} after generation."

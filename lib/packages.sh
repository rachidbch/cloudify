#!/usr/bin/env bash
# lib/packages.sh - Package management functions for cloudify
set -Eeuo pipefail
# Extracted from cloudify monolith

[[ -n "${_CLOUDIFY_PACKAGES_LOADED:-}" ]] && return 0
_CLOUDIFY_PACKAGES_LOADED=1

# Result-line channel (Phase 4.3): pkg_depends emits one `result v1:` line per
# package attempt. Source the module here so any caller that has packages.sh
# also has the emitters; the router sources both and the guard makes the
# second load a no-op.
if [[ -z "${_CLOUDIFY_RESULTS_LOADED:-}" ]]; then
    # shellcheck source=/dev/null
    source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/results.sh"
fi

#== SCRIPT SUB-COMMANDS: PACKAGE MANAGEMENT

# Does a package exist ?
# Usage:
#   cloudify_is_package
#   Usage:
#       cloudify_is_package pkg                       # Test if package exist
function cloudify_is_package() {
    [[ $# == 0 ]] && return 1 # With no package, return false
    local dir="$CLOUDIFY_DIR/pkg/$1"
    [[ -d "$dir" ]] || return 1 # Not a package directory: rc is a real predicate
    basename "$dir"            # Output contract: the name when the package exists
}

# List packages OS tags
function cloudify_list_packages_hashtags() {
    find "$CLOUDIFY_DIR"/pkg -mindepth 2 -maxdepth 2 -name '#*' -exec basename {} \; | awk '!a[$0]++'
    local exitcode=$?
    [[ $exitcode == 0 ]] && echo @allos
    return $exitcode
}

# List packages tags
function cloudify_list_packages_tags() {
    $CLOUDIFY_IS_LOCAL && die "Error: Can't list Tags on remote hosts." 1
    find "$CLOUDIFY_DIR"/pkg -mindepth 2 -maxdepth 2 -name '@*' -exec basename {} \; | awk '!a[$0]++'
    echo @default
    echo @all
}

# List packages filtered by tags
# Usage:
#   cloudify_list_packages_by_tags
#   Usage:
#       cloudify_list_packages_by_tags  [#hashtag] [@tag...]     # Return packages with taged with ALL specified tags
#                                                              # So: cloudify_list_packages_by_tags #linux #default
#                                                              #     Returns packages taged #linux AND #default
#       cloudify_list_packages_by_tags                         # Return all packages
#       cloudify_list_packages_by_tag  pkg                     # Return pkg name if it exists
#                                                              This is useful to check if a package exist
function cloudify_list_packages_by_tags() {
    # The awk incantation is here to remove dubplicates while conserving order
    {
        local current_packages_list
        local packages_list=""
        local filter

        # Without tag filter, return all packages
        # Remove packages duplicates while retaining packages order (see awk incantation below)
        [[ $# == 0 ]] && packages_list=$(find "$CLOUDIFY_DIR"/pkg -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | tr '\n' ' ')

        # If multiple tags are given, list the packages that have all of them
        for filter in "$@"; do
            if ! [[ "$filter" == \@* || "$filter" == \#* ]]; then
                # This isn't a tag. Do nothing.
                :
            else
                # This is a tag

                # If filter is a tag, filter all packages with that tag
                if [[ $filter == @all ]]; then
                    current_packages_list=$(find "$CLOUDIFY_DIR"/pkg -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | tr '\n' ' ')
                elif [[ $filter == \#* ]]; then
                    # Platform filter: a package matches when it carries this
                    # platform tag OR carries no platform tag at all (it runs on
                    # every OS). A package tagged for a DIFFERENT OS is excluded.
                    current_packages_list=$(
                        {
                            find "$CLOUDIFY_DIR"/pkg -mindepth 2 -maxdepth 2 -name "$filter" \
                                | while read -r d; do basename "$(dirname "$d")"; done
                            comm -23 \
                                <(find "$CLOUDIFY_DIR"/pkg -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort) \
                                <(find "$CLOUDIFY_DIR"/pkg -mindepth 2 -maxdepth 2 -name '#*' \
                                    | while read -r d; do basename "$(dirname "$d")"; done | sort -u)
                        } | tr '\n' ' '
                    )
                else
                    current_packages_list=$(find "$CLOUDIFY_DIR"/pkg -mindepth 2 -maxdepth 2 -name "$filter" | while read -r d; do basename "$(dirname "$d")"; done | tr '\n' ' ')
                fi

                if [[ -z $packages_list ]]; then
                    packages_list=$current_packages_list
                else
                    # 'comm' is a standard linux utility that compares FILES line by line
                    # It is used here to find the intersection of 2 LISTS, and it
                    # REQUIRES sorted input (unsorted input drops members, warns and
                    # exits non-zero, which under `set -E` + the ERR trap fires a
                    # destructive cleanup mid-run). `grep -v '^$'` drops the empty
                    # line the `tr '\n' ' '` producers leave behind; `sort` makes
                    # the input sorted and the intersection correct.
                    packages_list=$(comm -12 <(echo "$packages_list" | tr ' ' '\n' | grep -v '^$' | sort) <(echo "$current_packages_list" | tr ' ' '\n' | grep -v '^$' | sort))
                fi
            fi
        done
        echo "$packages_list"
    } | awk '!a[$0]++'
}

# List all available packages for current platform
# Usage:
#   cloudify_list_packages                 List available packages for current OS
#   cloudify_list_packages OS              List available package for OS Operating System
function cloudify_list_packages() {
    local os="$1"
    [[ -z $os ]] && os=$(cloudify_osdetect --os)
    cloudify_list_packages_by_tags "#${os}"
}

# List default available packages for current platform
# Usage:
#   cloudify_list_packages                 List default packages for current OS
#   cloudify_list_packages OS              List default package for OS Operating System
# shellcheck disable=SC2120
function cloudify_list_default_packages() {
    local os="${1-}"
    [[ -z $os ]] && os=$(cloudify_osdetect --os)
    cloudify_list_packages_by_tags "#${os}" @default
}

# Test if a package has a recipe
function cloudify_package_has_recipe() {
    # The easiest way to do that is to call 'cloudify_package_recipe_path' and propagate its exit code
    cloudify_package_recipe_path "$1"
    return $?
}

# Print path of package recipe
# Usage:
#   cloudify_package_recipe_path package                Get the path of the recipe of package 'package'
#   cloudify_package_recipe_path package configure.sh   Resolve a specific filename (e.g. the split configure.sh)
#
# Resolves with OS/distro/version specificity. For the default filename,
# install.sh is preferred when present (split pkg, ADR-008), init.sh is the
# legacy fallback.
function cloudify_package_recipe_path() {
    local os
    local distro
    local version
    os=$(cloudify_osdetect --os)
    distro=$(cloudify_osdetect --distro)
    version=$(cloudify_osdetect --version)
    local pkg="$1"
    local explicit_filename="${2:-}"

    [[ -z $1 ]] && die "Missing argument: package name"

    # Filenames to try: explicit (e.g. configure.sh), or install.sh preferred
    # for split pkgs with init.sh as legacy fallback (ADR-008 back-compat).
    local -a filenames=()
    if [[ -n "$explicit_filename" ]]; then
        filenames=("$explicit_filename")
    elif [[ -f "$CLOUDIFY_DIR/pkg/$pkg/install.sh" ]]; then
        filenames=(install.sh init.sh)
    else
        filenames=(init.sh)
    fi

    # Return recipe file (gives higher priority to recipes with higher specificity)
    local recipe
    local filename
    for filename in "${filenames[@]}"; do
        recipe="$CLOUDIFY_DIR/pkg/${pkg}/${version}.${distro}.${os}.${filename}"
        [[ -n $version ]] && [[ -n $distro ]] && [[ -n $os ]] &&
            [[ -f "$recipe" ]] && echo "$recipe" && return 0

        recipe="$CLOUDIFY_DIR/pkg/${pkg}/${distro}.${os}.${filename}"
        [[ -n $distro ]] && [[ -n $os ]] &&
            [[ -f "$recipe" ]] && echo "$recipe" && return 0

        recipe="$CLOUDIFY_DIR/pkg/${pkg}/${os}.${filename}"
        [[ -n $os ]] &&
            [[ -f "$recipe" ]] && echo "$recipe" && return 0

        recipe="$CLOUDIFY_DIR/pkg/${pkg}/${filename}"
        [[ -f "$recipe" ]] && echo "$recipe" && return 0
    done

    return 1 # No path found
}

# Resolve the configure.sh path of a split package (run phase, ADR-008).
# Returns 1 when the package has no configure.sh (no split).
# Usage: configure_path=$(cloudify_package_configure_path "$pkg") || die ...
function cloudify_package_configure_path() {
    cloudify_package_recipe_path "$1" configure.sh
}

# Resolve the optional uninstall.sh path of a package.
# Returns 1 when the package has no uninstall leg (cloudify refuses to guess).
# Usage: uninstall_path=$(cloudify_package_uninstall_path "$pkg") || die ...
function cloudify_package_uninstall_path() {
    cloudify_package_recipe_path "$1" uninstall.sh
}

# Configure (run-phase only) one or more packages — for split pkgs (ADR-008).
# Runs configure.sh (rewrite unit, restart, resolve secrets) with no install
# guard. Errors clearly for non-split packages. Verify-hook runs after.
# Usage: cloudify_configure_package pkg [pkg...]
function cloudify_configure_package() {
    local pkg
    local configure_path
    local -a failed_packages=()
    # The child's checkout line: once per process, before package work.
    cloudify_results_print_checkout
    for pkg in "$@"; do
        if [[ "$pkg" == @* || "$pkg" == \#* ]]; then
            msg "${RED}Error: Illegal tag. Cloudify_configure_package does not accept tags as arguments. Ignoring \"$pkg\".${RESET}"
            continue
        fi
        msg "${GREEN}Configuring ${pkg%%*( )} cloudify package${RESET}"
        local _cfg_rc=0 _cfg_verif=not-run _cfg_version
        _cfg_version=$(_cloudify_result_version_of "$pkg")
        if configure_path=$(cloudify_package_configure_path "$pkg"); then
            # Run-phase only: no install guard, no FORCE/CLEAR_DATA semantics.
            # shellcheck source=/dev/null
            ( _CLOUDIFY_PKG_DEPTH=1 source "$configure_path" ) || _cfg_rc=$?
        else
            die "Package $pkg has no configure.sh — it is not a split package (no install/run separation). Nothing to configure; use install."
        fi
        # Verification hook (ADR-004) runs after configure too.
        if [[ "$_cfg_rc" -eq 0 && "${CLOUDIFY_NO_VERIFY:-}" != "true" ]]; then
            if _cloudify_run_verify "$pkg"; then _cfg_verif=ok; else _cfg_verif=failed; _cfg_rc=1; fi
        fi
        cloudify_result_emit - "$pkg" reconfigure configure "$_cfg_rc" "$_cfg_verif" "$_cfg_version"
        (( _cfg_rc != 0 )) && failed_packages+=("$pkg")
    done
    if [[ ${#failed_packages[@]} -gt 0 ]]; then
        msg "${RED}Failed packages: ${failed_packages[*]}${RESET}"
        return 1
    fi
    ${SKIPDONEMESSAGE:-false} || cloudify_print_done
}

# Print package recipe (ie the content of package's recipe file)
function cloudify_print_package_recipe() {
    # Show module code of packages
    local package_recipe_path
    for pkg in "$@"; do
        if cloudify_is_package "$pkg"; then
            package_recipe_path=$(cloudify_package_recipe_path "$pkg")
            if [[ -n $package_recipe_path ]]; then
                msg "${GREEN}${pkg%%*( )} cloudify package code\n${RESET}"
                msg "${GREEN}>> Recipe: ${package_recipe_path}${RESET}"
                cat "$package_recipe_path"
                # We use bash expansion to trim spaces at the end of the package name
                # Kept this line because it was doing fine with this weird variable subsitution incantation that I don't understand
                # Something tells me that this was fixing a bug that has yet to come and bite me....
                # cat "$CLOUDIFY_DIR"/pkg/${pkg%%*( )}/${pkg_init_file}
            else
                msg "${GREEN}No recipe found for package \"${pkg}\".${RESET}"
            fi
        else
            msg "${RED}Error: \"${pkg}\" isn't a known package.${RESET}"
        fi
    done
}

# Install default packages for current platform
# =Note= This will fail if executed on remote host. This is expected.
function cloudify_install_default_packages {
    local pkg
    # Framework attribution: the @default set reports parent=@defaults on its
    # result lines (design: framework work reports truthfully). Consumed at
    # runtime by pkg_depends -> cloudify_result_emit.
    # shellcheck disable=SC2034
    CLOUDIFY_RESULT_PARENT=@defaults
    # shellcheck disable=SC2119
    for pkg in $(cloudify_list_default_packages); do
        msg "${GREEN}Installing ${pkg%%*( )} cloudify package${RESET}"
        pkg_depends "$pkg"
    done
    cloudify_print_done
}

# Install package or packages
# Usage:
#   cloudify_install_package  pkg [pkg...]                      Install one or serveral packages designated by name
#                                                               Tags can't be used as arguments of cloudify_install_packages
function cloudify_install_package {
    # The child's checkout line: what code this host runs, before any package
    # work (the executed-code check consumes it). Printed once per process.
    cloudify_results_print_checkout
    # Install specific packages
    local pkg
    for pkg in "$@"; do
        if [[ "$pkg" != @* && "$pkg" != \#* ]]; then
            # Current pkg isn't a tag
            msg "${GREEN}Installing ${pkg%%*( )} cloudify package${RESET}"
            pkg_depends "$pkg"
        else
            # Current pkg is a tag. Log Error and ignore
            msg "${RED}Error: Illegal tag. Cloudify_install_package does't accept tags as arguments. Ignoring \"$pkg\" Installation.${RESET}"
            # # Current argument is a tag
            # local tag="$pkg"
            # msg "${GREEN}Installing ${pkg%%*( )} cloudify packages${RESET}"
            # for pkg in $(packages "$tag"); do
            # cloudify_install_package "$pkg"
            # done
        fi
    done
    ${SKIPDONEMESSAGE:-false} || cloudify_print_done
}

# cloudify_ensure_yq - make sure mikefarah yq v4 is installed. Package
# declarations (.remote-vars.yaml) are read with it on the controller AND on every
# target host, because the host-side child re-enumerates them (Secret capture to
# securevault, ADR-047). `cloudify init` calls this on every run, before its
# once-per-machine cookie, so hosts set up before yq was needed get it too.
# Silent and instant when yq v4 is already there.
function cloudify_ensure_yq() {
    case "$(yq --version 2>&1)" in
        *mikefarah*" v4."*) return 0 ;;
    esac
    # The install path needs the tmp and log dirs; the router defines this.
    declare -F cloudify_init_paths >/dev/null && cloudify_init_paths
    msg "${GREEN}Installing mikefarah yq v4 (needed to read package declarations)${RESET}"
    SKIPDONEMESSAGE=true cloudify_install_package yq
    case "$(yq --version 2>&1)" in
        *mikefarah*" v4."*) return 0 ;;
    esac
    die "Could not install mikefarah yq v4 (https://github.com/mikefarah/yq); package declarations cannot be read without it."
}

# Uninstall Default packages
function cloudify_uninstall_default_packages {
    die "Uninstall package features not ready." 1
}
# Uninstall one or several packages by name.
# Runs the package's optional uninstall.sh. No uninstall leg = clear error and
# no action (never guess a teardown). Dependencies are NEVER removed here (they
# may be shared); orphan cleanup is consent-gated future work. Verify is not run.
# Usage: cloudify_uninstall_package pkg [pkg...]
function cloudify_uninstall_package {
    local pkg uninstall_path
    local -a failed_packages=()
    cloudify_results_print_checkout
    for pkg in "$@"; do
        if [[ "$pkg" == @* || "$pkg" == \#* ]]; then
            msg "${RED}Error: Illegal tag. cloudify_uninstall_package does not accept tags. Ignoring \"$pkg\".${RESET}"
            continue
        fi
        if [[ ! -d "$CLOUDIFY_DIR/pkg/$pkg" ]]; then
            msg "${RED}Error: Not a cloudify package: $pkg${RESET}"
            failed_packages+=("$pkg")
            cloudify_result_emit - "$pkg" teardown uninstall 1 not-run unknown
            continue
        fi
        msg "${GREEN}Uninstalling $pkg cloudify package${RESET}"
        local _un_rc=0 _un_version
        _un_version=$(_cloudify_result_version_of "$pkg")
        if uninstall_path=$(cloudify_package_uninstall_path "$pkg"); then
            # shellcheck source=/dev/null
            ( _CLOUDIFY_PKG_DEPTH=1 source "$uninstall_path" ) || _un_rc=$?
        else
            msg "${RED}Error: Package $pkg has no uninstall.sh — refusing to guess a teardown. Nothing was changed.${RESET}"
            _un_rc=1
        fi
        cloudify_result_emit - "$pkg" teardown uninstall "$_un_rc" not-run "$_un_version"
        (( _un_rc != 0 )) && failed_packages+=("$pkg")
    done
    if [[ ${#failed_packages[@]} -gt 0 ]]; then
        msg "${RED}Failed packages: ${failed_packages[*]}${RESET}"
        return 1
    fi
}

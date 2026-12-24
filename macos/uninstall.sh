#!/bin/bash
set -euo pipefail

fail() {
    echo "Error: $*" >&2
    exit 1
}

app="/Applications/TailRemote.app"
app_binary="$app/Contents/MacOS/TailRemote"
bundle_id="com.reddawn.tailremote"
daemon_label="com.reddawn.tailremote.daemon"
daemon_plist="/Library/LaunchDaemons/${daemon_label}.plist"
[[ "$(id -u)" != "0" ]] || fail "run this uninstaller from your regular account, not as root"
[[ -x "$app_binary" ]] || fail "TailRemote.app was not found at $app"
[[ "$(sudo /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Contents/Info.plist" 2>/dev/null || true)" == "$bundle_id" ]] \
    || fail "the app at $app is not TailRemote"
command -v dscl >/dev/null 2>&1 || fail "dscl is required to enumerate local accounts"
sudo -v

declare -a user_names=()
declare -a user_homes=()
declare -a user_uids=()
declare -a user_installed_binaries=()
declare -a trash_paths=()
declare -a trash_owners=()
declare -a trash_homes=()
declare -a trash_targets=()

path_exists() {
    sudo test -e "$1" || sudo test -L "$1"
}

add_trash_item() {
    local path="$1"
    local owner="$2"
    local home="$3"
    path_exists "$path" || return 0
    local name target suffix=0
    name=$(basename "$path")
    target="$home/.Trash/$name"
    while path_exists "$target"; do
        suffix=$((suffix + 1))
        target="$home/.Trash/${name} (TailRemote ${suffix})"
    done
    trash_paths+=("$path")
    trash_owners+=("$owner")
    trash_homes+=("$home")
    trash_targets+=("$target")
}

for user_name in $(dscl . -list /Users); do
    [[ "$user_name" != "root" ]] || continue
    user_uid=$(id -u "$user_name" 2>/dev/null) || continue
    (( user_uid >= 500 )) || continue
    user_home=$(dscl . -read "/Users/$user_name" NFSHomeDirectory 2>/dev/null | sed 's/^NFSHomeDirectory: //')
    [[ -n "$user_home" && "$user_home" != "/var/empty" && -d "$user_home" ]] || continue
    user_names+=("$user_name")
    user_homes+=("$user_home")
    user_uids+=("$user_uid")

    user_app="$user_home/Applications/TailRemote.app"
    user_app_binary="$user_app/Contents/MacOS/TailRemote"
    user_app_is_tailremote=false
    if [[ "$(sudo /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$user_app/Contents/Info.plist" 2>/dev/null || true)" == "$bundle_id" ]]; then
        add_trash_item "$user_app" "$user_name" "$user_home"
        user_installed_binaries+=("$user_app_binary")
        user_app_is_tailremote=true
    fi
    add_trash_item "$user_home/Library/Application Support/TailRemote" "$user_name" "$user_home"
    add_trash_item "$user_home/Library/Preferences/$bundle_id.plist" "$user_name" "$user_home"
    add_trash_item "$user_home/Library/Caches/$bundle_id" "$user_name" "$user_home"
    add_trash_item "$user_home/Library/HTTPStorages/$bundle_id" "$user_name" "$user_home"
    add_trash_item "$user_home/Library/WebKit/$bundle_id" "$user_name" "$user_home"
    add_trash_item "$user_home/Library/Saved Application State/$bundle_id.savedState" "$user_name" "$user_home"

    by_host="$user_home/Library/Preferences/ByHost"
    if sudo test -d "$by_host"; then
        while IFS= read -r -d '' item; do
            add_trash_item "$item" "$user_name" "$user_home"
        done < <(sudo find "$by_host" -maxdepth 1 -type f -name "$bundle_id.*.plist" -print0)
    fi

    cli_link="$user_home/.local/bin/tailremote"
    if sudo test -L "$cli_link"; then
        cli_target=$(sudo readlink "$cli_link")
        if [[ "$cli_target" == "$app_binary" || ( "$user_app_is_tailremote" == true && "$cli_target" == "$user_app_binary" ) ]]; then
            add_trash_item "$cli_link" "$user_name" "$user_home"
        fi
    fi

    user_temp=$(sudo -u "$user_name" env HOME="$user_home" getconf DARWIN_USER_TEMP_DIR)
    if sudo test -d "$user_temp"; then
        while IFS= read -r -d '' item; do
            add_trash_item "$item" "$user_name" "$user_home"
        done < <(sudo find "$user_temp" -mindepth 1 -maxdepth 1 \( \
            -name "TailRemoteClipboard" -o \
            -name "TailRemote-download-*" -o \
            -name "TailRemote-Update-*" \
        \) -print0)
    fi
done

[[ "${#user_names[@]}" -gt 0 ]] || fail "no local user accounts with home directories were found"

current_home=$(dscl . -read "/Users/$(id -un)" NFSHomeDirectory | sed 's/^NFSHomeDirectory: //')
add_trash_item "$app" "$(id -un)" "$current_home"
add_trash_item "$daemon_plist" "$(id -un)" "$current_home"
add_trash_item "/var/db/receipts/${bundle_id}.bom" "$(id -un)" "$current_home"
add_trash_item "/var/db/receipts/${bundle_id}.plist" "$(id -un)" "$current_home"
if sudo test -L /opt/homebrew/bin/tailremote; then
    global_cli_target=$(sudo readlink /opt/homebrew/bin/tailremote)
    global_cli_is_tailremote=false
    if [[ "$global_cli_target" == "$app_binary" ]]; then
        global_cli_is_tailremote=true
    else
        for installed_binary in "${user_installed_binaries[@]}"; do
            if [[ "$global_cli_target" == "$installed_binary" ]]; then
                global_cli_is_tailremote=true
                break
            fi
        done
    fi
    if [[ "$global_cli_is_tailremote" == true ]]; then
        add_trash_item "/opt/homebrew/bin/tailremote" "$(id -un)" "$current_home"
    fi
fi

for user_uid in "${user_uids[@]}"; do
    if pgrep -u "$user_uid" -x TailRemote >/dev/null 2>&1; then
        fail "TailRemote is running in at least one account. Quit it for every user, then run this uninstaller again."
    fi
done

printf 'TailRemote items to move to Trash:\n'
if [[ "${#trash_paths[@]}" -eq 0 ]]; then
    printf '  (none)\n'
else
    for i in "${!trash_paths[@]}"; do
        path=${trash_paths[$i]}
        target=${trash_targets[$i]}
        owner=${trash_owners[$i]}
        if sudo test -d "$path" && ! sudo test -L "$path"; then
            while IFS= read -r -d '' item; do
                relative=${item#"$path"}
                printf '  [%s] %s\n' "$owner" "$item"
                printf '      -> %s%s\n' "$target" "$relative"
            done < <(sudo find "$path" -print0)
        else
            printf '  [%s] %s\n' "$owner" "$path"
            printf '      -> %s\n' "$target"
        fi
    done
fi
printf '\nOther TailRemote state to remove:\n'
printf '  - Login-item and privileged-daemon registrations for each local account\n'
printf '  - TailRemote permission grants for each local account\n'
if [[ -d /var/run/tailremote ]]; then
    printf '  - Transient system socket directory /var/run/tailremote (removed; it cannot be moved to Trash)\n'
fi
printf '\nCopied or downloaded files in Downloads, Desktop, or custom folders will be left alone.\n'
printf 'macOS unified system logs and the downloaded installer/source files are not removed.\n'
printf '\nType yes to move the listed items to Trash and remove the other TailRemote state: '
IFS= read -r confirmation
case "$confirmation" in
    [Yy][Ee][Ss]) ;;
    *)
        echo "Cancelled; nothing was changed."
        exit 0
    ;;
esac

for i in "${!user_names[@]}"; do
    user_name=${user_names[$i]}
    user_home=${user_homes[$i]}
    printf 'Unregistering TailRemote services for %s...\n' "$user_name"
    sudo -u "$user_name" env HOME="$user_home" "$app_binary" uninstall-services
    sudo -u "$user_name" env HOME="$user_home" tccutil reset All "$bundle_id"
done

if sudo launchctl print "system/$daemon_label" >/dev/null 2>&1; then
    sudo launchctl bootout "system/$daemon_label" || fail "could not stop the TailRemote privileged daemon"
fi

if [[ -d /var/run/tailremote ]]; then
    sudo rm -rf /var/run/tailremote
fi

for i in "${!trash_paths[@]}"; do
    path=${trash_paths[$i]}
    owner=${trash_owners[$i]}
    home=${trash_homes[$i]}
    target=${trash_targets[$i]}
    if path_exists "$path"; then
        path_exists "$target" && fail "Trash destination appeared after confirmation: $target"
        sudo -u "$owner" mkdir -p "$home/.Trash"
        if [[ "$path" == "$app" ]]; then
            sudo ditto "$path" "$target"
            sudo test -x "$target/Contents/MacOS/TailRemote" \
                || fail "could not verify the app bundle in Trash at $target; original app was preserved"
            sudo rm -rf "$path"
        else
            sudo mv "$path" "$target"
            path_exists "$path" && fail "failed to move $path; it remains in place"
        fi
        path_exists "$target" || fail "expected Trash item is missing at $target"
        if sudo test -L "$target"; then
            sudo chown -h "$owner" "$target"
        else
            sudo chown -R "$owner" "$target"
        fi
    fi
done

path_exists "$app" && fail "TailRemote.app remains at $app; it was not fully uninstalled"
echo "TailRemote app-owned files are in the listed Trash locations. Empty Trash when you are ready."

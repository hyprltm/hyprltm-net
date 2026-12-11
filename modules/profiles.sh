# =============================================================================
#                     CONNECTION PROFILE MANAGEMENT
# =============================================================================

forget_connection() {
    local chosen_connection_name="$1"
    local connection_uuid="$2"
    local sure delete_output

    sure=$(printf '%s\n' "$icon_close $tr_back" "$icon_check $tr_forget_connection_confirm" |
        display_menu 4 "$tr_forget_connection_sure_prompt_1$(single_line_text "$chosen_connection_name")$tr_forget_connection_sure_prompt_2" "")

    if [ -z "$sure" ] || [ "$sure" = "$icon_close $tr_back" ]; then return 1; fi
    if [ "$sure" = "$icon_check $tr_forget_connection_confirm" ]; then
        if ! delete_output=$(nmcli connection delete uuid "$connection_uuid" 2>&1); then
            printf '%s\n' "$tr_failed_forget${delete_output:+ ($delete_output)}"
            return 2
        fi
        return 0
    fi
    return 1
}

rename_connection() {
    local connection_uuid="$1"
    local new_name
    new_name=$(echo "" | display_menu 5 "$tr_rename_connection_prompt" "")

    if [ -z "$new_name" ]; then return 2; fi

    nmcli connection modify uuid "$connection_uuid" connection.id "$new_name"
    return $?
}

# Usage: connection_modify <uuid> <property> [value ...]
# Captures nmcli's text so a failed edit can be reported instead of the menu
# silently redrawing with the old value.
connection_modify() {
    local connection_uuid="$1"
    shift
    nmcli connection modify uuid "$connection_uuid" "$@" 2>&1
}

# The secret a profile owns is the one this application can replace. A secret flagged
# agent owned or not saved is supplied or discarded elsewhere, so it has no editable
# value, and an unsupported EAP method has no password prompt here.
# Usage: connection_secret_kind <uuid> [connection_type]
# Prints wifi-psk, wifi-wep, wifi-8021x, or wireguard-private-key, or nothing.
connection_secret_kind() {
    local connection_uuid="$1"
    local connection_type="${2:-}"
    local key_management secret_flags

    [ -n "$connection_type" ] || connection_type=$(nmcli -g connection.type connection show "$connection_uuid") || return 1

    case "$connection_type" in
        802-11-wireless)
            key_management=$(nmcli -e no -g 802-11-wireless-security.key-mgmt connection show "$connection_uuid") || return 1
            case "$key_management" in
                wpa-psk|sae)
                    secret_flags=$(nmcli -e no -g 802-11-wireless-security.psk-flags connection show "$connection_uuid") || return 1
                    [ "$secret_flags" = "0" ] || return 1
                    printf 'wifi-psk\n'
                    ;;
                none)
                    # key-mgmt none is also an open network. The key type is the
                    # discriminator, because an open profile has no WEP properties.
                    # A failed or unknown WEP query stays fail-closed: no editable
                    # WEP secret is offered rather than guessing from the key-mgmt.
                    wifi_profile_has_wep_key "$connection_uuid" || return 1
                    secret_flags=$(nmcli -e no -g 802-11-wireless-security.wep-key-flags connection show "$connection_uuid") || return 1
                    [ "$secret_flags" = "0" ] || return 1
                    printf 'wifi-wep\n'
                    ;;
                wpa-eap|wpa-eap-suite-b-192|ieee8021x)
                    local eap_method identity
                    eap_method=$(nmcli -e no -g 802-1x.eap connection show "$connection_uuid") || return 1
                    case "$eap_method" in
                        peap|ttls) ;;
                        *) return 1 ;;
                    esac
                    # Without an identity, nmcli cannot supply the password from a
                    # passwd-file and NetworkManager asks a secret agent.
                    identity=$(nmcli -e no -g 802-1x.identity connection show "$connection_uuid") || return 1
                    [ -n "$identity" ] || return 1
                    secret_flags=$(nmcli -e no -g 802-1x.password-flags connection show "$connection_uuid") || return 1
                    [ "$secret_flags" = "0" ] || return 1
                    printf 'wifi-8021x\n'
                    ;;
                *) return 1 ;;
            esac
            ;;
        wireguard)
            secret_flags=$(nmcli -e no -g wireguard.private-key-flags connection show "$connection_uuid") || return 1
            [ "$secret_flags" = "0" ] || return 1
            printf 'wireguard-private-key\n'
            ;;
        *) return 1 ;;
    esac
}

# Usage: connection_secret_property <kind> <uuid>
connection_secret_property() {
    case "$1" in
        wifi-psk) printf '802-11-wireless-security.psk\n' ;;
        wifi-wep)
            local index
            index=$(wep_key_index "$2") || return 1
            printf '802-11-wireless-security.wep-key%s\n' "$index"
            ;;
        wifi-8021x) printf '802-1x.password\n' ;;
        wireguard-private-key) printf 'wireguard.private-key\n' ;;
        *) return 1 ;;
    esac
}

# Usage: connection_secret_flags_property <kind>
connection_secret_flags_property() {
    case "$1" in
        wifi-psk) printf '802-11-wireless-security.psk-flags\n' ;;
        wifi-wep) printf '802-11-wireless-security.wep-key-flags\n' ;;
        wifi-8021x) printf '802-1x.password-flags\n' ;;
        wireguard-private-key) printf 'wireguard.private-key-flags\n' ;;
        *) return 1 ;;
    esac
}

# Usage: connection_secret_label <kind>
connection_secret_label() {
    case "$1" in
        wifi-psk|wifi-8021x) printf '%s\n' "$tr_edit_password_message" ;;
        wifi-wep) printf '%s\n' "$tr_edit_wep_key_message" ;;
        wireguard-private-key) printf '%s\n' "$tr_edit_private_key_message" ;;
        *) return 1 ;;
    esac
}

# Usage: connection_secret_prompt <kind>
connection_secret_prompt() {
    case "$1" in
        wifi-psk) printf '%s\n' "$tr_ask_password_prompt" ;;
        wifi-wep) printf '%s\n' "$tr_wifi_wep_key_prompt" ;;
        wifi-8021x) printf '%s\n' "$tr_8021x_password_prompt" ;;
        wireguard-private-key) printf '%s\n' "$tr_wireguard_private_key_prompt" ;;
        *) return 1 ;;
    esac
}

# Usage: connection_secret_validate <uuid> <kind> <value>
# Returns 0 when the value can be stored. On failure it prints the message to show.
connection_secret_validate() {
    local connection_uuid="$1"
    local kind="$2"
    local value="$3"
    local key_management wep_key_type

    # Rofi input is single line, but a pasted value must not corrupt the passwd-file.
    case "$value" in
        *$'\n'*|*$'\r'*)
            printf '%s\n' "$tr_secret_invalid_character"
            return 1
            ;;
    esac

    case "$kind" in
        wifi-psk)
            key_management=$(nmcli -e no -g 802-11-wireless-security.key-mgmt connection show "$connection_uuid") || {
                printf '%s\n' "$tr_secret_not_stored"
                return 1
            }
            if [ "$key_management" = "sae" ]; then
                if is_valid_sae_password "$value"; then return 0; fi
            elif is_valid_wpa_psk "$value"; then
                return 0
            fi
            printf '%s\n' "$tr_wpa_psk_invalid"
            return 1
            ;;
        wifi-wep)
            wep_key_type=$(nmcli -e no -g 802-11-wireless-security.wep-key-type connection show "$connection_uuid") || {
                printf '%s\n' "$tr_secret_not_stored"
                return 1
            }
            case "$wep_key_type" in
                key)
                    case "${#value}" in
                        5|13) return 0 ;;
                        10|26)
                            if [[ "$value" =~ ^[0-9A-Fa-f]+$ ]]; then return 0; fi
                            ;;
                    esac
                    ;;
                passphrase)
                    [ -n "$value" ] && return 0
                    ;;
            esac
            printf '%s\n' "$tr_wep_key_type_mismatch"
            return 1
            ;;
        wifi-8021x)
            [ -n "$value" ] && return 0
            printf '%s\n' "$tr_secret_required"
            return 1
            ;;
        wireguard-private-key)
            # A Curve25519 private key is 32 bytes, which is 44 base64 characters.
            if [[ "$value" =~ ^[A-Za-z0-9+/]{43}=$ ]] &&
               [ "$(printf '%s' "$value" | base64 -d 2>/dev/null | wc -c)" -eq 32 ]; then
                return 0
            fi
            printf '%s\n' "$tr_wireguard_key_invalid"
            return 1
            ;;
        *)
            return 1
            ;;
    esac
}

# Usage: connection_secret_updated_summary <kind>
connection_secret_updated_summary() {
    case "$1" in
        wifi-wep) printf '%s\n' "$tr_wep_key_updated_summary" ;;
        wireguard-private-key) printf '%s\n' "$tr_private_key_updated_summary" ;;
        *) printf '%s\n' "$tr_password_updated_summary" ;;
    esac
}

# Usage: connection_secret_updated_body <kind> <name>
connection_secret_updated_body() {
    local name="$2"

    case "$1" in
        wifi-wep) printf '%s\n' "$tr_wep_key_updated_body '$name'" ;;
        wireguard-private-key) printf '%s\n' "$tr_private_key_updated_body '$name'" ;;
        *) printf '%s\n' "$tr_password_updated_body '$name'" ;;
    esac
}

# Usage: connection_secret_update_failed_summary <kind>
connection_secret_update_failed_summary() {
    case "$1" in
        wifi-wep) printf '%s\n' "$tr_wep_key_update_failed_summary" ;;
        wireguard-private-key) printf '%s\n' "$tr_private_key_update_failed_summary" ;;
        *) printf '%s\n' "$tr_password_update_failed_summary" ;;
    esac
}

# Usage: connection_secret_update_failed_body <kind> <name>
connection_secret_update_failed_body() {
    local name="$2"

    case "$1" in
        wifi-wep) printf '%s\n' "$tr_wep_key_update_failed_body '$name'" ;;
        wireguard-private-key) printf '%s\n' "$tr_private_key_update_failed_body '$name'" ;;
        *) printf '%s\n' "$tr_password_update_failed_body '$name'" ;;
    esac
}

# Usage: restore_connection_secret <uuid> <kind> <secret> <identity>
# Clears whatever the failed store left behind and writes the old value back.
# Success is decided by the read-back, because a timed out activation still stores
# the secret.
restore_connection_secret() {
    local connection_uuid="$1"
    local kind="$2"
    local secret_value="$3"
    local identity="$4"
    local secret_property flags_property read_back

    secret_property=$(connection_secret_property "$kind" "$connection_uuid") || return 1
    flags_property=$(connection_secret_flags_property "$kind") || return 1

    nmcli_clear_stored_secret "$connection_uuid" "$flags_property" "$secret_property" || true
    nmcli_store_secret "$connection_uuid" "$secret_property" "$secret_value" "$identity" >/dev/null 2>&1 || true

    read_back=$(nmcli_read_stored_secret "$connection_uuid" "$secret_property" "$flags_property") || return 1
    [ "$read_back" = "$secret_value" ]
}

# Usage: edit_connection_secret <uuid> <name> [station|hotspot]
# Replaces the one secret the profile owns without putting it on any command line.
# passwd-file exists only on connection up, so the profile is activated to store
# the value; the user confirms that before anything is cleared.
edit_connection_secret() {
    local connection_uuid="$1"
    local connection_name="$2"
    local context="${3:-station}"
    local kind secret_property flags_property prompt value identity=""
    local old_secret="" old_status=0 validation_message activation_output=""
    local secret_file read_back read_status activation_status
    local -a secret_lines=()

    # Checked before the prompt: a profile without an editable secret cannot store
    # the value, and reporting success for a discarded one would be a lie.
    kind=$(connection_secret_kind "$connection_uuid")
    if [ -z "$kind" ]; then
        send_notification "$tr_password_update_failed_summary" "$tr_password_update_failed_body '$connection_name'" "error"
        return 1
    fi

    secret_property=$(connection_secret_property "$kind" "$connection_uuid") || return 1
    flags_property=$(connection_secret_flags_property "$kind") || return 1
    prompt=$(connection_secret_prompt "$kind") || return 1

    case "$kind" in
        wifi-wep)
            # The WEP create flow uses the same hidden input and no action menu.
            value=$(echo "" | display_menu 3 "$prompt" "")
            ;;
        wifi-8021x|wireguard-private-key)
            value=$(ask_password "$prompt" "$prompt")
            ;;
        *)
            value=$(ask_password)
            ;;
    esac
    [ -n "$value" ] || return 1

    if ! validation_message=$(connection_secret_validate "$connection_uuid" "$kind" "$value"); then
        show_message "$validation_message"
        return 1
    fi

    local warning_body
    if [ "$context" = "hotspot" ]; then
        warning_body="$tr_secret_reactivate_hotspot_body '$connection_name'"
    else
        warning_body="$tr_secret_reactivate_body '$connection_name'"
    fi
    if ! show_warning_dialog "$icon_warning $tr_secret_reactivate_title" "$warning_body" >/dev/null; then
        return 1
    fi

    if [ "$kind" = "wifi-8021x" ]; then
        identity=$(nmcli -e no -g 802-1x.identity connection show "$connection_uuid") || identity=""
        if [ -z "$identity" ]; then
            send_notification "$tr_password_update_failed_summary" "$tr_password_update_failed_body '$connection_name'" "error"
            return 1
        fi
    fi

    # Reading the old value is what makes a restore possible. A failed read is not
    # an empty secret, so it aborts before the clear.
    old_secret=$(nmcli_read_stored_secret "$connection_uuid" "$secret_property" "$flags_property")
    old_status=$?
    if [ "$old_status" -eq 2 ]; then
        send_notification "$tr_password_update_failed_summary" "$tr_password_update_failed_body '$connection_name'" "error"
        return 1
    fi

    # The file is created before the clear: if it cannot be written, the old secret
    # is still in the profile.
    [ -z "$identity" ] || secret_lines+=("802-1x.identity:$identity")
    secret_lines+=("$secret_property:$value")
    if ! secret_file=$(nmcli_write_secret_file "${secret_lines[@]}"); then
        show_message "$tr_secret_not_stored"
        return 1
    fi

    if ! nmcli_clear_stored_secret "$connection_uuid" "$flags_property" "$secret_property"; then
        rm -f "$secret_file"
        # A failed clear can leave the profile empty, so the old value is written
        # back whenever it was readable.
        if [ -z "$old_secret" ]; then
            show_message "$tr_secret_not_stored"
        elif restore_connection_secret "$connection_uuid" "$kind" "$old_secret" "$identity"; then
            show_message "$tr_secret_not_stored $tr_secret_restored"
        else
            show_message "$tr_secret_not_stored $tr_secret_restore_failed"
        fi
        return 1
    fi

    activation_output=$(nmcli_activate_secret_file "$connection_uuid" "$secret_file" 2>&1)
    activation_status=$?
    rm -f "$secret_file"
    activation_output=$(redact_secrets "$activation_output" "$value" "$old_secret")

    read_back=$(nmcli_read_stored_secret "$connection_uuid" "$secret_property" "$flags_property")
    read_status=$?
    if [ "$read_status" -eq 0 ] && [ "$read_back" = "$value" ]; then
        if [ "$activation_status" -eq 0 ]; then
            send_notification "$(connection_secret_updated_summary "$kind")" "$(connection_secret_updated_body "$kind" "$connection_name")"
        else
            send_notification "$(connection_secret_updated_summary "$kind")" "$tr_secret_saved_activation_failed"
        fi
        return 0
    fi

    # The new value did not stay. Put the old one back when it was readable.
    local restore_note=""
    if [ -n "$old_secret" ]; then
        if restore_connection_secret "$connection_uuid" "$kind" "$old_secret" "$identity"; then
            restore_note="$tr_secret_restored"
        else
            restore_note="$tr_secret_restore_failed"
        fi
    fi

    local failure_message
    failure_message="$(connection_secret_update_failed_body "$kind" "$connection_name"): $tr_secret_not_stored"
    [ -z "$restore_note" ] || failure_message="$failure_message $restore_note"
    [ -z "$activation_output" ] || failure_message="$failure_message $activation_output"
    send_notification "$(connection_secret_update_failed_summary "$kind")" "$failure_message" "error"
    return 1
}

# --- IP Configuration ---

menu_addresses() {
    local connection_uuid="$1"
    local ipv="$2"
    local -a addresses_list
    local sure chosen modify_output

    while true; do
        # -e no keeps IPv6 colons literal; the chosen row is passed back to connection modify.
        mapfile -t addresses_list < <(nmcli -e no --get-values "ipv${ipv}.addresses" connection show "$connection_uuid" | sed 's/,/\n/g')
        local -a options=("${addresses_list[@]}")
        options+=("$icon_close $tr_back")

        chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_menu_addresses_prompt" "$icon_address")

        if [ -z "$chosen" ] || [[ "$chosen" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        local found=0
        for addr in "${addresses_list[@]}"; do
            if [ "$chosen" = "$addr" ]; then
                found=1
                local remove_prompt remove_icon="$icon_warning"
                local remove_form=1
                if [ ${#addresses_list[@]} -eq 1 ]; then
                    # The last-address warning is a full sentence plus the address, too
                    # long for the single-line input-bar prompt. The message card wraps it
                    # the same way the automatic-addressing warning does.
                    remove_prompt="$tr_menu_addresses_last_sure $chosen"
                    remove_form=4
                    remove_icon=""
                else
                    remove_prompt="$tr_menu_addresses_sure_prompt_1${chosen}$tr_menu_addresses_sure_prompt_2"
                fi
                sure=$(printf '%s\n' "$icon_close $tr_back" "$icon_check $tr_remove" | display_menu "$remove_form" "$remove_prompt" "$remove_icon")
                if [ -z "$sure" ] || [ "$sure" = "$icon_close $tr_back" ]; then continue; fi
                if [ "$sure" = "$icon_check $tr_remove" ]; then
                    if ! modify_output=$(connection_modify "$connection_uuid" "-ipv${ipv}.addresses" "$chosen"); then
                        show_error_dialog "$modify_output"
                        break
                    fi
                    if [ ${#addresses_list[@]} -eq 1 ]; then
                        if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.gateway" ''); then
                            show_error_dialog "$modify_output"
                            break
                        fi
                        if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.method" auto); then
                            show_error_dialog "$modify_output"
                            break
                        fi
                    fi
                fi
                break
            fi
        done

        if [ "$found" -eq 0 ]; then
            if [ "$ipv" = "6" ]; then
                if ! is_valid_ipv6_cidr_list "$chosen"; then
                    chosen=$(ask_validated_value \
                        "$tr_menu_addresses_prompt" is_valid_ipv6_cidr_list \
                        "$tr_invalid_ipv6_address" "$chosen") || continue
                fi
            else
                if ! is_valid_ipv4_cidr_list "$chosen"; then
                    chosen=$(ask_validated_value \
                        "$tr_menu_addresses_prompt" is_valid_ipv4_cidr_list \
                        "$tr_invalid_ipv4_address" "$chosen") || continue
                fi
            fi

            if ! modify_output=$(connection_modify "$connection_uuid" "+ipv${ipv}.addresses" "$chosen"); then
                show_error_dialog "$modify_output"
                continue
            fi
            if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.method" manual); then
                show_error_dialog "$modify_output"
                continue
            fi
        fi
    done
}

menu_ip_config() {
    local chosen_connection_name="$1"
    local connection_uuid="$2"
    local ipv="$3"
    local autoip_state autodns_state autoip_display autodns_display
    local message new_gateway chosen sure modify_output

    while true; do
        local autoip_method
        if ! autoip_method=$(nmcli --get-values "ipv${ipv}.method" connection show "$connection_uuid"); then
            show_message "$tr_not_available"
            return
        fi
        autoip_state="$([ "$autoip_method" = "auto" ] && echo yes || echo no)"
        autoip_display="$icon_off"
        [ "$autoip_state" = yes ] && autoip_display="$icon_on"

        local current_gateway
        current_gateway=$(nmcli -e no --get-values "ipv${ipv}.gateway" connection show "$connection_uuid")
        local current_addresses
        current_addresses=$(nmcli -e no --get-values "ipv${ipv}.addresses" connection show "$connection_uuid" | sed 's/,/, /g')

        local -a options=("$icon_auto_ip  $tr_autoip_message  $autoip_display")

        if [ "$autoip_state" = yes ]; then
            autodns_state="$([ "$(nmcli --get-values "ipv${ipv}.ignore-auto-dns" connection show "$connection_uuid")" = "no" ] && echo yes || echo no)"
            autodns_display="$icon_off"
            [ "$autodns_state" = yes ] && autodns_display="$icon_on"
            options+=("$icon_auto_dns  $tr_autodns_message  $autodns_display")
        else
            options+=("$icon_address  $tr_address_message: ${current_addresses:-$tr_not_available}")
            options+=("$icon_gateway  $tr_gateway_message ${current_gateway:-$tr_not_available}")
        fi
        local dns_icon="$icon_ipv4_dns"
        [ "$ipv" = "6" ] && dns_icon="$icon_ipv6_dns"
        options+=("$dns_icon  $tr_dns_config_message")
        options+=("$icon_close $tr_back")

        local ip_config_icon="$icon_ipv4_config"
        [ "$ipv" = "6" ] && ip_config_icon="$icon_ipv6_config"
        chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$(single_line_text "$chosen_connection_name") (IPv$ipv)" "$ip_config_icon")

        if [ -z "$chosen" ] || [[ "$chosen" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        case "$chosen" in
            *"$tr_dns_config_message"*)
                menu_dns "$connection_uuid" "$ipv"
                ;;
            *"$tr_autoip_message"*)
                if [ "$autoip_state" = yes ]; then
                    local ex_ip="192.168.1.10/24"
                    local ex_gw="192.168.1.1"
                    if [ "$ipv" = "6" ]; then
                        ex_ip="2001:db8::1/64"
                        ex_gw="fe80::1"
                    fi

                    local new_addrs new_gw new_dns
                    if [ "$ipv" = "6" ]; then
                        new_addrs=$(ask_validated_value \
                            "$tr_enter_ip $ex_ip)" is_valid_ipv6_cidr_list \
                            "$tr_invalid_ipv6_address") || continue
                        new_gw=$(ask_validated_value \
                            "$tr_enter_gateway $ex_gw)" is_valid_ipv6_address \
                            "$tr_invalid_gateway")
                        new_dns=$(ask_validated_value \
                            "$tr_enter_dns" is_valid_ipv6_dns_list \
                            "$tr_invalid_dns_server")
                    else
                        new_addrs=$(ask_validated_value \
                            "$tr_enter_ip $ex_ip)" is_valid_ipv4_cidr_list \
                            "$tr_invalid_ipv4_address") || continue
                        new_gw=$(ask_validated_value \
                            "$tr_enter_gateway $ex_gw)" is_valid_ipv4_address \
                            "$tr_invalid_gateway")
                        new_dns=$(ask_validated_value \
                            "$tr_enter_dns" is_valid_ipv4_dns_list \
                            "$tr_invalid_dns_server")
                    fi

                    if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.method" manual "ipv${ipv}.addresses" "$new_addrs"); then
                        show_error_dialog "$modify_output"
                        continue
                    fi

                    if [ -n "$new_gw" ]; then
                        if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.gateway" "$new_gw"); then
                            show_error_dialog "$modify_output"
                            continue
                        fi
                    fi

                    if [ -n "$new_dns" ]; then
                        if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.dns" "$new_dns"); then
                            show_error_dialog "$modify_output"
                            continue
                        fi
                        if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.ignore-auto-dns" yes); then
                            show_error_dialog "$modify_output"
                            continue
                        fi
                    fi
                else
                    local clear_prompt
                    clear_prompt="$tr_menu_ip_auto_clear_sure"
                    [ -z "$current_addresses" ] || clear_prompt+=" $current_addresses"
                    [ -z "$current_gateway" ] || clear_prompt+=" $current_gateway"
                    sure=$(printf '%s\n' "$icon_close $tr_back" "$icon_check $tr_proceed" | display_menu 4 "$clear_prompt" "")
                    if [ -z "$sure" ] || [ "$sure" = "$icon_close $tr_back" ]; then continue; fi
                    if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.method" auto); then
                        show_error_dialog "$modify_output"
                        continue
                    fi
                    if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.gateway" ''); then
                        show_error_dialog "$modify_output"
                        continue
                    fi
                    if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.addresses" ''); then
                        show_error_dialog "$modify_output"
                        continue
                    fi
                fi
                ;;
            *"$tr_autodns_message"*)
                if [ "$autodns_state" = yes ]; then
                    local new_dns
                    if [ "$ipv" = "6" ]; then
                        new_dns=$(ask_validated_value \
                            "$tr_enter_dns_simple" is_valid_ipv6_dns_list \
                            "$tr_invalid_dns_server")
                    else
                        new_dns=$(ask_validated_value \
                            "$tr_enter_dns_simple" is_valid_ipv4_dns_list \
                            "$tr_invalid_dns_server")
                    fi
                    if [ -n "$new_dns" ]; then
                        if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.dns" "$new_dns"); then
                            show_error_dialog "$modify_output"
                            continue
                        fi
                        if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.ignore-auto-dns" yes); then
                            show_error_dialog "$modify_output"
                            continue
                        fi
                    fi
                else
                    if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.ignore-auto-dns" no); then
                        show_error_dialog "$modify_output"
                        continue
                    fi
                fi
                ;;
            *"$tr_address_message"*)
                menu_addresses "$connection_uuid" "$ipv"
                ;;
            *"$tr_gateway_message"*)
                new_gateway=$(echo "$icon_close $tr_back" | display_menu 1 "$tr_menu_ip_config_gateway_prompt" "$icon_gateway")
                if [ -z "$new_gateway" ] || [[ "$new_gateway" =~ ^"$icon_close $tr_back" ]]; then continue; fi

                if [ "$ipv" = "6" ]; then
                    if ! is_valid_ipv6_address "$new_gateway"; then
                        new_gateway=$(ask_validated_value \
                            "$tr_menu_ip_config_gateway_prompt" is_valid_ipv6_address \
                            "$tr_invalid_gateway" "$new_gateway") || continue
                    fi
                else
                    if ! is_valid_ipv4_address "$new_gateway"; then
                        new_gateway=$(ask_validated_value \
                            "$tr_menu_ip_config_gateway_prompt" is_valid_ipv4_address \
                            "$tr_invalid_gateway" "$new_gateway") || continue
                    fi
                fi

                if ! modify_output=$(connection_modify "$connection_uuid" "ipv${ipv}.gateway" "$new_gateway"); then
                    show_error_dialog "$modify_output"
                    continue
                fi
                ;;
        esac
    done
}

menu_dns() {
    local connection_uuid="$1"
    local ipv="$2"
    local -a dns_list
    local sure chosen modify_output
    local dns_icon="$icon_ipv4_dns"
    [ "$ipv" = "6" ] && dns_icon="$icon_ipv6_dns"

    while true; do
        mapfile -t dns_list < <(nmcli -e no --get-values "ipv${ipv}.dns" connection show "$connection_uuid" | sed 's/,/\n/g')
        local -a options=()

        if [ ${#dns_list[@]} -gt 0 ] && [ -n "${dns_list[0]}" ]; then
            options=("${dns_list[@]}")
        fi
        options+=("$icon_close $tr_back")

        chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_menu_dns_prompt" "$dns_icon")

        if [ -z "$chosen" ] || [[ "$chosen" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        local found=0
        for dns_entry in "${dns_list[@]}"; do
            if [ "$chosen" = "$dns_entry" ]; then
                found=1
                sure=$(printf '%s\n' "$icon_close $tr_back" "$icon_check $tr_remove" | display_menu 1 "$tr_menu_dns_sure_prompt_1${chosen}$tr_menu_dns_sure_prompt_2" "$icon_warning")
                if [ -z "$sure" ] || [ "$sure" = "$icon_close $tr_back" ]; then continue; fi
                if [ "$sure" = "$icon_check $tr_remove" ]; then
                    if ! modify_output=$(connection_modify "$connection_uuid" "-ipv${ipv}.dns" "$chosen"); then
                        show_error_dialog "$modify_output"
                        break
                    fi
                fi
                break
            fi
            done

        if [ "$found" -eq 0 ]; then
            if [ "$ipv" = "6" ]; then
                if ! is_valid_ipv6_dns_list "$chosen"; then
                    chosen=$(ask_validated_value \
                        "$tr_menu_dns_prompt" is_valid_ipv6_dns_list \
                        "$tr_invalid_dns_server" "$chosen") || continue
                fi
            else
                if ! is_valid_ipv4_dns_list "$chosen"; then
                    chosen=$(ask_validated_value \
                        "$tr_menu_dns_prompt" is_valid_ipv4_dns_list \
                        "$tr_invalid_dns_server" "$chosen") || continue
                fi
            fi

            if ! modify_output=$(connection_modify "$connection_uuid" "+ipv${ipv}.dns" "$chosen"); then
                show_error_dialog "$modify_output"
                continue
            fi
        fi
    done
}

# --- Connection Menu ---

# A stored profile is activated with its stored secret. A failed attempt offers the
# same retry and edit path as the interactive menu, and the secret never reaches argv.
# Usage: connect_connection_profile <uuid> <name>
connect_connection_profile() {
    local connection_uuid="$1" connection_name="$2"
    local conn_type secret_kind secret_row output choice active_status

    conn_type=$(nmcli -g connection.type connection show "$connection_uuid")
    secret_kind=$(connection_secret_kind "$connection_uuid" "$conn_type")
    secret_row=""
    if [ -n "$secret_kind" ]; then
        secret_row="$icon_password  $(connection_secret_label "$secret_kind")"
    fi

    while true; do
        show_loading_notification "$tr_connecting_to '$connection_name'$tr_please_wait"
        if output=$(LC_ALL=C nmcli connection up uuid "$connection_uuid" 2>&1); then
            connection_is_active "$connection_uuid"
            active_status=$?
            if [ "$active_status" -eq 0 ]; then
                kill_loading_notification
                send_notification "$tr_notice_connected_summary" "$tr_notice_connected_body '$connection_name'"
                DO_EXIT=true
                return 0
            fi
            if [ "$active_status" -eq 2 ]; then
                kill_loading_notification
                show_message "$tr_not_available"
                return 1
            fi
            output="$tr_notice_error_body '$connection_name'"
        fi

        kill_loading_notification
        choice=$(show_error_dialog "$output" "$secret_row")
        if [ "$choice" = "$icon_refresh $tr_try_again" ]; then
            continue
        fi
        # The retry reuses the stored secret, so the edit has to land in the profile;
        # an edit held only in memory would be discarded.
        if [ -n "$secret_row" ] && [ "$choice" = "$secret_row" ]; then
            edit_connection_secret "$connection_uuid" "$connection_name" || break
            continue
        fi
        send_notification "$tr_notice_error_summary" "$tr_notice_error_body '$connection_name'" "error" "no"
        break
    done
    return 1
}

# Usage: disconnect_connection_profile <uuid> <name>
disconnect_connection_profile() {
    local connection_uuid="$1" connection_name="$2"
    local active_status

    show_loading_notification "$tr_disconnecting"
    if nmcli connection down uuid "$connection_uuid" 2>/dev/null; then
        connection_is_active "$connection_uuid"
        active_status=$?
        if [ "$active_status" -eq 1 ]; then
            kill_loading_notification
            send_notification "$tr_notice_disconnected_summary" "$tr_disconnected_body '$connection_name'"
            return 0
        fi
        if [ "$active_status" -eq 2 ]; then
            kill_loading_notification
            show_message "$tr_not_available"
            return 1
        fi
    fi
    kill_loading_notification
    show_message "$tr_failed_disconnect"
    return 1
}

# A secret this session cannot read is reported as unavailable, never as "no password saved".
# Usage: show_wifi_profile_qrcode <uuid> [connection-name]
show_wifi_profile_qrcode() {
    local connection_uuid="$1"
    local connection_name="${2:-}"
    local ssid key_mgmt hidden password="" wep_key="" read_status=0 wep_status wep_index

    ssid=$(nmcli -e no -g 802-11-wireless.ssid connection show "$connection_uuid") || {
        show_secret_unavailable "$(nmcli_secret_permission "$connection_uuid")" "$connection_name"
        return 1
    }
    key_mgmt=$(nmcli -e no -g 802-11-wireless-security.key-mgmt connection show "$connection_uuid") || {
        show_secret_unavailable "$(nmcli_secret_permission "$connection_uuid")" "$connection_name"
        return 1
    }
    hidden=$(nmcli -e no -g 802-11-wireless.hidden connection show "$connection_uuid") || {
        show_secret_unavailable "$(nmcli_secret_permission "$connection_uuid")" "$connection_name"
        return 1
    }
    [ -n "$ssid" ] || {
        show_secret_unavailable "$(nmcli_secret_permission "$connection_uuid")" "$connection_name"
        return 1
    }

    # key-mgmt none covers both open and WEP profiles. The WEP key type is the
    # discriminator, so an open profile never triggers a secret read.
    if [ "$key_mgmt" = "none" ]; then
        wifi_profile_has_wep_key "$connection_uuid"
        wep_status=$?
        if [ "$wep_status" -eq 2 ]; then
            show_secret_unavailable "$(nmcli_secret_permission "$connection_uuid")" "$connection_name"
            return 1
        fi
        if [ "$wep_status" -eq 0 ]; then
            wep_index=$(wep_key_index "$connection_uuid") || {
                show_secret_unavailable "$(nmcli_secret_permission "$connection_uuid")" "$connection_name"
                return 1
            }
            wep_key=$(nmcli_read_stored_secret "$connection_uuid" \
                "802-11-wireless-security.wep-key$wep_index" "802-11-wireless-security.wep-key-flags")
            read_status=$?
            if [ "$read_status" -ne 0 ] || [ -z "$wep_key" ]; then
                if [ "$read_status" -eq 2 ] || [ "$read_status" -eq 3 ]; then
                    if [ "$read_status" -eq 2 ]; then
                        show_secret_unavailable "$(nmcli_secret_permission "$connection_uuid")" "$connection_name"
                    else
                        show_secret_message "$tr_secret_held_elsewhere"
                    fi
                else
                    show_message "$tr_qrcode_no_password" "$tr_qrcode_message"
                fi
                return 1
            fi
        fi
    # Only the personal modes carry a PSK field this menu can share. Enterprise
    # profiles are refused by show_qrcode without a secret read, and an empty or
    # unknown key-mgmt reaches that refusal with no password query.
    elif [ "$key_mgmt" = "wpa-psk" ] || [ "$key_mgmt" = "sae" ]; then
        password=$(nmcli_read_stored_secret "$connection_uuid" \
            "802-11-wireless-security.psk" "802-11-wireless-security.psk-flags")
        read_status=$?
    fi

    if [ "$read_status" -eq 2 ]; then
        show_secret_unavailable "$(nmcli_secret_permission "$connection_uuid")" "$connection_name"
        return 1
    fi
    # Status 3 means a nonempty flags field was nonzero, so no stored value was read.
    # Report it as unavailable rather than "no saved password".
    if [ "$read_status" -eq 3 ]; then
        show_secret_message "$tr_secret_held_elsewhere"
        return 1
    fi

    show_qrcode "$ssid" "$key_mgmt" "$password" "$hidden" "$wep_key"
}

# Usage: connection_autoconnect_state <uuid>
# Prints yes or no, and returns 1 when NetworkManager cannot answer.
connection_autoconnect_state() {
    local state
    state=$(nmcli --get-values connection.autoconnect connection show "$1") || return 1
    if [ "$state" = "yes" ]; then
        printf 'yes'
    else
        printf 'no'
    fi
}

menu_connection() {
    local chosen_connection_name="$1"
    local connection_uuid="$2"
    local autoconnect_state autoconnect_display chosen conn_type secret_kind secret_row

    while true; do
        if ! autoconnect_state=$(connection_autoconnect_state "$connection_uuid"); then
            show_message "$tr_not_available"
            return
        fi
        autoconnect_display="$icon_off"
        [ "$autoconnect_state" = yes ] && autoconnect_display="$icon_on"

        local is_active="no" active_status
        connection_is_active "$connection_uuid"
        active_status=$?
        if [ "$active_status" -eq 2 ]; then
            show_message "$tr_not_available"
            return
        fi
        [ "$active_status" -eq 0 ] && is_active="yes"

        conn_type=$(nmcli -g connection.type connection show "$connection_uuid")
        secret_kind=$(connection_secret_kind "$connection_uuid" "$conn_type")

        # Row order follows one rule across every menu: state, the primary action,
        # settings, then secrets, then sharing, then the destructive row, then Back.
        # Forget sits last before Back so it is as far as possible from the row Enter
        # lands on, which is the same reason the warning dialogs put Cancel first.
        local -a options=("$icon_automatic  $tr_autoconnect_message  $autoconnect_display")

        if [ "$is_active" = "yes" ]; then
             options+=("$icon_wifi_disconnected  $tr_disconnect_message")
        else
             options+=("$icon_connect  $tr_connect_now_message")
        fi

        options+=("$icon_ipv4_config  $tr_ipv4_config_message")
        options+=("$icon_ipv6_config  $tr_ipv6_config_message")

        if [ "$conn_type" = "802-11-wireless" ]; then
             local mac_rand
             mac_rand=$(nmcli --get-values 802-11-wireless.cloned-mac-address connection show "$connection_uuid" 2>/dev/null)
             local mac_random_state
             mac_random_state="$([ "$mac_rand" = "random" ] && echo "$icon_on" || echo "$icon_off")"
             options+=("$icon_devices  $tr_mac_randomization  $mac_random_state")
        fi

        options+=("$icon_pen  $tr_rename_connection_message")
        secret_row=""
        if [ -n "$secret_kind" ]; then
            secret_row="$icon_password  $(connection_secret_label "$secret_kind")"
            options+=("$secret_row")
        fi

        if [ "$conn_type" = "802-11-wireless" ]; then
             options+=("$icon_qrcode  $tr_qrcode_message")
        fi
        options+=("$icon_trash  $tr_forget_message")
        options+=("$icon_close $tr_back")

        chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$(single_line_text "$chosen_connection_name")" "$icon_config" -only-match)

        if [ -z "$chosen" ] || [[ "$chosen" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        case "$chosen" in
            *"$tr_autoconnect_message"*)
                local modify_output
                if [ "$autoconnect_state" = yes ]; then
                    if ! modify_output=$(connection_modify "$connection_uuid" autoconnect no); then
                        show_error_dialog "$modify_output"
                    fi
                else
                    if ! modify_output=$(connection_modify "$connection_uuid" autoconnect yes); then
                        show_error_dialog "$modify_output"
                    fi
                fi
                ;;
            "$icon_connect  $tr_connect_now_message")
                connect_connection_profile "$connection_uuid" "$chosen_connection_name"
                $DO_EXIT && return
                ;;
            "$icon_wifi_disconnected  $tr_disconnect_message")
                disconnect_connection_profile "$connection_uuid" "$chosen_connection_name" && return
                ;;
            *"$tr_ipv4_config_message"*) menu_ip_config "$chosen_connection_name" "$connection_uuid" "4" ;;
            *"$tr_ipv6_config_message"*) menu_ip_config "$chosen_connection_name" "$connection_uuid" "6" ;;
            *"$tr_forget_message"*)
                local forget_output forget_status
                forget_output=$(forget_connection "$chosen_connection_name" "$connection_uuid")
                forget_status=$?
                if [ "$forget_status" -eq 0 ]; then
                    return
                fi
                [ "$forget_status" -ne 2 ] || show_error_dialog "$forget_output"
                ;;
            *"$tr_rename_connection_message"*)
                if rename_connection "$connection_uuid"; then
                    show_message "$tr_connection_renamed"
                    chosen_connection_name=$(nmcli -e no --get-values connection.id connection show "$connection_uuid")
                else
                    [ $? -eq 2 ] || show_message "$tr_failed_rename"
                fi
                ;;
            "$secret_row")
                edit_connection_secret "$connection_uuid" "$chosen_connection_name"
                ;;
            *"$tr_qrcode_message"*) show_wifi_profile_qrcode "$connection_uuid" "$chosen_connection_name" ;;
            *"$tr_mac_randomization"*)
                local cur_mac desired_mac modify_output readback success_message
                cur_mac=$(nmcli --get-values 802-11-wireless.cloned-mac-address connection show "$connection_uuid" 2>/dev/null)
                if [ "$cur_mac" = "random" ]; then
                    desired_mac=""
                    success_message="$tr_mac_disabled"
                else
                    desired_mac="random"
                    success_message="$tr_mac_enabled"
                fi
                if ! modify_output=$(connection_modify "$connection_uuid" 802-11-wireless.cloned-mac-address "$desired_mac"); then
                    show_error_dialog "$modify_output"
                else
                    readback=$(nmcli --get-values 802-11-wireless.cloned-mac-address connection show "$connection_uuid" 2>/dev/null)
                    if [ "$readback" = "$desired_mac" ]; then
                        show_success_message "$success_message"
                    else
                        show_error_dialog "$tr_mac_failed"
                    fi
                fi
                ;;
        esac
    done
}

menu_vpn_connection() {
    local chosen_connection_name="$1"
    local connection_uuid="$2"
    local connection_type="${3:-}"
    local state state_display autoconnect_state autoconnect_display active_status
    local chosen secret_kind secret_row connection_icon

    if [ -z "$connection_type" ]; then
        connection_type=$(nmcli -e no -g connection.type connection show "$connection_uuid") || return 1
    fi
    connection_icon="$icon_vpn"
    [ "$connection_type" = "wireguard" ] && connection_icon="$icon_wireguard"

    while true; do
        state=no
        connection_is_active "$connection_uuid"
        active_status=$?
        if [ "$active_status" -eq 2 ]; then
            show_message "$tr_not_available"
            return
        fi
        [ "$active_status" -eq 0 ] && state=yes
        state_display="$icon_off"
        [ "$state" = yes ] && state_display="$icon_on"
        if ! autoconnect_state=$(connection_autoconnect_state "$connection_uuid"); then
            show_message "$tr_not_available"
            return
        fi
        autoconnect_display="$icon_off"
        [ "$autoconnect_state" = yes ] && autoconnect_display="$icon_on"
        secret_kind=$(connection_secret_kind "$connection_uuid" "$connection_type")
        secret_row=""
        if [ -n "$secret_kind" ]; then
            secret_row="$icon_password  $(connection_secret_label "$secret_kind")"
        fi
        local -a options=("$icon_plug  $tr_wireguard_enable_message  $state_display")
        options+=("$icon_automatic  $tr_autoconnect_message  $autoconnect_display")
        options+=("$icon_pen  $tr_rename_connection_message")
        if [ -n "$secret_row" ]; then
            options+=("$secret_row")
        fi
        options+=("$icon_trash  $tr_forget_message")
        options+=("$icon_close $tr_back")

        chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$(single_line_text "$chosen_connection_name")" "$connection_icon")

        if [ -z "$chosen" ] || [[ "$chosen" =~ ^"$icon_close $tr_back" ]]; then
            return
        fi

        case "$chosen" in
            *"$tr_wireguard_enable_message"*)
                local output
                local failure_text
                if [ "$state" = yes ]; then
                    confirm_disconnect_vpn "$chosen_connection_name" || continue
                    if output=$(LC_ALL=C nmcli connection down uuid "$connection_uuid" 2>&1); then
                        connection_is_active "$connection_uuid"
                        active_status=$?
                        if [ "$active_status" -eq 2 ]; then
                            show_error_dialog "$tr_not_available"
                        elif [ "$active_status" -eq 0 ]; then
                            show_error_dialog "$tr_vpn_still_active"
                        fi
                    else
                        failure_text="$tr_notice_error_disconnect_body '$chosen_connection_name'"
                        show_error_dialog "${output:-$failure_text}"
                    fi
                else
                    if output=$(LC_ALL=C nmcli connection up uuid "$connection_uuid" 2>&1); then
                        connection_is_active "$connection_uuid"
                        active_status=$?
                        if [ "$active_status" -eq 2 ]; then
                            show_error_dialog "$tr_not_available"
                        elif [ "$active_status" -eq 1 ]; then
                            show_error_dialog "$tr_vpn_not_active"
                        fi
                    else
                        failure_text="$tr_notice_error_body '$chosen_connection_name'"
                        show_error_dialog "${output:-$failure_text}"
                    fi
                fi
                ;;
            *"$tr_autoconnect_message"*)
                local modify_output
                if [ "$autoconnect_state" = yes ]; then
                    if ! modify_output=$(connection_modify "$connection_uuid" autoconnect no); then
                        show_error_dialog "$modify_output"
                    fi
                else
                    if ! modify_output=$(connection_modify "$connection_uuid" autoconnect yes); then
                        show_error_dialog "$modify_output"
                    fi
                fi
                ;;
            *"$tr_rename_connection_message"*)
                if rename_connection "$connection_uuid"; then
                    show_message "$tr_connection_renamed"
                    chosen_connection_name=$(nmcli -e no --get-values connection.id connection show "$connection_uuid")
                else
                    [ $? -eq 2 ] || show_message "$tr_failed_rename"
                fi
                ;;
            "$secret_row")
                edit_connection_secret "$connection_uuid" "$chosen_connection_name"
                ;;
            *"$tr_forget_message"*)
                local forget_output forget_status
                forget_output=$(forget_connection "$chosen_connection_name" "$connection_uuid")
                forget_status=$?
                if [ "$forget_status" -eq 0 ]; then
                    return
                fi
                [ "$forget_status" -ne 2 ] || show_error_dialog "$forget_output"
                ;;
        esac
    done
}

# --- Known Connections Browser ---

# The saved list is rebuilt after every action, so renames and forgets are
# reflected in the next render.
menu_known_connections() {
    local connection_filter="$1"
    local icon_for_type menu_type_function prompt_to_use
    local show_type_in_label="no"
    local i type type_label icon mode mode_status state_suffix
    local chosen_index conn_uuid conn_name
    local -a all_uuids=() all_types=() all_states=() all_names=()
    local -a menu_uuids=() menu_names=() menu_types=() options=() rows=()

    case "$connection_filter" in
        "wifi")
            icon_for_type="$icon_wireless"
            menu_type_function="menu_connection"
            prompt_to_use="$tr_known_connections_message"
            ;;
        "vpn")
            icon_for_type="$icon_vpn"
            menu_type_function="menu_vpn_connection"
            prompt_to_use="$vpn_menu_prompt"
            ;;
        "ethernet")
            icon_for_type="$icon_ethernet"
            menu_type_function="menu_connection"
            prompt_to_use="$tr_manage_wired_connections"
            ;;
        *)
            icon_for_type="$icon_saved"
            menu_type_function="menu_connection"
            prompt_to_use="$saved_connections_menu_prompt"
            show_type_in_label="yes"
            ;;
    esac

    while true; do
        menu_uuids=()
        menu_names=()
        menu_types=()
        options=()

        nmcli_connection_rows all_uuids all_types all_states all_names || {
            show_message "$tr_not_available"
            return
        }

        for i in "${!all_uuids[@]}"; do
            type="${all_types[$i]}"
            icon="$icon_for_type"

            case "$connection_filter" in
                "wifi")
                    case "$type" in
                        wifi|802-11-wireless) ;;
                        *) continue ;;
                    esac
                    wifi_profile_mode "${all_uuids[$i]}" mode
                    mode_status=$?
                    if [ "$mode_status" -eq 2 ]; then
                        show_message "$tr_not_available"
                        return
                    fi
                    [ "$mode_status" -eq 3 ] && continue
                    [ "$mode" = "ap" ] && continue
                    ;;
                "vpn")
                    case "$type" in
                        vpn|wireguard) ;;
                        *) continue ;;
                    esac
                    if [ "$type" = "wireguard" ]; then icon="$icon_wireguard"; fi
                    ;;
                "ethernet")
                    case "$type" in
                        ethernet|802-3-ethernet) ;;
                        *) continue ;;
                    esac
                    ;;
                *)
                    case "$type" in
                        wifi|802-11-wireless)
                            wifi_profile_mode "${all_uuids[$i]}" mode
                            mode_status=$?
                            if [ "$mode_status" -eq 2 ]; then
                                show_message "$tr_not_available"
                                return
                            fi
                            [ "$mode_status" -eq 3 ] && continue
                            [ "$mode" = "ap" ] && continue
                            icon="$icon_wireless"
                            ;;
                        ethernet|802-3-ethernet) icon="$icon_ethernet" ;;
                        vpn|wireguard) icon="$icon_vpn" ;;
                        bluetooth) icon="$icon_bluetooth" ;;
                        loopback) continue ;;
                        *) icon="$icon_config" ;;
                    esac
                    ;;
            esac

            menu_uuids+=("${all_uuids[$i]}")
            menu_names+=("${all_names[$i]}")
            menu_types+=("$type")
            state_suffix=""
            [ "${all_states[$i]}" = "activated" ] && state_suffix=" ($tr_status_connected)"
            if [ "$show_type_in_label" = "yes" ]; then
                case "$type" in
                    wifi|802-11-wireless) type_label="$tr_wifi" ;;
                    ethernet|802-3-ethernet) type_label="$tr_wired" ;;
                    vpn|wireguard) type_label="$tr_vpn_short" ;;
                    bluetooth) type_label="$tr_bt_label" ;;
                    *) type_label="$type" ;;
                esac
                options+=("$icon  $(single_line_text "${all_names[$i]}") ($type_label)$state_suffix")
            else
                options+=("$icon  $(single_line_text "${all_names[$i]}")$state_suffix")
            fi
        done

        if [ "${#menu_uuids[@]}" -eq 0 ]; then
            display_info_message "$tr_no_saved_connections" "$prompt_to_use"
            return
        fi

        rows=("${options[@]}" "$icon_close $tr_back")

        chosen_index=$(printf '%s\n' "${rows[@]}" | display_menu 1 "$prompt_to_use" "$icon_for_type" -format i -only-match)

        if ! is_valid_index "$chosen_index" "${#rows[@]}" || [ "$chosen_index" -ge "${#menu_uuids[@]}" ]; then
            return
        fi

        conn_uuid="${menu_uuids[$chosen_index]}"
        conn_name="${menu_names[$chosen_index]}"

        case "$menu_type_function" in
            menu_connection)
                case "${menu_types[$chosen_index]}" in
                    vpn|wireguard)
                        menu_vpn_connection "$conn_name" "$conn_uuid" "${menu_types[$chosen_index]}"
                        ;;
                    *)
                        menu_connection "$conn_name" "$conn_uuid"
                        ;;
                esac
                ;;
            menu_vpn_connection)
                menu_vpn_connection "$conn_name" "$conn_uuid" "${menu_types[$chosen_index]}"
                ;;
        esac
        $DO_EXIT && return
    done
}

menu_connect_wired_connection() {
    local -a all_uuids=() all_types=() all_states=() all_names=()
    local -a menu_uuids=() menu_names=() options=()
    local i

    nmcli_connection_rows all_uuids all_types all_states all_names || {
        show_message "$tr_not_available"
        return
    }

    for i in "${!all_uuids[@]}"; do
        case "${all_types[$i]}" in
            ethernet|802-3-ethernet)
                menu_uuids+=("${all_uuids[$i]}")
                menu_names+=("${all_names[$i]}")
                ;;
        esac
    done

    if [ "${#menu_uuids[@]}" -eq 0 ]; then
        display_info_message "$tr_no_saved_wired" "$tr_connect_wired_connection"
        return
    fi

    for i in "${!menu_names[@]}"; do
        options+=("$icon_ethernet  $(single_line_text "${menu_names[$i]}")")
    done
    options+=("$icon_close $tr_back")

    local chosen
    chosen=$(printf '%s\n' "${options[@]}" | display_menu 1 "$tr_connect_wired_connection" "$icon_ethernet" -format i -only-match)

    if ! is_valid_index "$chosen" "${#options[@]}" || [ "$chosen" -ge "${#menu_uuids[@]}" ]; then
        return
    fi

    local conn_uuid_to_connect="${menu_uuids[$chosen]}"
    local conn_name_to_connect="${menu_names[$chosen]}"
    local active_status

    show_loading_notification "$tr_connecting_to '$conn_name_to_connect'..."
    if nmcli connection up uuid "$conn_uuid_to_connect" 2>/dev/null; then
        connection_is_active "$conn_uuid_to_connect"
        active_status=$?
        if [ "$active_status" -eq 0 ]; then
            kill_loading_notification
            if ! check_captive_portal "$conn_name_to_connect"; then
                send_notification "$tr_notice_connected_summary" "$tr_notice_connected_body '$conn_name_to_connect'"
            fi
            DO_EXIT=true
            return
        fi
        if [ "$active_status" -eq 2 ]; then
            kill_loading_notification
            show_message "$tr_not_available"
            return
        fi
    fi
    kill_loading_notification
    send_notification "$tr_notice_error_summary" "$tr_notice_error_body '$conn_name_to_connect'" "error"
}

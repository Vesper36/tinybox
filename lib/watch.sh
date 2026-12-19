# shellcheck shell=bash
# TinyBox - periodic tasks (every 5 minutes): traffic collection, quota/expiry enforcement,
# health checks with automatic restart, certificate expiry warnings, merged-subscription refresh
# and optional Telegram notifications. Runs as a systemd timer, or from cron under OpenRC.

SVC_TICK=tinybox-tick
TG_EVENTS_DEFAULT="down,cert,quota,expire,report"

state_dir() { printf '%s/state' "$TB_DIR"; }
state_get() { cat "$(state_dir)/$1" 2>/dev/null || true; }
state_set() { mkdir -p "$(state_dir)"; printf '%s' "$2" >"$(state_dir)/$1"; }

# ---------- scheduler ----------
tick_install() {
    if [[ $INIT_SYS == systemd ]]; then
        render_template "$TB_HOME/templates/service/tick.service" "CMD=$TB_CMD" >"/etc/systemd/system/${SVC_TICK}.service"
        cp -f "$TB_HOME/templates/service/tick.timer" "/etc/systemd/system/${SVC_TICK}.timer"
        chmod 644 "/etc/systemd/system/${SVC_TICK}.service" "/etc/systemd/system/${SVC_TICK}.timer"
        systemctl daemon-reload
        systemctl enable --now "${SVC_TICK}.timer" >/dev/null 2>&1 || warn "timer: systemctl enable failed"
    else
        cron_add "*/5 * * * * $TB_CMD _tick >/dev/null 2>&1" || true
    fi
}

tick_remove() {
    if [[ -f /etc/systemd/system/${SVC_TICK}.timer ]]; then
        systemctl disable --now "${SVC_TICK}.timer" >/dev/null 2>&1 || true
        rm -f "/etc/systemd/system/${SVC_TICK}.timer" "/etc/systemd/system/${SVC_TICK}.service"
        systemctl daemon-reload 2>/dev/null || true
    fi
}

tick_state_str() {
    if [[ -f /etc/systemd/system/${SVC_TICK}.timer ]]; then
        if systemctl is-active --quiet "${SVC_TICK}.timer"; then printf '%s%s%s' "$C_GREEN" "$(t running)" "$C_RESET"
        else printf '%s%s%s' "$C_RED" "$(t stopped)" "$C_RESET"; fi
    elif have crontab && crontab -l 2>/dev/null | grep -q '_tick.*# tinybox$'; then printf 'cron'
    else printf -- '-'; fi
}

# ---------- notifications ----------
tg_api() { printf '%s' "${TB_TG_API:-https://api.telegram.org}"; }

tg_send() { # TEXT
    [[ -n ${TG_TOKEN:-} && -n ${TG_CHAT:-} ]] || return 1
    # the bot token is part of the URL: hand it to curl on stdin so it never shows in the process list
    printf 'url = "%s/bot%s/sendMessage"\n' "$(tg_api)" "$TG_TOKEN" \
        | curl -fsS -m 15 -o /dev/null -X POST -K - \
            --data-urlencode "chat_id=${TG_CHAT}" --data-urlencode "text=$1" \
            --data-urlencode "disable_web_page_preview=true" 2>/dev/null
}

notify_event() { # EVENT TEXT
    local ev=$1 text=$2
    log INFO "event $ev: $text"
    [[ -n ${TG_TOKEN:-} ]] || return 0
    [[ ",${TG_EVENTS:-$TG_EVENTS_DEFAULT}," == *",$ev,"* ]] || return 0
    tg_send "[TinyBox $(node_prefix)] $text" || log WARN "telegram send failed"
}

cmd_notify() {
    local sub=${1:-show}
    case $sub in
        tg|telegram)
            [[ -n ${2:-} && -n ${3:-} ]] || die "usage: tinybox notify tg BOT_TOKEN CHAT_ID"
            [[ $2 =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || die "$(t tg_bad_token)"
            cfg_set TG_TOKEN "$2"; cfg_set TG_CHAT "$3"
            [[ -n ${TG_EVENTS:-} ]] || cfg_set TG_EVENTS "$TG_EVENTS_DEFAULT"
            if tg_send "[TinyBox $(node_prefix)] $(t tg_hello)"; then ok "$(t tg_ok)"; else warn "$(t tg_fail)"; fi ;;
        test) if tg_send "[TinyBox $(node_prefix)] $(t tg_test)"; then ok "$(t tg_ok)"; else die "$(t tg_fail)"; fi ;;
        off) cfg_unset TG_TOKEN; cfg_unset TG_CHAT; ok "$(t tg_off)" ;;
        events)
            [[ -n ${2:-} ]] || die "usage: tinybox notify events down,cert,quota,expire,report"
            local e
            for e in ${2//,/ }; do [[ ",$TG_EVENTS_DEFAULT," == *",$e,"* ]] || die "$(t tg_bad_event "$e")"; done
            cfg_set TG_EVENTS "$2"; ok "$(t saved)" ;;
        report-hour)
            if [[ ${2:-} == off ]]; then cfg_set REPORT_HOUR off
            elif [[ ${2:-} =~ ^[0-9]+$ ]] && (( 10#$2 < 24 )); then cfg_set REPORT_HOUR "$((10#$2))"
            else die "usage: tinybox notify report-hour 0-23|off"; fi
            ok "$(t saved)" ;;
        report) report_text; tg_send "$(report_text)" >/dev/null 2>&1 || true ;;
        show|'')
            title "$(t notify_title)"
            printf '  %s %s\n' "$(pad Telegram 18)" "$([[ -n ${TG_TOKEN:-} ]] && echo "on (chat ${TG_CHAT:-})" || echo off)"
            printf '  %s %s\n' "$(pad "$(t tg_events)" 18)" "${TG_EVENTS:-$TG_EVENTS_DEFAULT}"
            printf '  %s %s\n' "$(pad "$(t report_hour)" 18)" "${REPORT_HOUR:-9}" ;;
        *) die "usage: tinybox notify tg TOKEN CHAT | test | off | events LIST | report-hour H|off | report" ;;
    esac
}

# ---------- health ----------
# health_problems -> one line per problem with the proxy service or its ports
health_problems() {
    local p tr port
    if ! svc_active "$SVC_CORE"; then t h_core_down; echo; return 0; fi
    for p in $(proto_list_enabled); do
        port=$(proto_port "$p")
        for tr in $(proto_transports "$p"); do
            port_in_use "$port" "$tr" || { t h_port_down "$(proto_name "$p")" "$port/$tr"; echo; }
        done
    done
    return 0
}

# prints problems found; restarts what is down. Returns 1 when something was wrong.
health_check() { # [quiet]
    local quiet=${1:-} bad=0 out msgs=() m
    out=$(health_problems)
    # a service that is just starting is not down: look again before acting
    if [[ -n $out ]]; then sleep 4; out=$(health_problems); fi
    if [[ -n $out ]]; then
        bad=1
        while IFS= read -r m; do [[ -n $m ]] && msgs+=("$m"); done <<<"$out"
        if sb_check_config; then
            svc_restart "$SVC_CORE" >/dev/null 2>&1 || true
            sleep 3
            if svc_active "$SVC_CORE"; then msgs+=("$(t h_restarted)"); else msgs+=("$(t h_restart_failed)"); fi
        else
            msgs+=("$(t config_invalid)")
        fi
    fi
    if svc_exists "$SVC_SUB" && [[ -n ${SUB_PORT:-} ]] && { ! svc_active "$SVC_SUB" || ! port_in_use "$SUB_PORT" tcp; }; then
        svc_restart "$SVC_SUB" >/dev/null 2>&1 || true
        msgs+=("$(t h_sub_restarted)"); bad=1
    fi
    if argo_wanted && svc_exists "$SVC_ARGO" && ! svc_active "$SVC_ARGO"; then
        svc_restart "$SVC_ARGO" >/dev/null 2>&1 || true
        msgs+=("$(t h_argo_restarted)"); bad=1
    fi
    if [[ $bad == 1 ]]; then
        notify_event down "$(printf '%s; ' "${msgs[@]}")"
        [[ -n $quiet ]] || { for m in "${msgs[@]}"; do warn "$m"; done; }
        return 1
    fi
    [[ -n $quiet ]] || ok "$(t h_all_ok)"
    return 0
}

cert_days_left() { # -> days until the domain certificate expires (empty without one)
    [[ ${CERT_READY:-0} == 1 && -f ${DOMAIN_CERT:-/nonexistent} ]] || return 0
    local end
    end=$(date -d "$(openssl x509 -in "$DOMAIN_CERT" -noout -enddate | cut -d= -f2)" +%s 2>/dev/null) || return 0
    echo $(( (end - $(date +%s)) / 86400 ))
}

cert_check() {
    local days today
    days=$(cert_days_left)
    [[ -n $days ]] || return 0
    today=$(date +%F)
    if (( days < 14 )) && [[ $(state_get cert_warned) != "$today" ]]; then
        state_set cert_warned "$today"
        notify_event cert "$(t n_cert_expiring "$DOMAIN" "$days")"
    fi
}

report_text() {
    local n db up down total p days
    stats_collect
    db=$(stats_db)
    printf '[TinyBox %s] %s %s\n' "$(node_prefix)" "$(t report_title)" "$(date '+%F %H:%M')"
    printf '%s: %s, RSS %s, %s\n' "$(t svc_core)" "$(svc_state_plain "$SVC_CORE")" "$(sb_rss_mb)" "$(svc_uptime "$SVC_CORE")"
    if acct_enabled; then
        printf '%s (%s %s):\n' "$(t traffic_title)" "$(t since)" "$(jq -r .since <<<"$db")"
        for n in default $(users_names all); do
            read -r up down <<<"$(jq -r --arg n "$n" '"\(.users[$n].up // 0) \(.users[$n].down // 0)"' <<<"$db")"
            total=$(( up + down ))
            printf '  %s: %s\n' "$n" "$(hbytes "$total")"
        done
    fi
    for n in $(users_names all); do
        p=$(user_get "$n")
        [[ $(jq -r .enabled <<<"$p") == true ]] || printf '  %s: %s\n' "$n" "$(t "user_off_$(jq -r '.reason // "manual"' <<<"$p")")"
    done
    days=$(cert_days_left)
    [[ -n $days ]] && printf '%s: %s %s\n' "$(t cert_expiry)" "$days" "$(t days)"
    return 0
}

report_check() {
    local hour today
    [[ -n ${TG_TOKEN:-} && ${REPORT_HOUR:-9} != off ]] || return 0
    hour=$((10#$(date +%H))); today=$(date +%F)
    (( hour >= ${REPORT_HOUR:-9} )) || return 0
    [[ $(state_get report_sent) != "$today" ]] || return 0
    state_set report_sent "$today"
    [[ ",${TG_EVENTS:-$TG_EVENTS_DEFAULT}," == *",report,"* ]] || return 0
    tg_send "$(report_text)" || log WARN "telegram report failed"
}

# the 5-minute job
cmd_tick() {
    local changed=0 now last
    [[ -f $TB_CONF && -n ${PROTOCOLS:-} ]] || return 0
    rm -f "$TB_DIR/.tick.lock"
    stats_collect || true
    if users_enforce; then changed=1; fi
    now=$(date +%s); last=$(state_get merge_at)
    if [[ -s $(merge_file) ]] && (( now - ${last:-0} >= 3600 )); then
        state_set merge_at "$now"
        merge_refresh quiet && changed=1
    fi
    # a temporary Argo tunnel gets a new hostname whenever cloudflared restarts
    if argo_wanted && argo_refresh_host 0; then
        notify_event down "$(t argo_host_changed "$ARGO_HOST")"
        [[ $changed == 1 ]] || sub_generate
    fi
    if [[ $changed == 1 ]]; then
        config_build && sub_generate
        if [[ ${CORE_STOPPED:-0} != 1 ]] && sb_check_config; then
            svc_restart "$SVC_CORE" || true
            # give the listeners time to come up before the health check looks at them
            sleep 5
        fi
    else
        sub_userinfo_write
    fi
    # "tinybox stop" pauses the watchdog until "tinybox start"; the watchdog module can be switched off
    [[ ${CORE_STOPPED:-0} == 1 || ${WATCHDOG:-on} == off ]] || health_check quiet || true
    cert_check || true
    report_check || true
}

cmd_health() {
    title "$(t health_title)"
    health_check || true
    local days; days=$(cert_days_left)
    [[ -n $days ]] && printf '  %s %s %s\n' "$(pad "$(t cert_expiry)" 14)" "$days" "$(t days)"
    printf '  %s %b\n' "$(pad "$(t tick_timer)" 14)" "$(tick_state_str)"
    return 0
}

svc_state_plain() { if svc_active "$1"; then t running; else t stopped; fi; }

svc_uptime() { # SERVICE -> "up 3h 12m"
    local since secs
    if [[ $INIT_SYS == systemd ]]; then
        since=$(systemctl show -p ActiveEnterTimestamp --value "$1" 2>/dev/null)
        [[ -n $since && $since != n/a ]] || { echo -; return; }
        secs=$(( $(date +%s) - $(date -d "$since" +%s 2>/dev/null || date +%s) ))
    else
        local pid; pid=$(pgrep -f "^$TB_SB run" 2>/dev/null | head -n1) || true
        [[ -n $pid ]] || { echo -; return; }
        secs=$(ps -o etimes= -p "$pid" 2>/dev/null | tr -d ' ')
        [[ -n $secs ]] || { echo -; return; }
    fi
    if (( secs >= 86400 )); then printf 'up %dd %dh' $(( secs / 86400 )) $(( secs % 86400 / 3600 ))
    else printf 'up %dh %dm' $(( secs / 3600 )) $(( secs % 3600 / 60 )); fi
}

menu_monitor() {
    local v
    while true; do
        printf '\n  1) %s\n  2) %s\n  3) %s\n  4) %s\n  5) %s\n  6) %s\n  7) %s\n  0) %s\n' \
            "$(t status_title)" "$(t traffic_title)" "$(t health_title)" "$(t mm_tg)" "$(t mm_tg_test)" \
            "$(t mm_report_hour)" "$(t mm_tg_off)" "$(t back)"
        case $(ask "$(t choose)" 0) in
            1) cmd_status; pause ;;
            2) cmd_traffic show; pause ;;
            3) cmd_health; pause ;;
            4) v=$(ask "Bot token" "${TG_TOKEN:-}")
               [[ -n $v ]] && { ( cmd_notify tg "$v" "$(ask "Chat ID" "${TG_CHAT:-}")" ) || true; cfg_load; }; pause ;;
            5) ( cmd_notify test ) || true; pause ;;
            6) ( cmd_notify report-hour "$(ask "0-23 / off" "${REPORT_HOUR:-9}")" ) || true; cfg_load; pause ;;
            7) cmd_notify off; pause ;;
            *) return 0 ;;
        esac
    done
}

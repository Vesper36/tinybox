# shellcheck shell=bash
# TinyBox - terminal dialogs for the wizard and the settings panel.
#
# Backends, in order: dialog (checklists, Next / Back buttons, mouse clicks where the terminal
# reports them), whiptail (same screens, keyboard only), and a numbered text fallback with the
# same steps. TB_UI=dialog|whiptail|text forces one. Every function returns 0 for Next / OK and
# 1 for Back; values are printed on stdout.

UI=''

ui_init() {
    local want=${TB_UI:-}
    if [[ -n $want ]]; then
        case $want in dialog|whiptail) have "$want" || want=text ;; text) ;; *) want='' ;; esac
    fi
    if [[ -z $want ]]; then
        if have dialog; then want=dialog
        elif have whiptail; then want=whiptail
        else want=text; fi
    fi
    # dialog and whiptail need a real terminal on both ends
    if [[ $want != text && ( ! -t 0 || ! -t 2 || ${TERM:-dumb} == dumb ) ]]; then want=text; fi
    UI=$want
}

# install dialog when the system can (small package; enables mouse support in most builds)
ui_prepare() {
    [[ -n ${TB_UI:-} ]] || { have dialog || pkg_try dialog; }
    ui_init
}

ui_size() { # ITEMS -> "HEIGHT WIDTH LISTHEIGHT"
    local n=${1:-0} lines cols h w l
    lines=$(tput lines 2>/dev/null || echo 24); cols=$(tput cols 2>/dev/null || echo 80)
    w=$(( cols - 4 )); (( w > 92 )) && w=92; (( w < 40 )) && w=40
    l=$n; (( l > lines - 10 )) && l=$(( lines - 10 )); (( l < 1 )) && l=1
    h=$(( l + 9 )); (( h > lines - 1 )) && h=$(( lines - 1 ))
    printf '%s %s %s' "$h" "$w" "$l"
}

# common arguments: title, back title and button labels
_ui_run() { # TYPE-SPECIFIC-ARGS... -> runs dialog/whiptail, result on stdout
    local rc=0 out
    if [[ $UI == dialog ]]; then
        out=$(dialog --backtitle "TinyBox $TB_VERSION" --ok-label "$(t ui_next)" --cancel-label "$(t ui_back)" \
              --colors "$@" 3>&1 1>&2 2>&3) || rc=$?
    else
        out=$(whiptail --backtitle "TinyBox $TB_VERSION" --ok-button "$(t ui_next)" --cancel-button "$(t ui_back)" \
              "$@" 3>&1 1>&2 2>&3) || rc=$?
    fi
    printf '%s' "$out"
    [[ $rc == 0 ]]
}

# ui_checklist TITLE TEXT TAG LABEL on|off ... -> selected tags, one per line
ui_checklist() {
    local title=$1 text=$2; shift 2
    local n=$(( $# / 3 )) h w l
    if [[ $UI == text ]]; then _ui_text_checklist "$title" "$text" "$@"; return; fi
    read -r h w l <<<"$(ui_size "$n")"
    _ui_run --title "$title" --separate-output --checklist "$text" "$h" "$w" "$l" "$@"
}

# ui_menu TITLE TEXT DEFAULT TAG LABEL ... -> chosen tag
ui_menu() {
    local title=$1 text=$2 def=$3; shift 3
    local n=$(( $# / 2 )) h w l
    if [[ $UI == text ]]; then _ui_text_menu "$title" "$text" "$def" "$@"; return; fi
    read -r h w l <<<"$(ui_size "$n")"
    if [[ $UI == dialog ]]; then
        _ui_run --title "$title" --default-item "$def" --menu "$text" "$h" "$w" "$l" "$@"
    else
        _ui_run --title "$title" --default-item "$def" --menu "$text" "$h" "$w" "$l" "$@"
    fi
}

# ui_input TITLE TEXT DEFAULT -> value
ui_input() {
    local title=$1 text=$2 def=${3:-} h w
    if [[ $UI == text ]]; then _ui_text_input "$title" "$text" "$def"; return; fi
    read -r h w _ <<<"$(ui_size 1)"
    _ui_run --title "$title" --inputbox "$text" 11 "$w" "$def"
}

# ui_yesno TITLE TEXT [YES_LABEL NO_LABEL] -> 0 yes, 1 no / back
ui_yesno() {
    local title=$1 text=$2 yes=${3:-$(t ui_yes)} no=${4:-$(t ui_no)} h w l lines
    if [[ $UI == text ]]; then _ui_text_yesno "$title" "$text" "$yes" "$no"; return; fi
    lines=$(printf '%s\n' "$text" | wc -l)
    read -r h w l <<<"$(ui_size "$lines")"
    if [[ $UI == dialog ]]; then
        dialog --backtitle "TinyBox $TB_VERSION" --title "$title" --yes-label "$yes" --no-label "$no" \
            --yesno "$text" "$h" "$w" 3>&1 1>&2 2>&3
    else
        whiptail --backtitle "TinyBox $TB_VERSION" --title "$title" --yes-button "$yes" --no-button "$no" \
            --scrolltext --yesno "$text" "$h" "$w" 3>&1 1>&2 2>&3
    fi
}

ui_msg() { # TITLE TEXT
    local h w l lines
    if [[ $UI == text ]]; then printf '\n== %s ==\n%s\n' "$1" "$2" >&2; read -r -p "$(t press_enter)" _ || true; return 0; fi
    lines=$(printf '%s\n' "$2" | wc -l)
    read -r h w l <<<"$(ui_size "$lines")"
    if [[ $UI == dialog ]]; then
        dialog --backtitle "TinyBox $TB_VERSION" --title "$1" --msgbox "$2" "$h" "$w" 3>&1 1>&2 2>&3 || true
    else
        whiptail --backtitle "TinyBox $TB_VERSION" --title "$1" --scrolltext --msgbox "$2" "$h" "$w" 3>&1 1>&2 2>&3 || true
    fi
}

ui_clear() { [[ $UI == text ]] || clear 2>/dev/null || true; }

# ---------- text fallback (reads stdin, draws on stderr) ----------
_ui_head() { printf '\n%s== %s ==%s\n' "$C_BOLD" "$1" "$C_RESET" >&2; [[ -n $2 ]] && printf '%s\n' "$2" >&2; return 0; }

_ui_text_checklist() {
    local title=$1 text=$2; shift 2
    local tags=() labels=() states=() i ans n
    while [[ $# -ge 3 ]]; do tags+=("$1"); labels+=("$2"); states+=("$3"); shift 3; done
    while true; do
        _ui_head "$title" "$text"
        for i in "${!tags[@]}"; do
            printf '  [%s] %2d) %s\n' "$([[ ${states[i]} == on ]] && echo x || echo ' ')" $((i + 1)) "${labels[i]}" >&2
        done
        printf '%s\n' "$(t ui_text_check_hint)" >&2
        read -r -p "> " ans || die "$(t ui_eof)"
        case $ans in
            '') break ;;
            b|B|'<') return 1 ;;
        esac
        for n in ${ans//,/ }; do
            if [[ $n =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#tags[@]} )); then
                if [[ ${states[n-1]} == on ]]; then states[n-1]=off; else states[n-1]=on; fi
            fi
        done
    done
    for i in "${!tags[@]}"; do [[ ${states[i]} == on ]] && printf '%s\n' "${tags[i]}"; done
    return 0
}

_ui_text_menu() {
    local title=$1 text=$2 def=$3; shift 3
    local tags=() labels=() i ans d=1
    while [[ $# -ge 2 ]]; do tags+=("$1"); labels+=("$2"); shift 2; done
    for i in "${!tags[@]}"; do [[ ${tags[i]} == "$def" ]] && d=$((i + 1)); done
    while true; do
        _ui_head "$title" "$text"
        for i in "${!tags[@]}"; do printf '  %2d) %s\n' $((i + 1)) "${labels[i]}" >&2; done
        printf '%s\n' "$(t ui_text_menu_hint)" >&2
        read -r -p "[$d] > " ans || die "$(t ui_eof)"
        ans=${ans:-$d}
        case $ans in b|B|'<') return 1 ;; esac
        if [[ $ans =~ ^[0-9]+$ ]] && (( ans >= 1 && ans <= ${#tags[@]} )); then printf '%s' "${tags[ans-1]}"; return 0; fi
    done
}

_ui_text_input() {
    local ans
    _ui_head "$1" "$2"
    printf '%s\n' "$(t ui_text_input_hint)" >&2
    read -r -p "[$3] > " ans || die "$(t ui_eof)"
    [[ $ans == '<' ]] && return 1
    printf '%s' "${ans:-$3}"
}

_ui_text_yesno() {
    local ans
    _ui_head "$1" "$2"
    read -r -p "y = $3, n = $4 > " ans || die "$(t ui_eof)"
    [[ $ans =~ ^[Yy] ]]
}

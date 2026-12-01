# Select zsh completion matches with Television; zsh still quotes and inserts them.
# The compadd capture/replay technique follows Aloxaf/fzf-tab (MIT).

_tv_tab_compadd() {
  local -a options queries descriptions ignored hits shown
  local -A metadata
  zparseopts -a options -A metadata P: p: S: s: i: I: W: r: R: M+: q Q f U C E: \
    O:=queries A:=queries D:=queries d:=descriptions \
    X+:=ignored x:=ignored J:=ignored V:=ignored a=ignored k=ignored \
    n=ignored l=ignored o::=ignored 1=ignored 2=ignored e=ignored F:=ignored
  if (( $#queries )); then
    builtin compadd "$@"
    return
  fi

  if (( $#descriptions )); then
    shown=("${(@P)descriptions[2]}")
  fi
  builtin compadd -A hits -D shown "$@"
  local match label kind detail file_path index
  for (( index = 1; index <= $#hits; index++ )); do
    match=$hits[index]
    label=${shown[index]:-${(q)match}}
    label=${label//$'\t'/ }
    label=${label//$'\n'/ }
    kind=${metadata[-J]:-${metadata[-V]}}
    case $kind in
      *directories*|*directory*) kind=dir ;;
      files|file|*-files|*' files'|-default-|'')
        if (( ${+metadata[-f]} )) || [[ $kind != (-default-|'') ]]; then
          file_path="${metadata[-W]:-${IPREFIX}${metadata[-p]}}"
          file_path="${file_path:+${file_path%/}/}$match"
          if [[ $match == */ || -d ${~file_path} ]]; then
            kind=dir
          else
            kind=file
          fi
        else
          kind=value
        fi ;;
      *options*|*flags*) kind=option ;;
      *commands*|*command*) kind=command ;;
      *values*|*arguments*|argument-*|option-*) kind=value ;;
    esac
    detail=''
    if [[ $kind != (file|dir) && $label == *' -- '* \
        && $label != "${match% }" && $label != "${(q)match}" ]]; then
      detail=${label#* -- }
      label=${label%% -- *}
      label=${label%"${label##*[![:space:]]}"}
    fi
    local -a record=("$PREFIX" "$IPREFIX" "$SUFFIX" "$ISUFFIX" "$match" "${options[@]}")
    _tv_tab_records+=("${(pj:\0:)record}")
    _tv_tab_labels+=("$label")
    _tv_tab_kinds+=("$kind")
    _tv_tab_details+=("$detail")
  done
  builtin compadd "$@"
}

_tv_tab_capture() {
  local previous_compadd=${functions[compadd]-}
  functions[compadd]=$functions[_tv_tab_compadd]
  {
    _main_complete "$@"
  } always {
    if [[ -n $previous_compadd ]]; then
      functions[compadd]=$previous_compadd
    else
      unfunction compadd
    fi
    compstate[list]=''
    compstate[insert]=''
  }
}

_tv_tab_apply() {
  local -a record=("${(@0)_tv_tab_records[_tv_tab_choice]}")
  PREFIX=$record[1] IPREFIX=$record[2] SUFFIX=$record[3] ISUFFIX=$record[4]
  builtin compadd "${record[@]:5}" -Q -- "$record[5]"
  compstate[list]=''
  compstate[insert]='1'
  [[ $RBUFFER == ' '* ]] || compstate[insert]+=' '
}

tv-tab-complete() {
  emulate -L zsh
  if (( ! $+commands[tv] )); then
    zle expand-or-complete
    return
  fi
  local -a _tv_tab_records _tv_tab_labels _tv_tab_kinds _tv_tab_details
  local _tv_tab_choice
  zle .tv-tab-capture
  (( $#_tv_tab_records )) || return 0
  if (( $#_tv_tab_records == 1 )); then
    _tv_tab_choice=1
  else
    local index label_width=0 kind_width=0
    for (( index = 1; index <= $#_tv_tab_records; index++ )); do
      (( ${#_tv_tab_labels[index]} > label_width )) && label_width=${#_tv_tab_labels[index]}
      (( ${#_tv_tab_kinds[index]} > kind_width )) && kind_width=${#_tv_tab_kinds[index]}
    done
    zle -I
    _tv_tab_choice=$(
      for (( index = 1; index <= $#_tv_tab_records; index++ )); do
        printf '%s\t%-*s  %-*s  %s\n' "$index" \
          "$label_width" "$_tv_tab_labels[index]" "$kind_width" "$_tv_tab_kinds[index]" \
          "$_tv_tab_details[index]"
      done |
        command tv --height 12 --no-preview --no-remote --no-help-panel --no-status-bar \
          --source-display '{split:\t:1}' --source-output '{split:\t:0}' \
          --keybindings $'enter="confirm_selection"\ntab="select_next_entry"\nbacktab="select_prev_entry"'
    )
    local result=$?
    zle .reset-prompt
    (( result == 0 )) || return 0
  fi
  [[ $_tv_tab_choice == <-> ]] || return 0
  (( _tv_tab_choice >= 1 && _tv_tab_choice <= $#_tv_tab_records )) || return 0
  zle .tv-tab-apply
}

autoload -Uz _main_complete
zle -C .tv-tab-capture complete-word _tv_tab_capture
zle -C .tv-tab-apply complete-word _tv_tab_apply
zle -N tv-tab-complete
bindkey -M emacs '^I' tv-tab-complete
bindkey -M viins '^I' tv-tab-complete

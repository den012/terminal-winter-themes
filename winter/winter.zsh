# winter.zsh: a frozen lake pinned to the top of your terminal, in one of three palettes.
# Source it at the END of ~/.zshrc.
#
#   winter                    show the current palette and the commands
#   winter dawn|hearth|harbor switch palette (this window now, and every new window)
#   winter preview            print the scene inline
#   winter off | on           hide or bring back the scene in this window
#
# Settings (set them before the source line):
#   WINTER_ROWS=14       scene height in text rows (the box adds 8 more)
#   WINTER_SECONDS=20    how long the scene moves after each Enter (0 = keep it still)
#   WINTER_DEFAULT=polar-dawn   palette used until you pick one
#   WINTER_OFF=1         skip everything in this shell

[[ -o interactive && -z $WINTER_OFF && -z $TMUX && -z $ZELLIJ ]] || return 0

typeset -g WINTER_HOME=${${(%):-%x}:A:h}
typeset -g WINTER_THEMES=${WINTER_HOME:h}/themes
: ${WINTER_ROWS:=14} ${WINTER_SECONDS:=20} ${WINTER_DEFAULT:=polar-dawn}
typeset -g _winter_saved=${XDG_CONFIG_HOME:-$HOME/.config}/winter/palette
typeset -g _winter_fd='' _winter_started=0 _winter_on=1 _winter_prompt=0
typeset -gA _winter_alias=(dawn polar-dawn hearth pine-hearth harbor harbor-light)
zmodload zsh/system || return 0

_winter_palette() {
  local p
  [[ -r $_winter_saved ]] && p=$(<$_winter_saved)
  [[ -f $WINTER_THEMES/$p ]] || p=$WINTER_DEFAULT
  print -r -- $p
}

# Recolor this window by sending the palette to the terminal (OSC 4/10/11/12).
_winter_colors() {
  local f=$WINTER_THEMES/$1 line key val out=''
  while IFS= read -r line; do
    [[ $line =~ '^([a-z-]+) *= *(([0-9]+)=)?#([0-9a-fA-F]{6})' ]] || continue
    key=$match[1]; val=$match[4]; val="rgb:${val[1,2]}/${val[3,4]}/${val[5,6]}"
    case $key in
      background)   out+=$'\e]11;'$val$'\a' ;;
      foreground)   out+=$'\e]10;'$val$'\a' ;;
      cursor-color) out+=$'\e]12;'$val$'\a' ;;
      palette)      out+=$'\e]4;'$match[3]';'$val$'\a' ;;
    esac
  done < $f
  printf '%s' $out
}

_winter_top()  { print $(( WINTER_ROWS + 8 )); }
_winter_fits() { (( _winter_on && LINES >= WINTER_ROWS + 16 && COLUMNS >= 66 )); }
_winter_lake() {
  WINTER_THEME=$WINTER_THEMES/$(_winter_palette) WINTER_ROWS=$WINTER_ROWS WINTER_COLS=$COLUMNS \
    WINTER_SHELL=$$ perl $WINTER_HOME/lake "$@"
}
# Keep the top rows out of the scroll region (saving the cursor, since this moves it).
_winter_pin()  { printf '\e7\e[%d;%dr\e8' $(( $(_winter_top) + 1 )) $LINES; }
_winter_free() { printf '\e7\e[r\e8'; }

# The animation never touches the terminal itself. It sends frames down a pipe, and zle calls
# _winter_frame whenever one is ready. zle runs that between keystrokes, so frames and typing never
# collide, and nothing is drawn while a command runs. Closing the pipe ends the animation process.
_winter_stop() {
  [[ -n $_winter_fd ]] || return 0
  zle -F $_winter_fd 2>/dev/null
  exec {_winter_fd}<&-
  _winter_fd=''
}
_winter_take() {   # read exactly $1 bytes from the pipe into REPLY
  local want=$1 got='' chunk
  while (( ${#got} < want )); do
    sysread -s $(( want - ${#got} )) -i $_winter_fd chunk || return 1
    got+=$chunk
  done
  REPLY=$got
}
_winter_frame() {   # each frame arrives as 8 digits (its size in bytes) and then the frame
  setopt localoptions nomultibyte   # count bytes, not characters
  if _winter_take 8 && [[ $REPLY == <-> ]] && _winter_take $(( 10#$REPLY )); then
    print -rn -- $REPLY
  else
    _winter_stop   # the animation finished, or something went wrong: stop cleanly
  fi
}
_winter_start() {
  _winter_stop
  if (( WINTER_SECONDS > 0 )); then
    exec {_winter_fd}< <(_winter_lake animate $WINTER_SECONDS </dev/null 2>/dev/null)
    zle -F $_winter_fd _winter_frame
  else
    _winter_lake paint
  fi
}
_winter_fresh() {   # clear the screen, draw the scene, start typing under it
  printf '\e[r\e[2J\e[H'
  _winter_lake paint
  _winter_pin
  printf '\e[%d;1H' $(( $(_winter_top) + 1 ))
}

# The first draw happens at the first prompt, not while .zshrc loads, so Powerlevel10k's instant prompt stays quiet.
_winter_precmd() {
  _winter_prompt=1
  if (( ! _winter_started )); then
    _winter_started=1
    _winter_colors $(_winter_palette)
    _winter_fits && _winter_fresh
  fi
  _winter_fits || return 0
  _winter_pin
  _winter_start
}
_winter_preexec() { _winter_prompt=0; _winter_stop; }
_winter_exit()    { _winter_stop; _winter_free; }

TRAPWINCH() {
  (( _winter_prompt && _winter_started )) || return 0   # never paint over a running program
  _winter_stop
  if _winter_fits; then _winter_pin; _winter_start; else _winter_free; fi
}

clear() { if _winter_fits; then printf '\e[%d;1H\e[J' $(( $(_winter_top) + 1 )); else command clear; fi; }
_winter_clear_widget() {
  if _winter_fits; then printf '\e[%d;1H\e[J' $(( $(_winter_top) + 1 )); zle -I; zle reset-prompt
  else zle .clear-screen; fi
}
zle -N clear-screen _winter_clear_widget

winter() {
  local p
  case $1 in
    '')
      print "Palette: $(_winter_palette)"
      print "Palettes: dawn (polar-dawn), hearth (pine-hearth), harbor (harbor-light)"
      print "Commands: winter <palette> | preview | off | on" ;;
    preview) _winter_lake print ;;
    off) _winter_stop; _winter_on=0; _winter_free; command clear ;;
    on)
      _winter_on=1
      if _winter_fits; then _winter_fresh; else print "The window is too small for the scene (needs $(( WINTER_ROWS + 16 )) rows × 66 columns)."; fi ;;
    *)
      p=${_winter_alias[$1]:-$1}
      if [[ ! -f $WINTER_THEMES/$p ]]; then print "No palette called '$1'. Try: dawn, hearth or harbor."; return 1; fi
      mkdir -p ${_winter_saved:h} && print -r -- $p > $_winter_saved
      _winter_colors $p
      _winter_stop
      _winter_fits && _winter_fresh
      print "Palette: $p (new windows will use it too)" ;;
  esac
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd  _winter_precmd
add-zsh-hook preexec _winter_preexec
add-zsh-hook zshexit _winter_exit

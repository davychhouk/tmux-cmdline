#!/bin/sh
set -eu

# The outer server gives the test client a resizable terminal without a real tty.
unset TMUX TMUX_PANE
tmp=$(mktemp -d /tmp/tmux-cmdline-test.XXXXXX)
outer() { tmux -f /dev/null -S "$tmp/outer" "$@"; }
inner() { tmux -f /dev/null -S "$tmp/inner" "$@"; }
cleanup() {
  inner kill-server 2>/dev/null || true
  outer kill-server 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT

# Skip the installer. Confirmations only need the shell scripts.
mkdir -p "$tmp/plugin/target/release"
cp tmux-cmdline.tmux "$tmp/plugin/"
cp -R scripts "$tmp/plugin/"
ln -s /bin/true "$tmp/plugin/target/release/tmux-cmdline"
inner new-session -d 'sleep 120'
inner set-option -g @tmux-cmdline-dir "$tmp"
inner run-shell "$tmp/plugin/tmux-cmdline.tmux"
mv "$tmp/plugin" "$tmp/updated"
inner run-shell "$tmp/updated/tmux-cmdline.tmux"
inner list-keys -T prefix x | grep -F "$tmp/updated/scripts/tmux-cmdline.sh"

outer new-session -d -x 80 -y 24 "tmux -S $tmp/inner attach"
wait_for() {
  tries=0
  while :; do
    screen=$(outer capture-pane -p)
    case "$screen" in
      *"$1"*) state=visible ;;
      *) state=hidden ;;
    esac
    if [ "$state" = "${2:-visible}" ]; then return 0; fi
    tries=$((tries + 1))
    if [ "$tries" -ge 100 ]; then
      echo "Expected $1 to be ${2:-visible} at ${size:-startup}" >&2
      echo "$screen" >&2
      exit 1
    fi
    sleep 0.05
  done
}

inner set-option -g status-left 'READY'
wait_for READY
for size in 80x8 80x7 24x8 24x9; do
  outer resize-window -x "${size%x*}" -y "${size#*x}"
  inner split-window -h 'sleep 120'
  case "$size" in
    80x8|24x9) prompt='(Y)es' ;;
    *) prompt='(y/n)' ;;
  esac
  for key in n Enter Escape C-c y; do
    outer send-keys C-b x
    wait_for "$prompt"
    if [ "$key" = y ]; then
      inner select-pane -t %0
    fi
    outer send-keys "$key"
    wait_for "$prompt" hidden
    if [ "$key" != y ]; then
      [ "$(inner display-message -p '#{window_panes}')" = 2 ]
    fi
  done
  [ "$(inner list-panes -F '#{pane_id}')" = %0 ]
done

inner bind-key x display-message custom
inner run-shell "$tmp/updated/tmux-cmdline.tmux"
inner list-keys -T prefix x | grep -F custom
inner unbind-key x
inner run-shell "$tmp/updated/tmux-cmdline.tmux"
if inner list-keys -T prefix x 2>/dev/null | grep -q .; then
  exit 1
fi

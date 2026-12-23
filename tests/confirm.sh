#!/bin/sh
. ./tests/setup.sh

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

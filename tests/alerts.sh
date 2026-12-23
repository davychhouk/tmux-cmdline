#!/bin/sh
. ./tests/setup.sh

inner set-option -g @tmux-cmdline-alert-timeout 1500
pid=$(inner list-clients -F '#{client_pid}')
check_queue() {
  if [ "$1" = pending ] && [ -s "$tmp/$pid.pending" ]; then return 0; fi
  if [ "$1" = empty ] && [ ! -e "$tmp/$pid.pending" ]; then return 0; fi
  echo "Unexpected notification queue state during $2" >&2
  tmux -V >&2
  inner list-clients -F '#{client_name} #{client_pid} #{client_prefix}' >&2
  inner show-messages | grep -F "command: display-popup " | head -3 >&2
  ls -la "$tmp" >&2
  outer capture-pane -p >&2
  exit 1
}
# On tmux 3.7+, no message may reach the status line, even briefly.
off_status() {
  [ "$capture" = 0 ] || return 0
  for _ in $(seq 15); do
    case $(outer capture-pane -p | tail -1) in *"$1"*) echo "$1 reached the status line" >&2; exit 1 ;; esac
    sleep 0.02
  done
}
inner display-message -p "silent query" >/dev/null
[ "$(inner show-option -gv @test-hook)" = ran ]
[ "$(inner show-hooks -g after-display-message | grep -c @tmux-cmdline-notify)" = 1 ]
capture=0
inner show-option -gv message-format >/dev/null 2>&1 || capture=1
check_queue empty query

# Disabled alerts keep tmux's native status-line message.
inner set-option -g @tmux-cmdline-alert off
inner display-message disabled-alerts
wait_for disabled-alerts
check_queue empty disabled-alerts
inner set-option -g @tmux-cmdline-alert on
inner set-option -g @tmux-cmdline-background off
inner display-message disabled-background
wait_for disabled-background
check_queue empty disabled-background
inner set-option -g @tmux-cmdline-background on
inner display-message -d 1 ''
wait_for disabled-background hidden
inner display-message ' | Saving...'
check_queue empty spinner

# Alerts appear without waiting for idle. The two completion messages should collapse.
outer send-keys a
start=$(date +%s)
inner display-message 'Tmux environment saved!'
inner display-message 'Tmux environment saved!'
off_status 'Tmux environment saved!'
wait_for ' success '
[ "$(($(date +%s) - start))" -le 1 ]
sleep 0.3
[ "$(outer capture-pane -p | grep -c 'Tmux environment saved!')" = 1 ]
wait_for ' success ' hidden

echo "Checking deferred delivery during pane confirmation"
outer send-keys C-b x
wait_for '(Y)es'
inner display-message 'Tmux restore complete!'
sleep 3
wait_for '(Y)es'
check_queue pending confirmation
outer send-keys n
wait_for ' success '
wait_for 'Tmux restore complete!'
outer send-keys n
wait_for ' success ' hidden

if inner show-hooks -g command-error >/dev/null 2>&1; then
  inner bind-key z select-window -t missingwindow
  outer send-keys C-b z
  off_status missingwindow
  wait_for ' error '
  wait_for missingwindow
  wait_for ' error ' hidden
fi

# Copy mode no longer holds alerts back.
inner copy-mode
inner display-message 'during copy mode'
wait_for 'during copy mode'
wait_for 'during copy mode' hidden
inner send-keys -X cancel

if [ "$capture" = 0 ]; then
  # Neither hook fires for these.
  inner bind-key z list-keys -1 -T prefix z
  outer send-keys C-b z
  off_status 'list-keys'
  wait_for 'list-keys -1'
  wait_for ' info ' hidden
  inner bind-key z if-shell -b true nosuchcommand
  outer send-keys C-b z
  off_status nosuchcommand
  wait_for 'nosuchcommand'
  wait_for ' info ' hidden
  inner set-option -g visual-bell on
  inner new-window -d 'sleep 0.5; printf "\\a"; sleep 30'
  off_status 'Bell in window'
  wait_for 'Bell in window 1'
  wait_for 'Bell in window 1' hidden
  inner kill-window -t :1
fi

outer send-keys C-b :
wait_for ' info '
wait_for foreground
wait_for ' info ' hidden
check_queue empty foreground

echo "Checking background delivery after the result popup"
outer send-keys C-b :
wait_for foreground
inner display-message 'unrelated message'
wait_for foreground hidden
wait_for 'unrelated message'
wait_for 'unrelated message' hidden

inner new-window -d 'sleep 120'
inner display-message -t :1 'target #{window_index}'
# The untargeted expansion would show a separate, earlier popup.
for _ in $(seq 100); do
  case $(outer capture-pane -p) in *'target 1'*) break ;; *'target 0'*) echo "target lost" >&2; exit 1 ;; esac
  sleep 0.05
done
wait_for 'target 1'
wait_for 'target 1' hidden
inner kill-window -t :1

inner run-shell '#{q:@tmux-cmdline-notify} warning "watch out"'
wait_for ' warning '
wait_for 'watch out'
wait_for ' warning ' hidden

# A second client must not get a message targeted at the first.
client=$(inner display-message -p '#{client_name}')
outer new-window -d "tmux -S $tmp/inner attach"
sleep 0.5
inner display-message -c "$client" 'targeted message'
wait_for ' info '
wait_for 'targeted message'
if outer capture-pane -p -t :1 | grep -Fq 'targeted message'; then exit 1; fi

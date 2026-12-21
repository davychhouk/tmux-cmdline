#!/bin/sh
. ./tests/setup.sh

inner set-option -g @tmux-cmdline-alert-idle 1
inner set-option -g @tmux-cmdline-alert-timeout 1500
pid=$(inner list-clients -F '#{client_pid}')
check_queue() {
  if [ "$1" = pending ] && [ -s "$tmp/$pid.pending" ]; then return 0; fi
  if [ "$1" = empty ] && [ ! -e "$tmp/$pid.pending" ]; then return 0; fi
  echo "Unexpected notification queue state during $2" >&2
  tmux -V >&2
  inner list-clients -F '#{client_name} #{client_pid} #{client_activity} #{client_prefix} #{pane_in_mode}' >&2
  inner show-messages | grep -F "command: display-popup " | head -3 >&2
  ls -la "$tmp" >&2
  outer capture-pane -p >&2
  exit 1
}
inner display-message -p "silent query" >/dev/null
[ "$(inner show-option -gv @test-hook)" = ran ]
[ "$(inner show-hooks -g after-display-message | grep -c @tmux-cmdline-notify)" = 1 ]
check_queue empty query

inner set-option -g @tmux-cmdline-alert off
inner display-message disabled
check_queue empty disabled-alerts
inner set-option -g @tmux-cmdline-alert on
inner set-option -g @tmux-cmdline-background off
inner display-message disabled
check_queue empty disabled-background
inner set-option -g @tmux-cmdline-background on
inner display-message ' | Saving...'
check_queue empty spinner

# Typing keeps a burst queued. The two completion messages should collapse.
inner display-message 'Tmux environment saved!'
inner display-message 'Tmux environment saved!'
check_queue pending capture
for key in a b c d e f; do
  outer send-keys "$key"
  sleep 0.4
done
check_queue pending typing
wait_for ' success '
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
  wait_for ' error '
  wait_for missingwindow
  wait_for ' error ' hidden
fi

outer send-keys C-b :
wait_for ' info '
wait_for foreground
wait_for ' info ' hidden
check_queue empty foreground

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

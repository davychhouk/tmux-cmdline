#!/bin/sh
. ./tests/setup.sh

inner set-option -g @tmux-cmdline-alert-idle 1
inner set-option -g @tmux-cmdline-alert-timeout 1500
pid=$(inner display-message -p '#{client_pid}')
[ "$(inner show-option -gv @test-hook)" = ran ]
[ "$(inner show-hooks -g after-display-message | grep -c @tmux-cmdline-notify)" = 1 ]
[ ! -e "$tmp/$pid.pending" ]

inner set-option -g @tmux-cmdline-alert off
inner display-message disabled
[ ! -e "$tmp/$pid.pending" ]
inner set-option -g @tmux-cmdline-alert on
inner set-option -g @tmux-cmdline-background off
inner display-message disabled
[ ! -e "$tmp/$pid.pending" ]
inner set-option -g @tmux-cmdline-background on
inner display-message ' | Saving...'
[ ! -e "$tmp/$pid.pending" ]

# Typing keeps a burst queued. The two completion messages should collapse.
inner display-message 'Tmux environment saved!'
inner display-message 'Tmux environment saved!'
for key in a b c d e f; do
  outer send-keys "$key"
  sleep 0.4
done
[ -s "$tmp/$pid.pending" ]
wait_for ' success '
[ "$(outer capture-pane -p | grep -c 'Tmux environment saved!')" = 1 ]
wait_for ' success ' hidden

outer send-keys C-b x
wait_for '(Y)es'
inner display-message 'Tmux restore complete!'
sleep 3
wait_for '(Y)es'
[ -s "$tmp/$pid.pending" ]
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
[ ! -e "$tmp/$pid.pending" ]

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

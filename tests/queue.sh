#!/bin/sh
. ./tests/setup.sh

inner set -g @tmux-cmdline-alert-idle 0
inner set -g @tmux-cmdline-alert-timeout 1200
pid=$(inner list-clients -F '#{client_pid}')

# Simultaneous senders must retain their own messages and leave the prompt usable.
inner command-prompt -b -p 'NATIVE' 'display-message %%'
wait_for NATIVE
for n in 1 2 3 4; do inner display-message "burst-$n" & done
wait
inner display-message -F 'pane #{pane_id}'
inner run-shell '#{q:@tmux-cmdline-notify} error "separate error"'
sleep 2
outer send-keys -l abcdef
wait_for 'abcdef'
outer send-keys C-c
wait_for ' info '
for n in 1 2 3 4; do wait_for "burst-$n"; done
wait_for 'pane %0'
wait_for 'separate error' hidden
wait_for ' error '
wait_for 'separate error'
wait_for 'burst-1' hidden
wait_for ' error ' hidden

inner display-popup -E 'echo OTHER; sleep 3' &
other=$!
wait_for OTHER
inner display-message 'deferred alert'
wait "$other"
wait_for 'deferred alert'
wait_for 'deferred alert' hidden

# Keep the backlog bounded and signal both queue and display overflow.
inner command-prompt -b -p 'PAUSE' 'display-message %%'
wait_for PAUSE
inner set -g @tmux-cmdline-alert-max-height 4
for n in $(seq 1 36); do inner display-message "queued-$n"; done
[ "$(wc -l <"$tmp/$pid.pending")" -eq 32 ]
grep -qx 'info queued-36' "$tmp/$pid.pending"
outer send-keys C-c
wait_for 'Older notifications omitted'
wait_for 'more lines'

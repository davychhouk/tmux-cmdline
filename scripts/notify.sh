#!/bin/sh
set -eu

# The hook sends only the event and client. Never interpolate message text into shell code.
event=$1
case $event in
  drain) pid=$2 ;;
  after-display-message | command-error) client=${2:-$(tmux display-message -p '#{client_name}')} ;;
  info | success | warning | error) client=${3:-$(tmux display-message -p '#{client_name}')} ;;
  *) exit 1 ;;
esac
if [ "$event" != drain ]; then
  [ -n "$client" ] || exit 0
  pid=$(tmux list-clients -F '#{client_name} #{client_pid}' | awk -v c="$client" '$1 == c {print $2}')
fi
case $pid in '' | *[!0-9]*) exit 0 ;; esac
dir=$(tmux show-option -gqv @tmux-cmdline-dir)
[ -d "$dir" ] || exit 0
base="$dir/$pid"

case $event in
  drain)
    while mkdir "$base.worker" 2>/dev/null; do
      trap 'rm -f "$base.batch"; rmdir "$base.worker"' EXIT
      idle=$(tmux show-option -gqv @tmux-cmdline-alert-idle)
      case "$idle" in '' | *[!0-9]*) idle=2 ;; esac
      while [ -s "$base.pending" ]; do
        sleep 1
        state=$(tmux list-clients -F '#{client_pid} #{client_name} #{client_activity} #{client_prefix} #{pane_in_mode}' |
          awk -v p="$pid" '$1 == p {print $2, $3, $4, $5}')
        if [ -z "$state" ]; then
          rm -f "$base.pending"
          exit 0
        fi
        client=${state%% *}
        state=${state#* }
        [ "${state#* }" = "0 0" ] || continue
        [ "$(($(date +%s) - ${state%% *}))" -gt "$idle" ] || continue
        [ ! -e "$base" ] && [ ! -e "$base.active" ] && [ ! -e "$base.confirm" ] && [ ! -e "$base.saving" ] || continue
        mv "$base.pending" "$base.batch"
        "$(dirname "$0")/tmux-cmdline.sh" background "$base.batch" "$client"
        rm -f "$base.batch"
      done
      rmdir "$base.worker"
      trap - EXIT
      [ -s "$base.pending" ] || break
    done
    exit 0
    ;;
  after-display-message | command-error)
    # The foreground alert reads this client's log until command execution ends.
    [ ! -e "$base" ] && [ ! -e "$base.active" ] || exit 0
    message=$(tmux show-messages | awk -v client="$client" '
    $2 ~ /^client-[0-9]+$/ && $3 == "message:" {exit}
    $2 == client && $3 == "message:" {sub(/^[^ ]+ [^ ]+ message: /, ""); print; exit}')
    case "$message" in
      '' | ' '?\ Saving... | ' '?\ Restoring...) exit 0 ;;
      'Tmux environment saved!' | 'Tmux restore complete!') level=success ;;
      *) level=info ;;
    esac
    [ "$event" != command-error ] || level=error
    tmux display-message -c "$client" -d 1 ''
    ;;
  *)
    [ "$(tmux show-option -gqv @tmux-cmdline-alert)" != off ] || exit 0
    [ "$(tmux show-option -gqv @tmux-cmdline-background)" != off ] || exit 0
    level=$event
    message=$2
    ;;
esac

umask 077
# Keep each queued message on one line and strip terminal control characters.
message=$(printf '%s' "$message" | LC_ALL=C tr -d '[:cntrl:]')
printf '%s %s\n' "$level" "$message" >>"$base.pending"

# Detach through tmux so the sender never waits for the popup to close.
tmux run-shell -b "#{q:@tmux-cmdline-notify} drain $pid"

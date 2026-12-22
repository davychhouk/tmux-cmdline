#!/bin/sh
set -eu
umask 077

event=$1
case $event in
  drain) pid=$2 ;;
  status)
    # tmux kills a format job when the next message replaces it, so detach first.
    if [ -z "${TMUX_CMDLINE_DETACHED-}" ]; then
      TMUX_CMDLINE_DETACHED=1 "$0" "$@" </dev/null >/dev/null 2>&1 &
      exit 0
    fi
    client=${2#x}
    ;;
  after-display-message)
    client=${3#x}
    [ -n "$client" ] || client=${2#x}
    ;;
  command-error) client=${2#x} ;;
  info | success | warning | error) client=${3-} ;;
  *) exit 1 ;;
esac
if [ "$event" != drain ]; then
  [ -n "$client" ] || client=$(tmux display-message -p '#{client_name}')
  pid=$(tmux list-clients -F '#{client_name} #{client_pid}' | awk -v c="$client" '$1 == c {print $2}')
fi
case $pid in '' | *[!0-9]*) exit 0 ;; esac
dir=$(tmux show-option -gqv @tmux-cmdline-dir)
[ -d "$dir" ] || exit 0
base="$dir/$pid"
lock="tmux-cmdline-$pid"
# Turn signals into exits so EXIT traps release the worker and queue locks.
trap 'exit 1' HUP INT TERM

# The foreground alert owns every message while its command runs, then only its own.
owned() {
  [ -e "$base.active" ] && { [ ! -s "$base.active" ] || grep -Fxq -- "$message" "$base.active"; }
}

# tmux ignores command-prompt before checking its type when a prompt is active.
# Run the check as a hook so the invalid type never triggers user command-error hooks.
prompt_busy() {
  probe="@tmux-cmdline-probe-$pid"
  tmux set-hook -g "$probe" "command-prompt -b -t '$client' -T tmux-cmdline-probe"
  result=$(tmux set-hook -R "$probe" 2>&1 || true)
  tmux set-hook -gu "$probe"
  [ "$result" != "unknown type: tmux-cmdline-probe" ]
}

if [ "$event" = drain ]; then
  while mkdir "$base.worker" 2>/dev/null; do
    trap 'rmdir "$base.worker"' EXIT
    while [ -s "$base.pending" ] || [ -s "$base.batch" ]; do
      state=$(tmux list-clients -F '#{client_pid} #{client_name} #{client_prefix}' |
        awk -v p="$pid" '$1 == p {print $2, $3}')
      if [ -z "$state" ]; then
        rm -f "$base.pending" "$base.batch"
        exit 0
      fi
      client=${state% *}
      # A popup opened mid prefix sequence would swallow the bound key.
      if [ "${state##* }" != 0 ] || [ -e "$base" ] || [ -e "$base.active" ] || [ -e "$base.confirm" ] ||
        [ -e "$base.saving" ] || prompt_busy; then
        sleep 1
        continue
      fi
      if [ ! -s "$base.batch" ]; then
        tmux wait-for -L "$lock"
        mv "$base.pending" "$base.batch" || true
        tmux wait-for -U "$lock"
      fi
      before=$(wc -l <"$base.batch")
      "$(dirname "$0")/tmux-cmdline.sh" background "$base.batch" "$client"
      # Another overlay kept the popup from opening.
      [ "$(wc -l <"$base.batch")" != "$before" ] || sleep 1
    done
    rm -f "$base.batch"
    rmdir "$base.worker"
    trap - EXIT
    [ -s "$base.pending" ] || break
  done
  exit 0
fi

case $event in
  status)
    message=${3#x}
    tmux display-message -c "$client" -d 1 ''
    # Give a command-error hook for this message time to mark it.
    sleep 0.2
    level=info
    if [ "$(cat "$base.error" 2>/dev/null)" = "$message" ]; then
      level=error
      rm -f "$base.error"
    fi
    case "$message" in
      ' '?\ Saving... | ' '?\ Restoring...) exit 0 ;;
      'Tmux environment saved!' | 'Tmux restore complete!') level=success ;;
    esac
    ;;
  after-display-message | command-error)
    if [ "$event" = after-display-message ]; then
      message=${4#x}
      [ -n "$message" ] || message=${5#x}
      if [ "$6" != x1 ]; then
        # Expand against the original target, which the hook does not apply.
        target=${7#x}
        message=$(tmux display-message -p -c "$client" ${target:+-t "$target"} -F "$message" 2>/dev/null) ||
          message=$(tmux display-message -p -c "$client" -F "$message")
      fi
      case "$message" in
        '' | ' '?\ Saving... | ' '?\ Restoring...) exit 0 ;;
        'Tmux environment saved!' | 'Tmux restore complete!') level=success ;;
        *) level=info ;;
      esac
    else
      level=error
      message=$(tmux show-messages | awk -v client="$client" '
        $2 ~ /^client-[0-9]+$/ && $3 == "message:" {exit}
        $2 == client && $3 == "message:" && NF > 3 {sub(/^[^ ]+ [^ ]+ message: /, ""); print; exit}')
      ! owned || exit 0
      if [ "${3-}" = mark ]; then
        printf '%s' "$message" >"$base.error"
        exit 0
      fi
    fi
    tmux display-message -c "$client" -d 1 ''
    ;;
  *)
    [ "$(tmux show-option -gqv @tmux-cmdline-alert)" != off ] || exit 0
    [ "$(tmux show-option -gqv @tmux-cmdline-background)" != off ] || exit 0
    level=$event
    message=$2
    ;;
esac

# Serialize short queue updates only. Never hold the lock while waiting for input.
message=$(printf '%s' "$message" | LC_ALL=C tr -d '[:cntrl:]' | cut -c 1-2048)
[ -n "$message" ] || exit 0
tmux wait-for -L "$lock"
trap 'tmux wait-for -U "$lock"' EXIT
# Explicit alerts never reach the message log, so the foreground cannot own them.
case $event in status | after-display-message | command-error) if owned; then exit 0; fi ;; esac
# The batch may hold the previous message once delivery starts immediately.
if [ "$(cat "$base.batch" "$base.pending" 2>/dev/null | tail -n 1)" != "$level $message" ]; then
  if [ -f "$base.pending" ] && [ "$(wc -l <"$base.pending")" -ge 32 ]; then
    printf '%s\n' 'warning Older notifications omitted' >"$base.next"
    tail -n 30 "$base.pending" >>"$base.next"
    mv "$base.next" "$base.pending"
  fi
  printf '%s %s\n' "$level" "$message" >>"$base.pending"
fi
tmux wait-for -U "$lock"
trap - EXIT
tmux run-shell -b "#{q:@tmux-cmdline-notify} drain $pid"

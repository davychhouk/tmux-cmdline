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
  # Notification workers can outlive the server and write while rm runs.
  for _ in $(seq 50); do
    if rm -rf "$tmp" 2>/dev/null; then return 0; fi
    sleep 0.1
  done
  rm -rf "$tmp"
}
trap cleanup EXIT

# Use a local stub so the test never downloads a binary.
mkdir -p "$tmp/plugin/target/release"
cp tmux-cmdline.tmux "$tmp/plugin/"
cp -R scripts "$tmp/plugin/"
cat >"$tmp/plugin/target/release/tmux-cmdline" <<'EOF'
#!/bin/sh
echo "display-message foreground" >"$1"
EOF
chmod +x "$tmp/plugin/target/release/tmux-cmdline"
inner new-session -d 'sleep 120'
inner set-option -g @tmux-cmdline-dir "$tmp"
inner set-hook -g after-display-message 'set-option -g @test-hook ran'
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

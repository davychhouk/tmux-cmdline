#!/bin/sh
. ./tests/setup.sh

# Simulate Resurrect's stock binding and quiet mode.
cat >"$tmp/save.sh" <<'SAVE'
#!/bin/sh
if [ "${1-}" != quiet ]; then
  tmux display-message 'Saving...'
  exit 0
fi
sleep 1
test ! -e "$0.fail"
SAVE
chmod +x "$tmp/save.sh"
inner set-option -g @resurrect-save-script-path "$tmp/save.sh"
inner bind-key C-s run-shell "$tmp/save.sh"
inner run-shell "$tmp/updated/tmux-cmdline.tmux"
inner set-option -g @tmux-cmdline-alert-timeout 1000

outer send-keys C-b C-s
wait_for 'Saving...'
wait_for 'Tmux environment saved!'
wait_for ' success ' hidden
touch "$tmp/save.sh.fail"
outer send-keys C-b C-s
wait_for 'Saving...'
wait_for 'Tmux environment save failed!'
wait_for ' error ' hidden
if inner show-messages | grep -E ' message: .*([Ss]aving|environment save)'; then exit 1; fi

inner bind-key C-s display-message custom
inner run-shell "$tmp/updated/tmux-cmdline.tmux"
inner list-keys -T prefix C-s | grep -F custom

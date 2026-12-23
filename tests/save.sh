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
[ ! -e "$0.fail" ] || exit 1
[ ! -e "$0.skip" ] || exit 0
dir=$(tmux show-option -gqv @resurrect-dir)
printf 'pane\t0\nwindow\t0\nstate\t0\n' >"$dir/snapshot.$$"
ln -fs "snapshot.$$" "$dir/last"
SAVE
chmod +x "$tmp/save.sh"
inner set-option -g @resurrect-dir "$tmp"
inner set-option -g @resurrect-save-script-path "$tmp/save.sh"
inner bind-key C-s run-shell "$tmp/save.sh"
inner run-shell "$tmp/updated/tmux-cmdline.tmux"
inner set-option -g @tmux-cmdline-alert-timeout 1000

outer send-keys C-b C-s
wait_for 'Saving...'
wait_for 'Tmux environment saved!'
wait_for ' success ' hidden
# Resurrect can exit zero without writing; the earlier snapshot must not count.
touch "$tmp/save.sh.skip"
outer send-keys C-b C-s
wait_for 'Tmux environment save failed!'
wait_for ' error ' hidden
rm "$tmp/save.sh.skip"
touch "$tmp/save.sh.fail"
outer send-keys C-b C-s
wait_for 'Saving...'
wait_for 'Tmux environment save failed!'
wait_for ' error ' hidden
if inner show-messages | grep -E ' message: .*([Ss]aving|environment save)'; then exit 1; fi

inner bind-key C-s display-message custom
inner run-shell "$tmp/updated/tmux-cmdline.tmux"
inner list-keys -T prefix C-s | grep -F custom

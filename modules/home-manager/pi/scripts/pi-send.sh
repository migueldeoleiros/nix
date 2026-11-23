# usage: pi-send <target> [text...]   (text from stdin if omitted)
[ $# -ge 1 ] || { echo "usage: pi-send <target> [text]" >&2; exit 2; }
target=$1; shift
if [ $# -gt 0 ]; then text="$*"; else text=$(cat); fi

pane=
if [[ $target == %* ]]; then
  pane=$target
else
  while read -r id win; do
    if [ "$win" = "$target" ] || [ "$win" = "wm-$target" ]; then pane=$id; break; fi
  done < <(tmux list-panes -a -F '#{pane_id} #{window_name}' 2>/dev/null || true)
fi

root=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/pi-inbox
if [ -n "$pane" ] && [ -f "$root/$pane/pid" ] && kill -0 "$(cat "$root/$pane/pid")" 2>/dev/null; then
  from=${PI_SEND_FROM:-}
  if [ -z "$from" ] && [ -n "${TMUX_PANE:-}" ]; then
    from=$(tmux display-message -p -t "$TMUX_PANE" '#{window_name}' 2>/dev/null || true)
  fi
  from=${from:-$(hostname)}
  tmp=$(mktemp "$root/$pane/.tmp.XXXXXX")
  jq -n --arg from "$from" --arg text "$text" '{from:$from,text:$text}' > "$tmp"
  mv "$tmp" "$root/$pane/$(date +%s%N)-$$.json"
  exit 0
fi
exec workmux send "${pane:-$target}" "$text"

# usage: pi-dispatch <prompt-file> <add|open> <workmux arguments...>
if [[ $# -lt 3 || ( $2 != add && $2 != open ) ]]; then
  echo 'usage: pi-dispatch <prompt-file> <add|open> <workmux arguments...>' >&2
  exit 2
fi
prompt=$1
shift
for arg in "$@"; do
  case "$arg" in
    -p*|-P*|-e|--prompt*|--headless)
      echo 'pi-dispatch requires a live agent and takes the prompt file as its first argument' >&2
      exit 2 ;;
  esac
done

# Never infer the coordinator from the currently attached tmux client.
if [[ ! ${TMUX_PANE:-} =~ ^%[0-9]+$ ]] ||
   ! pane=$(tmux display-message -p -t "$TMUX_PANE" '#{pane_id}') ||
   [[ $pane != "$TMUX_PANE" ]]; then
  echo 'pi-dispatch must run from a live tmux pane (TMUX_PANE)' >&2
  exit 2
fi

tmp=$(mktemp)
trap 'rm -f -- "$tmp"' EXIT
cat -- "$prompt" > "$tmp"
# Backticks are literal Markdown in the worker prompt.
# shellcheck disable=SC2016
printf '\n\nReport blockers promptly with `pi-send %s "<blocker>"`. When finished, run `pi-send %s "<result and checks>"`.\n' "$pane" "$pane" >> "$tmp"
workmux "$@" -P "$tmp"

#!/usr/bin/env bash
set -u

display_works() {
  [[ -n ${DISPLAY:-} ]] && timeout 5 xdpyinfo >/dev/null 2>&1
}

# Yazi may outlive an SSH connection. Read X11 variables from the newest
# attached tmux client instead of using Yazi's stale environment.
if ! display_works \
  && [[ -n ${TMUX:-} ]]; then
  client_pid=$(tmux display-message -p '#{client_pid}' 2>/dev/null || true)
  client_pids=""
  [[ -n $client_pid ]] && client_pids="$client_pid"
  [[ -z $client_pids ]] && client_pids=$(tmux list-clients -F '#{client_activity} #{client_pid}' 2>/dev/null | sort -rn | cut -d' ' -f2-)

  while read -r client_pid; do
    [[ -n $client_pid ]] || continue
    [[ -r "/proc/$client_pid/environ" ]] || continue
    live_display=""
    live_xauthority=""
    while IFS= read -r -d '' entry; do
      case "$entry" in
        DISPLAY=*) live_display=${entry#DISPLAY=} ;;
        XAUTHORITY=*) live_xauthority=${entry#XAUTHORITY=} ;;
      esac
    done < "/proc/$client_pid/environ"
    if [[ -n $live_display ]]; then
      export DISPLAY="$live_display"
      [[ -n $live_xauthority ]] && export XAUTHORITY="$live_xauthority"
      break
    fi
  done <<< "$client_pids"
fi

if display_works; then
  for viewer in mupdf-gl zathura; do
    if command -v "$viewer" >/dev/null; then
      if [[ $viewer == mupdf-gl ]]; then
        # The local mupdf-gl wrapper adds this path to its own window title.
        if [[ -n ${1:-} ]]; then
          if pdf_path=$(realpath -ms -- "$1"); then
            title_path=$pdf_path
            for ((i = 0; i < 4; i++)); do
              [[ $title_path == */* ]] || break
              title_path=${title_path%/*}
            done
            if [[ -n $title_path ]]; then
              title_path=${pdf_path#"$title_path"/}
            else
              title_path=${pdf_path#/}
            fi
            # MuPDF's own basename logic treats both slash and backslash as separators.
            title_basename=${1##*\\}
            title_basename=${title_basename##*/}
            export YAZI_MUPDF_BASENAME="$title_basename" YAZI_MUPDF_TITLE_PATH="$title_path"
          fi
        fi
        exec "$viewer" -r 180 -A 8 "$@"
      fi
      exec "$viewer" "$@"
    fi
  done
fi

exec xdg-open "$@"

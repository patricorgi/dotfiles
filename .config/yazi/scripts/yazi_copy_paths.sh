#!/usr/bin/env bash
set -euo pipefail

(( $# > 0 )) || exit 0

if [[ -n ${TMUX:-} ]]; then
	printf '%s\n' "$@" | tmux load-buffer -w -
elif [[ $(uname -s) == Darwin ]] && command -v pbcopy >/dev/null 2>&1; then
	printf '%s\n' "$@" | pbcopy
else
	# Background Yazi tasks have no controlling tty and capture stdout.
	# Find the terminal on an ancestor's stdout instead of using /dev/tty.
	terminal=
	pid=$PPID
	for (( depth = 0; depth < 16 && pid > 1; depth++ )); do
		candidate=$(readlink "/proc/$pid/fd/1" 2>/dev/null || true)
		if [[ $candidate == /dev/pts/[0-9]* && -w $candidate ]]; then
			terminal=$candidate
			break
		fi
		pid=$(awk '/^PPid:/ { print $2 }' "/proc/$pid/status" 2>/dev/null || true)
		[[ $pid =~ ^[0-9]+$ ]] || break
	done
	if [[ -z $terminal ]]; then
		printf 'Cannot find Yazi terminal for clipboard copying.\n' >&2
		exit 1
	fi
	encoded=$(printf '%s\n' "$@" | base64 | tr -d '\r\n')
	printf '\033]52;c;%s\007' "$encoded" > "$terminal"
fi

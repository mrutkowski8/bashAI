#!/usr/bin/env bash
set -o pipefail
PROG=${0##*/}
DIR=${XDG_CONFIG_HOME:-$HOME/.config}/bashai
KEY_FILE=$DIR/gemini_key
PROMPT_FILE=$DIR/prompt
API=${GEMINI_API_BASE:-https://generativelanguage.googleapis.com/v1beta}
MODEL=${GEMINI_MODEL:-gemini-flash-latest}
DEFAULT_PROMPT="you are a knowledgeable, precise assistant answering in a terminal. be correct and concise, go into detail only when needed. use plain text and light Markdown (lists, **bold**, \`code\`, code blocks), no tables or LaTeX"

if [[ -t 1 && -z $NO_COLOR ]]; then B=$'\033[1m' D=$'\033[2m' C=$'\033[36m' G=$'\033[32m' E=$'\033[31m' R=$'\033[0m'; fi
err()  { printf '%s\n' "$E$*$R" >&2; }
note() { printf '%s\n' "$D$*$R" >&2; }
usage() {
  printf '%s - ask Google Gemini from your terminal\n\n' "$PROG"
  printf '  %-28s %s\n' "$PROG" "chat, it remembers the conversation" \
    "" "commands: /new  /model NAME  /key  /help  /exit" "" "Ctrl-C cancels an answer, Ctrl-D quits" \
    "$PROG \"question\"" "ask once and print the answer" \
    "cat file | $PROG \"explain\"" "send piped text along with the question" \
    "$PROG -m MODEL ..." "use another model (default: $MODEL)" \
    "$PROG --setup" "enter or change your free API key"
  printf '\nfree key: https://aistudio.google.com/apikey\nsaved in %s (GEMINI_API_KEY overrides it)\n' "$KEY_FILE"
  printf 'instructions for the AI: edit %s\n' "$PROMPT_FILE"
}

for c in curl jq; do
  command -v $c >/dev/null || { err "missing $c, install it with: sudo apt install $c (Debian/Ubuntu) or brew install $c (macOS)"; exit 1; }
done
T=$(mktemp -d "${TMPDIR:-/tmp}/ai.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
echo '[]' > "$T/hist"

api() {
  local spin rc
  if [[ -t 2 ]]; then
    (s='|/-\'; i=0; while :; do printf '\r%s thinking...' "${s:i++%4:1}" >&2; sleep .1; done) & spin=$!
  fi
  CODE=$(printf 'header = "x-goog-api-key: %s"\n' "$KEY" | curl -sS -K - -X "$1" --connect-timeout 10 --max-time 180 \
    -H 'Content-Type: application/json' ${3:+--data-binary "@$3"} -o "$T/resp" -w '%{http_code}' "$API/$2" 2>"$T/err")
  rc=$?
  if [[ -n $spin ]]; then kill $spin; wait $spin; printf '\r\033[K' >&2; fi 2>/dev/null
  return $rc
}

ask() {
  local try delay msg s=${AI_SYSTEM_PROMPT:-$(grep -v '^#' "$PROMPT_FILE" 2>/dev/null)}
  [[ -n ${s//[[:space:]]/} ]] || s=$DEFAULT_PROMPT
  printf '%s' "$1" > "$T/q"
  jq -n --slurpfile h "$T/hist" --rawfile q "$T/q" --arg s "$s" \
    '{systemInstruction: {parts: [{text: $s}]}, contents: ($h[0] + [{role: "user", parts: [{text: $q}]}])}' > "$T/body"
  for try in 1 2; do
    api POST "models/$MODEL:generateContent" "$T/body" ||
      { [[ $? == 130 ]] && note "(cancelled)" || err "can't reach Gemini: $(head -n 1 "$T/err")"; return 1; }
    [[ $CODE == 429 && $try == 1 ]] || break
    delay=$(jq -r 'first((.error.details[]?.retryDelay // empty | rtrimstr("s") | tonumber?), 99) | ceil' "$T/resp" 2>/dev/null)
    (( ${delay:-99} <= 60 )) || break
    note "Gemini rate limit, retrying in ${delay}s..."
    sleep "$delay" || { note "(cancelled)"; return 1; }
  done
  if [[ $CODE != 200 ]]; then
    msg=$(jq -r '.error.message // empty' "$T/resp" 2>/dev/null | head -n 1)
    err "Gemini error $CODE: ${msg:-$(head -c 200 "$T/resp")}"
    [[ $msg == *"API key"* ]] && err "enter a new key with: $PROG --setup"
    return 1
  fi
  jq -r '[.candidates[0].content.parts[]? | select(.thought != true) | .text // empty] | join("")' "$T/resp" > "$T/a"
  if [[ -z $(tr -d '[:space:]' < "$T/a") ]]; then
    err "Gemini gave no answer ($(jq -r '.promptFeedback.blockReason // .candidates[0].finishReason // "empty"' "$T/resp"))"
    return 1
  fi
  render < "$T/a"
  jq -c --rawfile q "$T/q" --rawfile a "$T/a" \
    '(. + [{role: "user", parts: [{text: $q}]}, {role: "model", parts: [{text: $a}]}])[-20:]' "$T/hist" > "$T/h2" &&
    mv "$T/h2" "$T/hist"
}

render() {
  [[ -n $R ]] || { cat; return; }
  awk -v B="$B" -v C="$C" -v R="$R" '
    function fmt(s, re, on, n) {
      while (match(s, re)) s = substr(s, 1, RSTART-1) on substr(s, RSTART+n, RLENGTH-2*n) R substr(s, RSTART+RLENGTH)
      return s
    }
    /^[ \t]*```/ { code = !code; next }
    code         { print C $0 R; next }
    /^#+[ \t]/   { sub(/^#+[ \t]+/, ""); print B $0 R; next }
                 { print fmt(fmt($0, "\\*\\*[^*]+\\*\\*", B, 2), "`[^`]+`", C, 1) }'
}

setup() {
  local k msg
  echo "get a free Gemini API key at ${C}https://aistudio.google.com/apikey${R}" >&2
  for _ in 1 2 3; do
    read -rsp "paste your API key (hidden, enter to cancel): " k; echo >&2
    k=${k//[[:space:]]/}
    [[ -n $k ]] || { err "cancelled"; return 1; }
    if KEY=$k api GET "models?pageSize=1" && [[ $CODE == 200 ]]; then
      mkdir -p "$DIR" && (umask 077; echo "$k" > "$KEY_FILE") || return 1
      KEY=$k; echo "${G}key works, saved to $KEY_FILE${R}" >&2
      if [[ ! -e $PROMPT_FILE ]]; then
        printf '%s\n' "# instructions for the AI, sent with every question, write your own below" \
          "# lines starting with # are ignored, leave the file empty to use the default" "$DEFAULT_PROMPT" > "$PROMPT_FILE"
        echo "created $PROMPT_FILE, edit it to change how the AI answers" >&2
      fi
      return 0
    fi
    msg=$(jq -r '.error.message // empty' "$T/resp" 2>/dev/null)
    err "that key didn't work: ${msg:-could not reach Gemini}"
  done
  return 1
}

chat() {
  local q rc P=$'\001'"$G$B"$'\002''you>'$'\001'"$R"$'\002'' '
  trap : INT
  mkdir -p "$DIR"; HISTFILE=$DIR/history; history -r; set -o history
  echo "${B}Gemini chat${R} ${D}($MODEL) - /help for commands, Ctrl-D to quit${R}"
  while :; do
    IFS= read -erp "$P" q; rc=$?
    (( rc > 128 )) && { echo; continue; }
    (( rc )) && { echo; return; }
    case $q in
      '') ;;
      /exit|/quit|exit|quit) return ;;
      /new)    echo '[]' > "$T/hist"; note "started a new conversation" ;;
      /key)    setup ;;
      /help)   usage ;;
      /model*) [[ $q == "/model "?* ]] && MODEL=${q#/model }; note "model: $MODEL" ;;
      /*)      err "unknown command, try /help" ;;
      *)       history -s -- "$q"; history -w; echo; ask "$q"; echo ;;
    esac
  done
}

while [[ $1 == -* ]]; do
  case $1 in
    -h|--help)  usage; exit ;;
    --setup)    setup; exit ;;
    -m|--model) [[ -n $2 ]] || { err "-m needs a model name"; exit 2; }; MODEL=$2; shift 2 ;;
    --)         shift; break ;;
    *)          err "unknown option $1, see --help"; exit 2 ;;
  esac
done

KEY=${GEMINI_API_KEY:-$(cat "$KEY_FILE" 2>/dev/null)}; KEY=${KEY//[[:space:]]/}
if [[ -z $KEY ]]; then
  [[ -t 0 ]] || { err "no API key yet, run '$PROG --setup' in a terminal first"; exit 1; }
  echo "no Gemini API key saved yet" >&2
  setup || exit 1
fi

if [[ $# -gt 0 || ! -t 0 ]]; then
  q=$*
  [[ -p /dev/stdin || -f /dev/stdin ]] && q=${q:+$q$'\n\n'}$(cat)
  [[ -n ${q//[[:space:]]/} ]] || { err "no question given, try: $PROG \"what is DNS?\""; exit 2; }
  ask "$q"; exit
fi
chat

# openclaw-stt AUDIO_FILE -> transcript on stdout (nothing else); logs to stderr.
{ writeShellApplication, coreutils, ffmpeg-headless, transcribe, modelFile }:
writeShellApplication {
  name = "openclaw-stt";
  runtimeInputs = [ coreutils ffmpeg-headless ];
  text = ''
    umask 077
    [[ $# -eq 1 && -f "$1" ]] || { echo "usage: openclaw-stt AUDIO_FILE" >&2; exit 2; }
    tmp="$(mktemp -d "''${TMPDIR:-/tmp}/openclaw-stt.XXXXXX")"
    trap 'rm -rf "$tmp"' EXIT
    nice -n 19 ffmpeg -nostdin -hide_banner -loglevel error -i "$1" \
      -vn -ac 1 -ar 16000 -c:a pcm_s16le -f wav "$tmp/in.wav" >&2
    # No -l: the model auto-detects the language (es/en/mixed).
    nice -n 19 ${transcribe}/bin/transcribe-cli -q --threads 2 \
      -m ${modelFile} -o "$tmp/out.txt" "$tmp/in.wav" >/dev/null 2>"$tmp/err.log" \
      || { cat "$tmp/err.log" >&2; echo "openclaw-stt: transcription failed" >&2; exit 1; }
    [[ -s "$tmp/out.txt" ]] || { cat "$tmp/err.log" >&2; echo "openclaw-stt: empty transcript" >&2; exit 1; }
    cat "$tmp/out.txt"
  '';
}

# Starts the packaged daemon on loopback and checks /api/health, the web UI at / and `paseo ls`.
# Runs in the build sandbox (or, on the Hyades runner with sandbox = false, in the job's microVM: the
# shim is not needed here because the fixed port is not 0, and the port-0 listeners are not exercised).
{ paseo, runCommand, curl }:
runCommand "paseo-smoke" { nativeBuildInputs = [ paseo curl ]; } ''
  set -eu
  export HOME=$TMPDIR/home PASEO_HOME=$TMPDIR/home/.paseo
  mkdir -p $HOME
  port=$((20000 + $$ % 10000))
  PASEO_LISTEN=127.0.0.1:$port PASEO_RELAY_ENABLED=false PASEO_WEB_UI_ENABLED=true \
    PASEO_VOICE_MODE_ENABLED=false PASEO_DICTATION_ENABLED=false \
    paseo-server > $TMPDIR/daemon.log 2>&1 &
  pid=$!
  ok=0
  for i in $(seq 60); do
    if curl -fsS http://127.0.0.1:$port/api/health; then ok=1; break; fi
    kill -0 $pid 2>/dev/null || break
    sleep 2
  done
  if [ $ok = 1 ]; then
    curl -fsS http://127.0.0.1:$port/ | grep -qi '<html' || ok=0
    cli=0
    for i in $(seq 30); do paseo --host 127.0.0.1:$port ls && { cli=1; break; }; sleep 2; done
    [ $cli = 1 ] || ok=0
  fi
  kill $pid 2>/dev/null || true
  tail -n 20 $TMPDIR/daemon.log | cut -c1-300
  # With speech off the daemon must not try to download models.
  if grep -q 'model-downloader' $TMPDIR/daemon.log; then echo 'speech models downloaded with speech off' >&2; ok=0; fi
  [ $ok = 1 ]
  touch $out
''

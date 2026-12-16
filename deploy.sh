#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

PORT="${PORT:-3000}"
VNC_PORT="${VNC_PORT:-5900}"
DISPLAY_NUM="${DISPLAY_NUM:-1}"
GEOMETRY="${GEOMETRY:-1280x800x24}"
NOVNC_DIR="${NOVNC_DIR:-/usr/share/novnc}"
WEB_DIR="$PWD/.web"
ACTION="${1:-start}"

XVFB_PID=".xvfb.pid"
JWM_PID=".jwm.pid"
XVNC_PID=".x11vnc.pid"
WS_PID=".websockify.pid"

log() { printf '[deploy] %s\n' "$*"; }
warn() { printf '[deploy] 警告: %s\n' "$*" >&2; }
die() { printf '[deploy] 错误: %s\n' "$*" >&2; exit 1; }

pid_alive() {
  local file="$1" pid
  [ -f "$file" ] || return 1
  pid="$(cat "$file" 2>/dev/null || true)"
  [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

port_open() {
  (exec 3<>"/dev/tcp/127.0.0.1/$1") >/dev/null 2>&1
}

stop_one() {
  local name="$1" file="$2" expect="$3" pid
  [ -f "$file" ] || return 0
  pid="$(cat "$file" 2>/dev/null || true)"
  if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
    local cmdline
    cmdline="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
    if [[ -z "$cmdline" || "$cmdline" == *"$expect"* ]]; then
      kill "$pid" 2>/dev/null || true
      for _ in $(seq 1 25); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.2
      done
      if kill -0 "$pid" 2>/dev/null; then
        kill -9 "$pid" 2>/dev/null || true
      fi
      log "已停止 $name (PID $pid)"
    else
      warn "跳过 $name (PID $pid)：进程已不是 $expect"
    fi
  fi
  rm -f "$file"
}

stop_all() {
  stop_one "websockify" "$WS_PID" "websockify"
  stop_one "x11vnc" "$XVNC_PID" "x11vnc"
  stop_one "jwm" "$JWM_PID" "jwm"
  stop_one "Xvfb" "$XVFB_PID" "Xvfb"
}

any_running() {
  pid_alive "$WS_PID" || pid_alive "$XVNC_PID" || pid_alive "$JWM_PID" || pid_alive "$XVFB_PID"
}

print_urls() {
  echo
  echo "本地访问: http://localhost:${PORT}/"
  if [ -n "${X_IDE_SPACE_KEY:-}" ] && [ -n "${X_IDE_PREVIEW_DOMAIN:-}" ]; then
    echo "预览地址: https://webview.e2b.${X_IDE_PREVIEW_DOMAIN}/?x-cs-sandbox-id=${X_IDE_SPACE_KEY}&x-cs-sandbox-port=${PORT}"
  else
    echo "WorkBuddy 沙箱中若没有预览地址，请在「应用发布 / 端口转发」中发布 ${PORT} 端口（HTTP，需要支持 WebSocket）。"
  fi
  echo "停止服务: bash deploy.sh stop"
  echo "重启服务: bash deploy.sh restart"
}

install_deps() {
  local need=()
  command -v Xvfb >/dev/null 2>&1 || need+=(xvfb)
  command -v x11vnc >/dev/null 2>&1 || need+=(x11vnc)
  command -v websockify >/dev/null 2>&1 || need+=(websockify)
  command -v jwm >/dev/null 2>&1 || need+=(jwm)
  command -v xterm >/dev/null 2>&1 || need+=(xterm)
  command -v xauth >/dev/null 2>&1 || need+=(xauth)
  [ -f "$NOVNC_DIR/vnc.html" ] || need+=(novnc)
  [ -n "$(find /usr/share/fonts -iname 'DejaVuSans.ttf' -print -quit 2>/dev/null || true)" ] || need+=(fonts-dejavu-core)

  if [ "${#need[@]}" -eq 0 ]; then
    return 0
  fi

  local sudo_cmd=""
  if [ "$(id -u)" -ne 0 ]; then
    command -v sudo >/dev/null 2>&1 || die "缺少依赖 (${need[*]})，且当前不是 root、没有 sudo"
    sudo_cmd="sudo"
  fi
  log "安装缺失依赖: ${need[*]}"
  $sudo_cmd apt-get update -qq
  DEBIAN_FRONTEND=noninteractive $sudo_cmd apt-get install -y --no-install-recommends "${need[@]}"
  [ -f "$NOVNC_DIR/vnc.html" ] || die "安装完成但未找到 $NOVNC_DIR/vnc.html，可用 NOVNC_DIR=/path/to/novnc 指定"
}

prepare_web() {
  rm -rf "$WEB_DIR"
  mkdir -p "$WEB_DIR"
  cp -a "$NOVNC_DIR"/. "$WEB_DIR"/
  cat > "$WEB_DIR/index.html" <<'EOF'
<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>WorkBuddy Desktop</title>
  <style>
    html, body { margin: 0; height: 100%; background: #11151c; color: #d7dce5;
      font: 15px/1.6 system-ui, sans-serif; display: grid; place-items: center; }
    a { color: #7cb7ff; }
  </style>
</head>
<body>
  <p>正在打开远程桌面，若未自动跳转请 <a id="link" href="vnc.html">点这里</a>。</p>
  <script>
    // 保留平台预览链接上的 x-cs-sandbox-* 等参数
    var q = new URLSearchParams(location.search);
    q.set('autoconnect', 'true');
    q.set('resize', 'scale');
    q.set('reconnect', 'true');
    var target = 'vnc.html?' + q.toString();
    document.getElementById('link').href = target;
    location.replace(target);
  </script>
</body>
</html>
EOF
}

write_jwmrc() {
  cat > "$PWD/.jwmrc" <<'EOF'
<?xml version="1.0"?>
<JWM>
  <RootMenu onroot="123">
    <Program label="XTerm" icon="xterm">xterm</Program>
    <Separator/>
    <Restart label="Restart JWM"/>
    <Exit label="Exit JWM"/>
  </RootMenu>
  <Tray x="0" y="-1" height="28">
    <TrayButton label="Menu">root:1</TrayButton>
    <TaskList/>
    <Clock format="%H:%M"/>
  </Tray>
</JWM>
EOF
}

cleanup_display() {
  local lock="/tmp/.X${DISPLAY_NUM}-lock"
  local sock="/tmp/.X11-unix/X${DISPLAY_NUM}"
  if [ -e "$lock" ]; then
    local oldpid
    oldpid="$(cat "$lock" 2>/dev/null || true)"
    if [ -n "$oldpid" ] && kill -0 "$oldpid" 2>/dev/null; then
      die "显示号 :${DISPLAY_NUM} 已被进程 $oldpid 占用，可换个显示号: DISPLAY_NUM=2 bash deploy.sh"
    fi
    rm -f "$lock"
  fi
  [ -S "$sock" ] && rm -f "$sock"
}

start_all() {
  if any_running; then
    log "服务已在运行"
    print_urls
    return 0
  fi
  rm -f "$XVFB_PID" "$JWM_PID" "$XVNC_PID" "$WS_PID"

  install_deps
  prepare_web
  write_jwmrc
  cleanup_display

  if port_open "$PORT"; then
    die "端口 ${PORT} 已被占用，可用 PORT=3001 bash deploy.sh"
  fi
  if port_open "$VNC_PORT"; then
    die "VNC 端口 ${VNC_PORT} 已被占用，可用 VNC_PORT=5901 bash deploy.sh"
  fi

  log "启动 Xvfb :${DISPLAY_NUM} (${GEOMETRY})"
  nohup Xvfb ":${DISPLAY_NUM}" -screen 0 "$GEOMETRY" -nolisten tcp > .xvfb.log 2>&1 &
  echo $! > "$XVFB_PID"
  local ready=0
  for _ in $(seq 1 60); do
    if [ -S "/tmp/.X11-unix/X${DISPLAY_NUM}" ]; then ready=1; break; fi
    pid_alive "$XVFB_PID" || break
    sleep 0.1
  done
  if [ "$ready" -ne 1 ]; then
    tail -n 20 .xvfb.log >&2 || true
    stop_all
    die "Xvfb 启动失败"
  fi

  export DISPLAY=":${DISPLAY_NUM}"
  command -v xsetroot >/dev/null 2>&1 && xsetroot -solid '#1e2430' 2>/dev/null || true

  log "启动 jwm"
  nohup jwm -f "$PWD/.jwmrc" > .jwm.log 2>&1 &
  echo $! > "$JWM_PID"
  sleep 0.5
  if ! pid_alive "$JWM_PID"; then
    tail -n 20 .jwm.log >&2 || true
    stop_all
    die "jwm 启动失败"
  fi

  log "启动 x11vnc :${VNC_PORT} (仅监听 127.0.0.1)"
  local xvnc_args=(-display "$DISPLAY" -forever -shared -localhost -rfbport "$VNC_PORT")
  if [ -n "${VNC_PASSWORD:-}" ]; then
    printf '%s\n' "$VNC_PASSWORD" > .vncpass
    chmod 600 .vncpass
    xvnc_args+=(-passwdfile "$PWD/.vncpass")
  else
    xvnc_args+=(-nopw)
  fi
  nohup x11vnc "${xvnc_args[@]}" > .x11vnc.log 2>&1 &
  echo $! > "$XVNC_PID"
  ready=0
  for _ in $(seq 1 60); do
    port_open "$VNC_PORT" && { ready=1; break; }
    pid_alive "$XVNC_PID" || break
    sleep 0.1
  done
  if [ "$ready" -ne 1 ]; then
    tail -n 20 .x11vnc.log >&2 || true
    stop_all
    die "x11vnc 启动失败"
  fi

  log "启动 noVNC / websockify 0.0.0.0:${PORT}"
  nohup websockify --web "$WEB_DIR" "0.0.0.0:${PORT}" "127.0.0.1:${VNC_PORT}" > .websockify.log 2>&1 &
  echo $! > "$WS_PID"
  ready=0
  for _ in $(seq 1 60); do
    port_open "$PORT" && { ready=1; break; }
    pid_alive "$WS_PID" || break
    sleep 0.1
  done
  if [ "$ready" -ne 1 ]; then
    tail -n 20 .websockify.log >&2 || true
    stop_all
    die "websockify 启动失败"
  fi

  if [ -z "${VNC_PASSWORD:-}" ]; then
    warn "未设置 VNC 密码：能访问 ${PORT} 端口的人都能操作桌面（WorkBuddy 依赖分享链接 sharecode 保护，不要外传）。需要密码可用 VNC_PASSWORD=xxx bash deploy.sh restart"
  fi

  print_urls
}

show_status() {
  local name file
  for item in "Xvfb:$XVFB_PID" "jwm:$JWM_PID" "x11vnc:$XVNC_PID" "websockify:$WS_PID"; do
    name="${item%%:*}"
    file="${item#*:}"
    if pid_alive "$file"; then
      echo "$name: 运行中 (PID $(cat "$file"))"
    else
      echo "$name: 未运行"
    fi
  done
}

case "$ACTION" in
  start) start_all ;;
  stop) stop_all; log "已全部停止" ;;
  restart) stop_all; sleep 1; start_all ;;
  status) show_status ;;
  *) die "用法: bash deploy.sh [start|stop|restart|status]" ;;
esac

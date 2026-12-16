# AI 部署指南 — WorkBuddy-noVNC

在 WorkBuddy / CloudStudio 沙箱中按以下步骤执行。

## 1. 获取代码

```bash
cd /workspace
git clone https://github.com/Kano-u/workbuddy-novnc.git
cd workbuddy-novnc
```

已存在则 `git pull`。

## 2. 启动

```bash
bash deploy.sh
```

脚本会依次：

1. 检测并用 `apt-get` 安装缺失依赖：`xvfb x11vnc novnc websockify jwm xterm xauth fonts-dejavu-core`
2. 启动 `Xvfb :1`（默认 1280×800x24）
3. 启动窗口管理器 `jwm`
4. 启动 `x11vnc`（只监听 127.0.0.1:5900）
5. 启动 `websockify`，在 `0.0.0.0:3000` 同时提供 noVNC 页面和 WebSocket 转发

正常会看到：

```text
[deploy] 启动 Xvfb :1 (1280x800x24)
[deploy] 启动 jwm
[deploy] 启动 x11vnc :5900 (仅监听 127.0.0.1)
[deploy] 启动 noVNC / websockify 0.0.0.0:3000

本地访问: http://localhost:3000/
预览地址: https://webview.e2b.xxx/?x-cs-sandbox-id=xxx&x-cs-sandbox-port=3000
```

## 3. 获取访问地址

- 若输出「预览地址」，直接打开即可（根路径会自动跳转到 `vnc.html` 并尝试连接）。
- 若只输出 `http://localhost:3000/`，这是沙箱内部地址。请在 WorkBuddy 界面使用**应用发布 / 端口转发**：
  - 端口：`3000`
  - 类型：HTTP，**必须支持 WebSocket**
  - 如要求启动命令：`cd /workspace/workbuddy-novnc && bash deploy.sh`
  - 发布后会得到 `https://...app.workbuddy.host/?sharecode=...` 形式的链接

## 4. 验证

打开链接后应自动进入 noVNC 并显示桌面（深色背景 + 底部任务栏）。点击左下角 Menu → XTerm 可打开终端，输入：

```bash
whoami
pwd
```

能显示 shell 即正常。

## 5. 停止 / 重启

```bash
bash deploy.sh status
bash deploy.sh restart
bash deploy.sh stop
```

## 6. WorkBuddy 休眠注意事项

WorkBuddy 闲置约 10 分钟会自动休眠并清空进程，磁盘文件保留。重新打开后桌面会消失，重新执行：

```bash
cd /workspace/workbuddy-novnc && bash deploy.sh
```

即可在几秒内恢复。脚本会处理上次残留的 PID 文件和 X lock 文件。

## 7. 常见问题

### 发布后页面空白 / 一直 connecting

1. 打开浏览器开发者工具 → Network → WS，查看 WebSocket 是否返回 `101 Switching Protocols`；平台代理不支持 WebSocket 时无法使用 noVNC。
2. 查看日志：

```bash
tail -n 50 .websockify.log
tail -n 50 .x11vnc.log
```

### jwm 启动失败

查看 `.jwm.log`。可尝试更换窗口管理器（如 `fluxbox`）或调整 `.jwmrc`，并确保安装了 `xterm`。

### 端口被占用

换一个端口：

```bash
PORT=3001 bash deploy.sh
```

之后发布 `3001` 端口。

### 安全提醒

默认没有 VNC 密码，任何能访问 3000 端口的人都能操作桌面。WorkBuddy 依赖分享链接的 `sharecode` 做访问控制，不要把链接外传；普通环境建议：

```bash
VNC_PASSWORD=你的密码 bash deploy.sh restart
```

# WorkBuddy-noVNC

极简远程桌面：**Xvfb + jwm + x11vnc + noVNC**，不用 Docker，不用 systemd，常驻内存很小。

部署在 WorkBuddy 沙箱后，浏览器打开链接即可看到 1280×800 的 Linux 桌面，用来处理扫码、滑块验证码或操作需要图形界面的程序。

## 部署

在 WorkBuddy 里告诉 AI：

> 帮我部署 https://github.com/Kano-u/workbuddy-novnc，用里面的 DEPLOY.md 来部署。

或手动执行：

```bash
cd /workspace
git clone https://github.com/Kano-u/workbuddy-novnc.git
cd workbuddy-novnc
bash deploy.sh
```

首次运行会自动用 `apt` 安装 `xvfb x11vnc novnc websockify jwm xterm` 等轻量依赖。

部署后访问地址：

- WorkBuddy 沙箱：脚本会输出 `https://webview.e2b.${X_IDE_PREVIEW_DOMAIN}/?...` 预览地址
- 若没有预览地址：用 WorkBuddy 平台的「应用发布 / 端口转发」把 `3000` 端口发布成带 `sharecode` 的分享链接（需要支持 WebSocket）
- 本地：`http://localhost:3000/`

## 常用命令

```bash
bash deploy.sh              # 启动
bash deploy.sh status       # 查看各进程
bash deploy.sh restart      # 重启
bash deploy.sh stop         # 停止
```

## 自定义配置

| 环境变量 | 默认值 | 说明 |
|---|---|---|
| `PORT` | `3000` | noVNC/websockify 对外 HTTP 端口 |
| `VNC_PORT` | `5900` | x11vnc 本地端口（只监听 127.0.0.1） |
| `GEOMETRY` | `1280x800x24` | 桌面分辨率与色深 |
| `DISPLAY_NUM` | `1` | X 显示号 |
| `VNC_PASSWORD` | 空 | 设置后打开桌面需输入 VNC 密码 |
| `NOVNC_DIR` | `/usr/share/novnc` | noVNC 静态文件路径 |

示例：

```bash
GEOMETRY=1440x900x24 PORT=3001 bash deploy.sh
VNC_PASSWORD=xxxx bash deploy.sh restart
```

## 说明与限制

- **休眠恢复后要重新执行 `bash deploy.sh`**。WorkBuddy 闲置约 10 分钟会清空进程（磁盘文件保留），脚本可重复执行，重新拉起整套栈。
- **无认证警告**：默认不设密码，任何能打开 `3000` 端口的人都能操作桌面。WorkBuddy 分享链接由平台 `sharecode` 保护，不要随意公开转发；普通环境建议设置 `VNC_PASSWORD`。
- 需要安装的软件包：`xvfb x11vnc novnc websockify jwm xterm xauth fonts-dejavu-core`。
- 桌面内置一个 xterm 供验证；需要浏览器等应用自行 `apt install`（注意 8G 内存无 swap，别开太多重应用）。
- 如果发布后页面空白或 VNC 一直连接中，检查平台发布类型是否支持 WebSocket，并查看 `.websockify.log` / `.x11vnc.log`。

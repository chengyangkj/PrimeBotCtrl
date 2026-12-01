# PrimeBotCtrl

[English](README_EN.md) · [下载最新版](https://github.com/chengyangkj/PrimeBotCtrl/releases/latest)

PrimeBotCtrl 是一款面向 **Q1 和 T1** 的 ROS 2 机器人遥控 App。它通过 ROS Bridge 连接机器人，在同一个界面显示实时 3D 姿态、运行状态和遥控操作。**如果机器人还没有运行 ROS Bridge，可以直接在手机或桌面 App 内通过 SSH 安装并启动。**

## 主要功能

- **实时 3D 数字孪生**：自动识别 Q1 或 T1，也可以手动选机型。模型跟随关节和机身姿态，拖动旋转视角，双指或滚轮缩放。水面涟漪会随站立、躺地和移动而变化。
- **遥控与预设动作**：左摇杆移动，右摇杆转向。常用动作在右摇杆周围，点「＋」展开更多。3 秒内再次点击同一动作才会执行。红色阻尼按钮需要按住 1 秒。
- **状态与感知**：查看 BMS 电量、电压、电流和速度。机器人发布相应话题时，可查看障碍物点云和压缩相机图像。
- **主题**：点击右上角主题按钮，在跟随系统、暗色和亮色之间循环切换。偏好会保留到下次启动。

## 下载与连接

在 [GitHub Releases](https://github.com/chengyangkj/PrimeBotCtrl/releases) 选择对应平台。Android 下载 APK，Windows x64、Linux x64 和 macOS 下载压缩包并解压。Web 包解压后需要用 Web 服务器提供页面。

1. 让运行 App 的设备能够访问机器人。通常连接到同一局域网。
2. 打开 App，输入机器人的 IP 地址和 ROS Bridge WebSocket 端口。默认端口为 `9090`。
3. 点击「连接」。已有可用的 ROS Bridge 时会直接进入 3D 主屏幕。如果连接失败且需要部署 Bridge，按下面的步骤安装。

## 通过 SSH 自动安装 ROS Bridge

### 机器人端要求

- 机器人运行 Ubuntu 或 Debian，已有 ROS 2，且对应的安装位于 `/opt/ros/<发行版>` 下。
- 系统有 Python 3，正在运行 systemd。首次安装软件包时，机器人需要能够访问已配置的 ROS 2 APT 软件源。
- 机器人已启用 SSH，App 能访问其 SSH 端口（默认 `22`）。用于登录的账号需要有 sudo 权限，或使用 root 账号。

### 在 App 中操作

1. 输入机器人 IP 和 Bridge 端口，点击「连接」。连接失败后，手机或桌面 App 会提示配置 SSH。也可以提前在「设置 → SSH 配置」中保存凭据。
2. 填写 SSH 用户名和端口。密码登录时，登录密码也会用于 sudo。私钥登录可选择 OpenSSH 或 PEM 私钥文件，按需填写私钥口令和 sudo 密码。
3. 根据机器人环境修改高级设置。只有一个 ROS 2 发行版时可以留空让 App 识别。工作空间默认使用 `/robot/software/interface/setup.bash`，路径不同时填入实际的绝对路径，无需加载额外工作空间时可清空。ROS Domain ID 默认是 `0`，应与机器人的 ROS 2 节点一致。
4. 点击「一键安装并启动」。首次连接时核对机器人的 SSH 指纹，再确认继续。安装进度显示在弹窗中，失败时可以复制日志。
5. App 确认服务就绪后会尝试连接。如果弹窗提示已连接，关闭弹窗，再点击「连接」进入 3D 主屏幕。

安装器会检查目标端口，按需安装 `ros-<发行版>-rosbridge-suite`，并通过 `primebot-rosbridge.service` 启动服务和设置开机自启。端口上已有独立运行的 ROS Bridge 时会复用。端口被其他程序占用时会停止安装并提示。

Web 版需要先在机器人上启动 ROS Bridge。可以用手机或桌面 App 完成 SSH 安装，再回到浏览器连接。

## 常见问题

| 现象 | 可以先检查 |
| --- | --- |
| 连不上机器人 | 核对 IP、Bridge 端口和网络连通性。检查机器人防火墙是否允许来自客户端的连接。SSH 端口和 Bridge 端口是两项独立设置。 |
| SSH 登录或 sudo 失败 | 检查 SSH 账号、端口及认证方式。私钥口令用于解锁私钥，sudo 密码用于安装软件包和配置服务。 |
| 找不到 ROS 2 或安装失败 | 在安装日志里确认 ROS 2 发行版、APT 源、机器人联网情况以及工作空间路径。装有多个 ROS 2 版本时，在高级设置中明确指定发行版。 |
| Bridge 已连接，但没有关节、状态或相机数据 | 确认相关 ROS 2 节点已启动，Bridge 加载了正确的接口工作空间，并使用相同的 ROS Domain ID。再核对 App 设置中的话题名称。 |

如果安装器已创建服务，可以在机器人终端查看其状态和最近 50 行日志。

```sh
systemctl status primebot-rosbridge.service
journalctl -u primebot-rosbridge.service -n 50 --no-pager
```

## 从源码运行

项目的构建流程使用 Flutter 3.50.0。安装目标平台所需的 Flutter 工具链后，在项目目录执行以下命令。

```sh
flutter pub get
flutter run
```

Android 构建还需要 SDK CMake 3.31.4 和 NDK 28.2.13676358。更多细节见 [3D 显示与 Android 构建说明](doc/robot_3d.md)、[机器人姿态话题](doc/robot_pose_topics.md)和[动作接口](doc/mc_actions.md)。

## 来源与许可

PrimeBotCtrl 基于 [ROS Flutter GUI App](https://github.com/chengyangkj/ROS_Flutter_Gui_App) 改造，感谢[原项目贡献者](https://github.com/chengyangkj/ROS_Flutter_Gui_App/graphs/contributors)，包括 [ncnynl](https://github.com/ncnynl)。项目沿用 [CC BY-NC-SA 4.0 许可证](LICENSE)。

# PrimeBotCtrl

[English](README_EN.md) · [下载最新版](https://github.com/chengyangkj/PrimeBotCtrl/releases/latest)

PrimeBotCtrl 是一款面向 **Q1 和 T1** 的 ROS 2 机器人遥控 App。它通过 ROS Bridge 连接机器人，在同一个界面显示实时 3D 姿态、运行状态和遥控操作。**如果机器人还没有运行 ROS Bridge，可以直接在手机或桌面 App 内通过 SSH 安装并启动。**

## 主要功能

- **实时 3D 数字孪生**：自动识别 Q1 或 T1，配色按钮可编辑当前机器人的外观并保存偏好。模型跟随关节和机身姿态，进入时从机器人背后居中显示，之后可自由拖动旋转视角，双指或滚轮缩放。雪地与月球地面会随足部接触产生踩压变形。
- **遥控与预设动作**：左摇杆移动，右摇杆转向。常用动作在右摇杆周围，点「＋」展开更多。3 秒内再次点击同一动作才会执行。红色阻尼按钮需要按住 1 秒。
- **状态与感知**：查看 BMS 电量、电压、电流和速度。机器人发布相应话题时，可查看障碍物点云和压缩相机图像。
- **主题**：点击右上角主题按钮，在跟随系统、暗色和亮色之间循环切换。偏好会保留到下次启动。

## 下载与连接

在 [GitHub Releases](https://github.com/chengyangkj/PrimeBotCtrl/releases) 选择对应平台。Android 下载 APK，Windows x64、Linux x64 和 macOS 下载压缩包并解压。Web 包解压后需要用 Web 服务器提供页面。

1. 让运行 App 的设备能够访问机器人。通常连接到同一局域网。
2. 打开 App，输入机器人的 IP 地址和 ROS Bridge WebSocket 端口。默认端口为 `9090`。
3. 点击「连接」。已有可用的 ROS Bridge 时会直接进入 3D 主屏幕。如果连接失败且需要部署 Bridge，按下面的步骤安装。

## ROS Bridge 连接与安装

### 为什么需要 ROS Bridge

ROS Bridge 在机器人上提供 WebSocket 接口。PrimeBotCtrl 通过它读取 ROS 2 的关节、姿态和电池等数据，并发送遥控指令。App 默认连接机器人 IP 的 `9090` 端口。

### 在 App 内自动安装

点击「连接」时，App 会先尝试使用现有的 ROS Bridge。连接失败后，手机和桌面版会提示配置 SSH。填写有 sudo 权限的 SSH 账号，点击「一键安装并启动」，App 就会到机器人上检查端口、按需安装 ROS Bridge、启动服务并设置开机自启，然后再次尝试连接。端口上已有 ROS Bridge 时会复用，被其他程序占用时会在日志里提示。

自动安装适用于已安装 ROS 2、配置 ROS 2 软件源并启用 SSH 和 systemd 的 Ubuntu 或 Debian 机器人。Web 版可连接已运行的 ROS Bridge，可用手机或桌面版安装，也可手动安装。

启动脚本会以服务用户身份加载 `$HOME/.bashrc`，再加载所选 ROS 2 和接口工作空间。厂商通过 `.bashrc` 设置的 DDS 等环境会随每次服务启动重新加载，安装器不手动指定 DDS 配置文件路径。

### 在机器人上手动安装

在**机器人终端**执行下面的命令。示例使用 ROS 2 Humble，其他版本请把 `humble` 换成实际的发行版。

```bash
sudo apt update
sudo apt install ros-humble-rosbridge-suite
source /opt/ros/humble/setup.bash
# 如需加载机器人自定义接口，取消下一行的注释并核对路径
# source /robot/software/interface/setup.bash
ros2 launch rosbridge_server rosbridge_websocket_launch.xml port:=9090 address:=0.0.0.0
```

如果机器人用了自定义的 `ROS_DOMAIN_ID`，请在启动前把它设成与机器人节点相同的值。保持终端运行，然后在 App 中输入机器人 IP 和端口 `9090`，点击「连接」。这种手动启动方式在退出终端后需要重新启动，开机自启可使用 App 的安装方式。

## 常见问题

| 现象 | 可以先检查 |
| --- | --- |
| 连不上机器人 | 核对 IP、Bridge 端口和网络连通性。检查机器人防火墙是否允许来自客户端的连接。SSH 端口和 Bridge 端口是两项独立设置。 |
| SSH 登录或 sudo 失败 | 检查 SSH 账号、端口及认证方式。私钥口令用于解锁私钥，sudo 密码用于安装软件包和配置服务。 |
| 找不到 ROS 2 或安装失败 | 在安装日志里确认 ROS 2 发行版、APT 源、机器人联网情况以及工作空间路径。装有多个 ROS 2 版本时，在高级设置中明确指定发行版。 |
| Bridge 已连接，但没有关节、状态或相机数据 | 确认相关 ROS 2 节点已启动，Bridge 加载了正确的接口工作空间，并使用相同的 ROS Domain ID。再核对 App 设置中的话题名称。 |
| 3D 模型只有上半身在动 | 如果机器人只发布 `/upper_body_joint_states`，需要在小脑板上启用 HAL 的 ROS 2 话题后端。[配置步骤](doc/robot_3d.md#启用-hal-关节反馈) |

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

## 致谢与免责声明

感谢启元（QyroTech）公开 Q1 SDK 和相关资料。PrimeBotCtrl 的机器人通信、状态读取和控制功能均基于启元官方 SDK 提供的接口进行二次开发。[启元官方 Q1 SDK](https://github.com/QyroTech/qyro-q1-sdk/tree/main)

PrimeBotCtrl 是独立维护的第三方开源项目，与启元没有官方隶属、合作或背书关系。软件按现状提供，兼容性会随机器人型号、固件版本和配置而变化。请遵循厂商的操作规范，在受控环境中验证连接与动作后再投入使用。在适用法律允许的范围内，项目维护者不承担因使用本软件或修改机器人配置而产生的损失或损害。

应用框架沿用 [ROS Flutter GUI App](https://github.com/chengyangkj/ROS_Flutter_Gui_App)，感谢[上游贡献者](https://github.com/chengyangkj/ROS_Flutter_Gui_App/graphs/contributors)。项目采用 [CC BY-NC-SA 4.0 许可证](LICENSE)。

# PrimeBotCtrl

[简体中文](README.md) · [Latest release](https://github.com/chengyangkj/PrimeBotCtrl/releases/latest)

PrimeBotCtrl is a ROS 2 controller for **Q1 and T1** robots. It combines a live 3D view, robot telemetry, and remote controls. If the robot is not already running ROS Bridge, **the mobile and desktop apps can install and start it over SSH**.

## Features

- **Live 3D view.** The app selects the Q1 or T1 model automatically. A dedicated color button edits the current robot and saves appearance preferences. The model follows joint and body telemetry, with fixed follow and free camera modes. Drag to orbit and pinch or scroll to zoom. Snow and lunar ground deform under the robot's feet.
- **Remote control.** Use the left joystick to move and the right joystick to turn. Select “+” beside the right joystick to see more actions. Tap the same action again within three seconds to confirm. Hold the red damping button for one second to activate it.
- **Telemetry and perception.** View battery level, voltage, current, and velocity. Obstacle point clouds and compressed camera images depend on the topics available on the robot.
- **Appearance.** The theme button cycles through system, dark, and light modes. The app remembers the selection.

## Download and connect

Choose your platform on [GitHub Releases](https://github.com/chengyangkj/PrimeBotCtrl/releases). Install the APK on Android or extract the Windows x64, Linux x64, or macOS archive. Serve the extracted Web bundle with a web server.

1. Make sure the device running the app can reach the robot, usually over the same local network.
2. Enter the robot's IP address and ROS Bridge WebSocket port, which defaults to `9090`.
3. Select **Connect**. If ROS Bridge is reachable, the app opens the 3D view. If the connection fails and the robot needs ROS Bridge, follow the steps below.

## Connect with ROS Bridge

### Why ROS Bridge is needed

ROS Bridge runs on the robot and provides a WebSocket endpoint. PrimeBotCtrl uses it to read ROS 2 data such as joint positions, body pose, and battery status, and to send control commands. The app connects to the robot's IP address on port `9090` by default.

### Install automatically in the app

When you select **Connect**, the app tries to use the existing ROS Bridge. If the connection fails, the mobile and desktop apps offer SSH setup. Enter an SSH account with sudo access and select **Install and start**. The app checks the port, installs ROS Bridge if needed, starts the service, enables it at boot, and retries the connection. It reuses a bridge already listening on that port and reports a conflict if another program is using it.

Automatic installation requires an Ubuntu or Debian robot with ROS 2, the ROS 2 package repositories configured, and SSH and systemd running. The Web app connects to an existing bridge. Set it up from the mobile or desktop app, or install it manually.

### Install manually on the robot

Run these commands in a **terminal on the robot**. This example uses ROS 2 Humble. Replace `humble` with your robot's ROS 2 distribution if it differs.

```bash
sudo apt update
sudo apt install ros-humble-rosbridge-suite
source /opt/ros/humble/setup.bash
# To load custom robot interfaces, uncomment the next line and check the path.
# source /robot/software/interface/setup.bash
ros2 launch rosbridge_server rosbridge_websocket_launch.xml port:=9090 address:=0.0.0.0
```

If the robot uses a custom `ROS_DOMAIN_ID`, match the robot nodes' value before launching. Keep the terminal running, then enter the robot's IP address and port `9090` in the app and select **Connect**. This starts ROS Bridge in the foreground. Use the app installer if you want it to start at boot.

### DDS configuration on QyroTech robots

ROS Bridge needs the same vendor environment as the robot terminal. The SSH installer's launcher sources `$HOME/.bashrc` as the service user, then loads the selected ROS 2 and interface workspace. It reloads this environment on every service start without hardcoding a DDS profile path.

On the inspected QyroTech robot, the startup chain is `~/.bashrc` → `/robot/etc/basic_env` → `/robot/software/entry/cfg/env.sh` → `basic_env.sh` and `env.d/*.sh`. The vendor scripts choose a DDS profile based on operating mode and user identity. A regular user in standard mode uses `/robot/software/entry/cfg/standard/ros_dds_configuration.xml`.

Before launching ROS Bridge or a ROS 2 node manually, run the following in a Bash terminal **on the robot**:

```bash
source ~/.bashrc
source /opt/ros/humble/setup.bash
source /robot/software/interface/setup.bash
printenv FASTRTPS_DEFAULT_PROFILES_FILE
ros2 topic list --no-daemon
```

Programs started from that terminal inherit these variables. Run the manual `ros2 launch` command above from the same terminal. Rerun the updated installer to update launchers created by older versions. systemd does not automatically load `.bashrc`, and typical `.bashrc` files return early in non-interactive shells; the launcher uses interactive Bash to source it before starting Bridge. The app's ROS Domain ID setting must still match the robot nodes. The app connects over WebSocket using the robot's IP address and port.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The app cannot connect | Check the robot's IP address, WebSocket port, and firewall. SSH and ROS Bridge use separate ports. |
| SSH or sudo fails | Check the username, port, and authentication settings. The key passphrase unlocks the key. The sudo password authorizes package and service changes. |
| ROS 2 is not found or installation fails | Check the app's install log, the ROS distribution, the APT repositories, the robot's network access, and the workspace path. Select the distribution explicitly if several are installed. |
| Connected but no joint, status, or camera data appears | Check that the ROS 2 nodes publish the expected topics. Confirm that ROS Bridge loads the correct interface workspace and uses the same ROS Domain ID. |
| Only the upper body moves in the 3D view | If the robot publishes only `/upper_body_joint_states`, enable the HAL ROS 2 topic backend on the robot's low level controller. [Configuration steps](doc/robot_3d.md#启用-hal-关节反馈) |

If the installer created the service, run these commands on the robot to see its status and recent logs.

```sh
systemctl status primebot-rosbridge.service
journalctl -u primebot-rosbridge.service -n 50 --no-pager
```

## Run from source

The build workflow uses Flutter 3.50.0. Set up the Flutter toolchain for your target platform, then run the following from the project directory.

```sh
flutter pub get
flutter run
```

Android builds also require SDK CMake 3.31.4 and NDK 28.2.13676358. See [3D rendering and Android build setup](doc/robot_3d.md), [robot pose topics](doc/robot_pose_topics.md), and [motion actions](doc/mc_actions.md).

## Acknowledgments and disclaimer

Thanks to QyroTech for publishing the Q1 SDK and its documentation. PrimeBotCtrl's robot communication, telemetry, and control features build on the interfaces provided by the official SDK. [Official QyroTech Q1 SDK](https://github.com/QyroTech/qyro-q1-sdk/tree/main)

PrimeBotCtrl is an independently maintained third-party open source project without official affiliation, partnership, or endorsement from QyroTech. It is provided as is. Compatibility can vary with the robot model, firmware, and configuration. Follow the manufacturer's operating instructions and verify connectivity and motion in a controlled environment before use. To the extent permitted by applicable law, the maintainers are not liable for loss or damage arising from use of the software or changes to the robot configuration.

PrimeBotCtrl is adapted from [ROS Flutter GUI App](https://github.com/chengyangkj/ROS_Flutter_Gui_App). Thanks to the [upstream contributors](https://github.com/chengyangkj/ROS_Flutter_Gui_App/graphs/contributors), including [ncnynl](https://github.com/ncnynl). The project retains the [CC BY-NC-SA 4.0 license](LICENSE).

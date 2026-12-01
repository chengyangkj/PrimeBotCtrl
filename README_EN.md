# PrimeBotCtrl

[简体中文](README.md) · [Latest release](https://github.com/chengyangkj/PrimeBotCtrl/releases/latest)

PrimeBotCtrl is a ROS 2 controller for **Q1 and T1** robots. It combines a live 3D view, robot telemetry, and remote controls. If the robot is not already running ROS Bridge, **the mobile and desktop apps can install and start it over SSH**.

## Features

- **Live 3D view.** The app selects the Q1 or T1 model automatically, with a manual override. The model follows joint and body telemetry. Drag to orbit and pinch or scroll to zoom. Water ripples change with movement and estimated contact with the ground.
- **Remote control.** Use the left joystick to move and the right joystick to turn. Select “+” beside the right joystick to see more actions. Tap the same action again within three seconds to confirm. Hold the red damping button for one second to activate it.
- **Telemetry and perception.** View battery level, voltage, current, and velocity. Obstacle point clouds and compressed camera images depend on the topics available on the robot.
- **Appearance.** The theme button cycles through system, dark, and light modes. The app remembers the selection.

## Download and connect

Choose your platform on [GitHub Releases](https://github.com/chengyangkj/PrimeBotCtrl/releases). Install the APK on Android or extract the Windows x64, Linux x64, or macOS archive. Serve the extracted Web bundle with a web server.

1. Make sure the device running the app can reach the robot, usually over the same local network.
2. Enter the robot's IP address and ROS Bridge WebSocket port, which defaults to `9090`.
3. Select **Connect**. If ROS Bridge is reachable, the app opens the 3D view. If the connection fails and the robot needs ROS Bridge, follow the steps below.

## Install ROS Bridge automatically over SSH

The robot needs Ubuntu or Debian, ROS 2 installed under `/opt/ros/<distribution>`, Python 3, and a running systemd instance. Installing the package requires access to the configured ROS 2 APT repositories. SSH must be reachable from the app (default port `22`), and the login account needs sudo access or must be root.

1. On mobile or desktop, select **Connect**. If the connection fails, the app opens the SSH setup prompt. You can also save credentials in **Settings → SSH Settings** ahead of time.
2. Enter the SSH username and port. Password authentication uses the login password for sudo as well. For key authentication, select an OpenSSH or PEM private key and supply the key passphrase and sudo password as needed.
3. In the advanced settings, leave the ROS 2 distribution blank for automatic detection if only one is installed. The workspace defaults to `/robot/software/interface/setup.bash`. Enter the actual absolute path, or clear it if no workspace is needed. Set the ROS Domain ID to match the robot's ROS 2 nodes. The default is `0`.
4. Select the install and start action. Verify the robot's SSH fingerprint on the first connection. The app displays the installation log and lets you copy it.
5. The app checks whether it can connect after the service starts. Once it reports a successful connection, close the log and select **Connect** to open the 3D view.

The installer checks the port, installs `ros-<distribution>-rosbridge-suite` if needed, and starts and enables `primebot-rosbridge.service`. If an existing ROS Bridge is already listening on the selected port, it can be reused. Installation stops if another program is using that port.

To use the Web app, start ROS Bridge on the robot first. You can install it from the mobile or desktop app and then connect from the browser.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The app cannot connect | Check the robot's IP address, WebSocket port, and firewall. SSH and ROS Bridge use separate ports. |
| SSH or sudo fails | Check the username, port, and authentication settings. The key passphrase unlocks the key. The sudo password authorizes package and service changes. |
| ROS 2 is not found or installation fails | Check the app's install log, the ROS distribution, the APT repositories, the robot's network access, and the workspace path. Select the distribution explicitly if several are installed. |
| Connected but no joint, status, or camera data appears | Check that the ROS 2 nodes publish the expected topics. Confirm that ROS Bridge loads the correct interface workspace and uses the same ROS Domain ID. |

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

## Attribution and license

PrimeBotCtrl is adapted from [ROS Flutter GUI App](https://github.com/chengyangkj/ROS_Flutter_Gui_App). Thanks to the [upstream contributors](https://github.com/chengyangkj/ROS_Flutter_Gui_App/graphs/contributors), including [ncnynl](https://github.com/ncnynl). The project retains the [CC BY-NC-SA 4.0 license](LICENSE).

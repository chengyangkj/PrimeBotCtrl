# 主屏幕 3D 机器人

模型来自用户提供的 `/Users/chengyangkj/Downloads/qyro-q1-urdf-main/` 和 `/Users/chengyangkj/Downloads/qyro-t1-urdf-main/`。分别使用 `urdf/q1_v3.urdf` 和 `urdf/T1-V2.urdf`，保留原始 URDF 的关节名称、父子关系、原点、轴向、材质和网格缩放；外观 STL 经 `tool/import_robot_models.py` 转换为高精度三角网格。该离线转换工具使用 numpy、fast-simplification 和 scipy，App 运行不依赖这些工具或外部网站。

默认 `--quality high`：一般部件目标 8000 个三角面，头部、躯干、骨盆目标 24000 个三角面；保留边界，低于目标的部件保留原精度，只剔除退化面。当前 Q1 共 215850 面（几何与平滑法线约 17.29 MiB），T1 共 164070 面（约 13.14 MiB）。`model_source.json` 记录来源、原始文件 SHA-256 和各网格转换前后面数。工具也支持 ZIP 来源，`--quality original` 可保留全部非退化三角面，`--quality mobile` 为低精度配置。当前 App 使用 high 资源，避免在实时姿态渲染时处理全部 50 万/89 万原始面。

重新生成：`python tool/import_robot_models.py --q1 /Users/chengyangkj/Downloads/qyro-q1-urdf-main --t1 /Users/chengyangkj/Downloads/qyro-t1-urdf-main`。

- `assets/robots/q1/robot.urdf`：Q1 V3，22 个活动关节。
- `assets/robots/t1/robot.urdf`：T1 V2，14 个活动关节，包含后轮关节。
- `meshes.json`：原始 STL 名称与二进制渲染资源的对应表。

App 通过 `GetRobotInfo.series` 自动选择模型，Q1 对应 Q1，T1/QD1 对应 T1；服务暂不可用时可用动作提供机型回退。机型始终自动识别，不提供手动切换，也不再读取旧的机型选择偏好。右上角独立的配色按钮只编辑当前识别到的模型，配色偏好仍按模型保存。

## 实时关节

关节姿态订阅 `/aima/hal/joint/state`（`aimdk_msgs/msg/JointStateArray`）和 `/upper_body_joint_states`（`sensor_msgs/msg/JointState`）。HAL 有有效反馈时，整套关节姿态只使用 HAL 数据。HAL 没有数据，或超过 2 秒没有更新时，使用仍在更新的上半身数据。上半身话题没有提供的关节使用模型默认角度。两路都停止更新时，保留最后的姿态。

前向运动学使用 `parent × origin(RzRyRx) × jointMotion`，支持旋转、移动、固定和 mimic 关节。关节按名称匹配，位置以弧度读取。

话题订阅、关节名称、运动学和显示均有本地测试。

### 启用 HAL 关节反馈

如果没有 `/aima/hal/joint/state` 反馈，通过 SSH 登录机器人的**小脑板**，先查看硬件版本：

```sh
cat /robot/data/info/hardware_version
```

例如输出为 `v2d0` 时，编辑对应的 Q1 配置文件：

```sh
vi /robot/software/device_manager/bin/cfg/q1_v2d0_config.yaml
```

其他硬件版本应使用其对应的配置文件。找到 `topic_name: /aima/hal/joint/state`，将该话题的后端配置改为：

```yaml
- topic_name: /aima/hal/joint/state
  enable_backends:
    - iceoryx
    - ros2
```

保存后重启机器人，使配置生效。使用如下指令在终端运行，查看是否正常:

```sh
ros2 topic echo /aima/hal/joint/state --once
```

> **TIPS：** 以上配置步骤仅供参考，实际配置文件和效果请以机器人硬件版本、固件及现场验证结果为准。


## Android 原生构建依赖

`flutter_angle 0.4.2` 固定要求 Android SDK CMake **3.31.4** 和 NDK **28.2.13676358**。已有 CMake 3.22.1 不满足要求；不要仅修改 App 的 CMake 版本或直接修改 pub 缓存，因为插件的 Gradle 和 CMakeLists 都要求 3.31.4。

在 Android Studio 的 SDK Manager → SDK Tools → Show Package Details 中安装上述 CMake/NDK 版本，或者运行 `sdkmanager "cmake;3.31.4" "ndk;28.2.13676358"`。若命令行找不到 Java，可使用 Android Studio 自带 JBR 作为 JAVA_HOME。Android 和自动发布工作流已添加对应依赖安装步骤。2026-11-29 补齐本机 CMake 3.31.4 后，Android arm64 Debug APK 构建通过，并确认 APK 包含 ANGLE 的 EGL/GLES/JNI 原生库。

### VS Code 的 Android 调试

在 VS Code 中选择 Android 设备和 `PrimeBotCtrl (Android debug)`，按 F5 通过 Flutter 插件编译、安装并调试应用，支持断点和热重载，无需额外准备脚本。若安装日志出现 `adb: device ... not found`，需要先排查 USB 连接中断。

## 障碍物点云

固定／自由视角切换会保存为用户偏好，下次进入 App 自动恢复，首次使用默认固定。固定模式仍允许手动拖动，开始遥控时平滑回到机器人背后；配色编辑期间暂时使用自由视角，关闭后恢复所选模式，不改写保存的偏好。

主屏幕默认叠加 `/filtered_2d_point_cloud` 的 PointCloud2，设置可修改话题，右上角原点云按钮已改为固定／自由视角切换。解析 XYZ 浮点坐标、字节序和行间补齐，最多采样 2000 点，显示机器人周围 8 米内的数据。通过 `/tf`、`/tf_static` 或 URDF 链把源坐标变换到模型根坐标系；缺少坐标对应关系时不绘制。点云与动态变换超过 2 秒过期；主屏幕不可见或进入后台停止点云订阅。此处 TF 只用于点云叠加，没有恢复地图显示或导航。

2026-11-19 检查时 `/filtered_2d_point_cloud` 有障碍物感知节点发布者，但订阅期间未收到样本；压缩相机话题也未发现。点云的实机画面尚未验证，相机按用户选择保持默认收起。

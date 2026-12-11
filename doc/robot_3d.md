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

点击连接后，App 会先显示 ROS Bridge 与 HAL 关节反馈的检查结果。输入的 IP 就是小脑板地址。Bridge 无法连接时，可配置 SSH 检测软件包是否安装；确认缺少时点击安装按钮启动现有自动安装流程。已安装但不可连接时可选择启动或修复。

检测使用独立路由页面，不弹出检测对话框。正常项目只显示“正常”，有问题时在对应行右侧显示“开启”，详细结果通过信息图标查看。没有底部操作按钮；全部正常或跳过 HAL 后自动进入控制界面。

全部检查通过后会保存当前 IP 与端口，下次连接同一地址时直接进入，不再重复检测。HAL 反馈可点击“跳过 HAL 检测”，跳过也记为检查通过并保存，但不代表已收到 HAL 数据。连接按钮右侧的“手动检测”始终可以重新检查和进入配置流程；手动检测、地址或端口改变、已保存连接失败时重新检测。配置修改后仍需重启并重新检测，也可再次选择跳过。

HAL 检测要求收到有效的 `/aima/hal/joint/state` 数据；仅上半身数据或空消息不算通过。5 秒内没有反馈时可点击“一键配置 HAL”：App 通过 SSH 读取 `/robot/data/info/series` 与 `/robot/data/info/hardware_version`，展示当前机型与硬件版本后，扫描 `cfg` 目录内全部 Q1/T1 配置，忽略硬件小版本。每个文件独立展示 diff，一次确认后批量处理。

配置前显示检测到的机型、硬件版本、文件路径及 Git 风格 diff（行号、红色删除行、绿色新增行），确认后才补齐 `iceoryx` / `ros2` 后端，只替换 `/aima/hal/joint/state` 内的后端占位符，保留其他话题的占位符、配置和已有明确后端。原文件会备份；series、硬件版本或文件内容发生变化时停止修改，要求重新检测。批量文件列表或任一文件内容变化时，要求重新检查全部 diff。完成后需要用户手动重启机器人，App 不自动重启。后端已经启用但仍没有数据时不会重复改写配置，应检查 ROS 域、DDS 或重启情况。Web 版只能检查 ROS 反馈，SSH 配置需使用手机或桌面 App。

### 备份与一键回滚

连接页的“HAL 配置与回滚”入口可独立于 ROS Bridge 使用。批量修改前，在同一 `cfg` 目录建立 `<配置文件名>.primebot-hal-<批次>.bak` 备份，并写入 `.primebot-hal-<批次>.json` 修改清单，记录文件、备份、前后校验值及应用/回滚状态。只备份实际发生变化的文件，其他话题的占位符不变。

“一键回滚”自动发现最近可回滚的修改批次，逐文件展示恢复 diff，确认后恢复清单中的文件。后续手动编辑、备份缺失或内容变化会停止回滚，避免覆盖新改动。旧版 `.primebot-<时间>.bak` 备份也会自动发现并校验。批量写入失败时尝试恢复已写入的文件，保留清单供后续恢复。修改或回滚后均需手动重启机器人。

也可通过 SSH 登录机器人的**小脑板**，手动查看机型和硬件版本：

```sh
cat /robot/data/info/series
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

进入控制视图时，相机从机器人背后居中显示。之后用户可自由拖动、调整俯仰与缩放，机器人转向和遥控操作不会自动改变视角，配色编辑也使用同一相机。

主屏幕默认叠加 `/filtered_2d_point_cloud` 的 PointCloud2，设置可修改话题，右上角保留配色编辑与主题切换按钮。解析 XYZ 浮点坐标、字节序和行间补齐，最多采样 2000 点，显示机器人周围 8 米内的数据。通过 `/tf`、`/tf_static` 或 URDF 链把源坐标变换到模型根坐标系；缺少坐标对应关系时不绘制。点云与动态变换超过 2 秒过期；主屏幕不可见或进入后台停止点云订阅。此处 TF 只用于点云叠加，没有恢复地图显示或导航。

2026-11-19 检查时 `/filtered_2d_point_cloud` 有障碍物感知节点发布者，但订阅期间未收到样本；压缩相机话题也未发现。点云的实机画面尚未验证，相机按用户选择保持默认收起。

## 基础动作

出招表与快捷技能只展示机器人实际发布的基础动作。Q1 保留站起、站立、走跑、躺姿、收纳、倒地恢复与紧急停止；T1 保留四足／二足站立、行走、趴下、坐下、倒地恢复，以及常规“四足切双足”和“二足切四足”。花式切换、空翻、跳舞、模仿及高级控制动作不展示。旧快捷技能偏好中已移除的动作自动由基础动作补位。

## 充电特效

真实电池状态显示充电时，Q1 的长方体磁吸接头吸附到背部带点状触点的充电面，T1 接在机身侧面；电线从接头底部自然下垂，呈柔和 S 形，落地端逐渐淡出。绿色流光沿线传向机器人，到达接头时，机身已覆盖的绿色光层轻闪，并向上泛起光波。

覆盖光按当前姿态最低点到最高点的高度和电量百分比计算，不按表面积；趴下后重新计算较低的整体高度，50% 仍覆盖当前高度的一半。覆盖层透明，原有模型配色与用户偏好不变。满电时覆盖全身；BMS 充满后电流归零可保持满电光层，放电、断开连接或数据过期后淡出。缺少电量百分比时只显示充电线，不猜测覆盖比例。减少动态效果时静态显示。

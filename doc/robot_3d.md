# 主屏幕 3D 机器人

模型来自用户提供的 `/Users/chengyangkj/Downloads/qyro-q1-urdf-main/` 和 `/Users/chengyangkj/Downloads/qyro-t1-urdf-main/`。分别使用 `urdf/q1_v3.urdf` 和 `urdf/T1-V2.urdf`，保留原始 URDF 的关节名称、父子关系、原点、轴向、材质和网格缩放；外观 STL 经 `tool/import_robot_models.py` 转换为高精度三角网格。该离线转换工具使用 numpy、fast-simplification 和 scipy，App 运行不依赖这些工具或外部网站。

默认 `--quality high`：一般部件目标 8000 个三角面，头部、躯干、骨盆目标 24000 个三角面；保留边界，低于目标的部件保留原精度，只剔除退化面。当前 Q1 共 215850 面（几何与平滑法线约 17.29 MiB），T1 共 164070 面（约 13.14 MiB）。`model_source.json` 记录来源、原始文件 SHA-256 和各网格转换前后面数。工具也支持 ZIP 来源，`--quality original` 可保留全部非退化三角面，`--quality mobile` 为低精度配置。当前 App 使用 high 资源，避免在实时姿态渲染时处理全部 50 万/89 万原始面。

重新生成：`python tool/import_robot_models.py --q1 /Users/chengyangkj/Downloads/qyro-q1-urdf-main --t1 /Users/chengyangkj/Downloads/qyro-t1-urdf-main`。

- `assets/robots/q1/robot.urdf`：Q1 V3，22 个活动关节。
- `assets/robots/t1/robot.urdf`：T1 V2，14 个活动关节，包含后轮关节。
- `meshes.json`：原始 STL 名称与二进制渲染资源的对应表。

App 通过 `GetRobotInfo.series` 自动选择模型，Q1 对应 Q1，T1/QD1 对应 T1；服务暂不可用时可用动作提供机型回退，用户也可手动选择。选择全局保存。

## 实时关节

上半身订阅 `/upper_body_joint_states`（`sensor_msgs/msg/JointState`），下半身订阅 `/aima/hal/joint/state`（`aimdk_msgs/msg/JointStateArray`）。按关节名称合并两路实际弧度值；同名关节以仍有效的上半身话题反馈为优先。不订阅 `/joint_states`，不主动调用关节 Get 服务。关节名称统一大小写和下划线，不按数组索引猜测关节；未收到的关节保留原姿态。

前向运动学使用 `parent × origin(RzRyRx) × jointMotion`，支持旋转、移动、固定和 mimic 关节。来自不同接口的反馈按每个关节合并，话题反馈优先，2 秒后过期。画面显示收到的活动关节数量；过期姿态冻结，不伪装成最新数据。

话题订阅、关节名称、运动学和显示均有本地测试。

## 地面与贴地显示

3D 视图改用 `three_js 0.3.0`（原生端 ANGLE / Web 端 WebGL2）。高清几何与法线初始化时上传 GPU，URDF link 对应场景 Group，visual 原点和网格缩放保留为局部矩阵；反馈到来时只更新 link 矩阵，不再逐帧在 Dart 中投影、排序三角面。点云复用固定容量的动态顶点缓冲。视角拖动和缩放直接更新相机，关节反馈不触发整个 Flutter 页面重建。

展示台已替换为 Z=0 的连续水面。模型和相机保持在显示中心，水面纹理按机身速度与 yaw 积分滚动，旧涟漪保留在水面坐标中，因此前进时水面与旧涟漪向后移动，后退则相反。优先使用 `/odom` 的 twist 反馈；反馈超过 2 秒无更新时，使用最近发出的摇杆输入作纯视觉模拟（0.7 倍缩放，不视作实测 m/s）。遥控输入超过 300 ms 未更新或断连后停止视觉行走。

根据各 visual 变换后的凸包顶点，估算接近水面的接触区域。站立时生成脚部大小的椭圆涟漪；躯干接地或判定躺地时合并为较大的身体接触区域，产生更大的涟漪。不是力传感器或接触反馈。最多保留 16 个涟漪，逐渐扩散消失。水面有细小反光与波点，远处保持青蓝色，与天空形成清晰地平线，没有网格线。

天空使用渐变天幕和五层噪声生成云朵轮廓与明暗，缓慢漂移，随手动视角变化。默认暗色；右上角主题按钮按“自动（跟随系统）→暗色→亮色”循环，偏好写入 `themeMode` 并在下次启动恢复。整个 Material 界面、控制器和 3D 天空水面跟随主题切换，不重建模型或重置视角。主界面移除相机、退出按钮以及左上角的模型状态文字。

静止时涟漪中心固定，从接触范围向四周扩散。平面速度不超过 0.025 时忽略微小速度波动，不累计水面位移；背景反光仅原地明暗变化，避免静止时出现定向漂移的观感。

涟漪用柔和波包表现交替的峰谷，波包随扩散变宽并衰减；叠加水面斜率改变反光和明暗，替代发光圆环。仍是单平面着色效果，不进行流体模拟。

遵循系统减少动画设置；页面离开、进入后台停止渲染。渲染分辨率采用设备像素密度（上限 2.5），启用原生抗锯齿。网格附带离线生成的逐顶点法线，按角度加权平滑曲面，保留超过 45° 的机械棱边，不增加三角面数量。拖动采用原始指针监听，避免与 three_js 内部缩放手势竞争；支持触摸/鼠标旋转、双指缩放、滚轮和触控板。

机身 roll/pitch/yaw 接自 `/aima/mc/common/state.posture`；首次 yaw 作为显示零点，模型随相对转角转身，相机保留手动视角。跨越 ±180° 使用最短角差，反馈断流冻结朝向，恢复时沿用 App 首次有效 yaw 的零点。`abs(pitch)>60°` 连续 500 ms 标记躺地，回到 45°以下连续 500 ms 退出，与腿是否弯曲无关。Q1 抵消腰关节到 torso 的已有旋转，避免重复叠加。反馈超过 2 秒未更新显示“姿态 —”并冻结最后机身倾角。每次姿态变化时，根据整体旋转、前向运动学、visual 原点和网格缩放计算实际外观最低点，将模型整体平移到地面；站立时脚部贴地，蹲下时身体随脚部收起而降低，趴下时由身体等最低部位接地。`contact_points.json` 是各显示网格的凸包顶点；线性变换的极值必在凸包上，因此接地/边界计算保留原有精度，同时避免扫描全部高清三角面。视角中心保持初始站姿高度，点云应用相同显示平移。此处接地高度是外观几何估算，不是实机底座高度或接触传感器测量。

Web 的 `gles_bindings.js` 随项目打包，不依赖运行时 CDN。macOS/iOS 使用 flutter_angle 的 CocoaPods 依赖；Android/Windows/Linux 使用该插件的对应平台实现。该版本上游 README 提示 Linux 在 Flutter >=3.27 有兼容性限制，Linux 实机须单独验证。

验证包括凸包与完整网格随机姿态极值对照、GPU 几何复用、关节与点云位置、站立/趴下、主界面交互；2026-11-29 Web 预览实际显示 Q1/T1 高清模型与地面光效，macOS Debug 构建通过。`tool/urdf_preview.dart` 为不连接机器人的独立预览入口，可用于实机性能检查。

## Android 原生构建依赖

`flutter_angle 0.4.2` 固定要求 Android SDK CMake **3.31.4** 和 NDK **28.2.13676358**。已有 CMake 3.22.1 不满足要求；不要仅修改 App 的 CMake 版本或直接修改 pub 缓存，因为插件的 Gradle 和 CMakeLists 都要求 3.31.4。

在 Android Studio 的 SDK Manager → SDK Tools → Show Package Details 中安装上述 CMake/NDK 版本，或者运行 `sdkmanager "cmake;3.31.4" "ndk;28.2.13676358"`。若命令行找不到 Java，可使用 Android Studio 自带 JBR 作为 JAVA_HOME。Android 和自动发布工作流已添加对应依赖安装步骤。2026-11-29 补齐本机 CMake 3.31.4 后，Android arm64 Debug APK 构建通过，并确认 APK 包含 ANGLE 的 EGL/GLES/JNI 原生库。

## 障碍物点云

主屏幕默认叠加 `/filtered_2d_point_cloud` 的 PointCloud2，右上角点云按钮可隐藏，设置可修改话题。解析 XYZ 浮点坐标、字节序和行间补齐，最多采样 2000 点，显示机器人周围 8 米内的数据。通过 `/tf`、`/tf_static` 或 URDF 链把源坐标变换到模型根坐标系；缺少坐标对应关系时不绘制。点云与动态变换超过 2 秒过期；主屏幕不可见或进入后台停止点云订阅。此处 TF 只用于点云叠加，没有恢复地图显示或导航。

2026-11-19 检查时 `/filtered_2d_point_cloud` 有障碍物感知节点发布者，但订阅期间未收到样本；压缩相机话题也未发现。点云的实机画面尚未验证，相机按用户选择保持默认收起。

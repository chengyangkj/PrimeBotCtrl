满足条件后，发布速度 Topic 就会响应，不需要每条速度再调用 Service。 但速度 Topic 不负责切换走跑模式，也不保证抢到控制权。

下面是按本地 MC 源码整理的模拟 App 接口，机上当前配置还需核对。

1. 切换走跑模式：Service
服务：/aimdk_5Fmsgs/srv/SetMcAction
类型：aimdk_msgs/srv/SetMcAction
请求示例：
ros2 service call /aimdk_5Fmsgs/srv/SetMcAction \
  aimdk_msgs/srv/SetMcAction \
  "{source: 'app_proxy', command: {action: {value: 1002}, action_desc: 'BIPED_WALK_RUN'}}"
机器人需要通过动作切换、姿态和保护检查。服务返回成功后，还要通过状态 Topic 确认切换已完成：
ros2 topic echo /aima/mc/common/state \
  --qos-reliability best_effort --field action_info
2. 连续速度控制：Topic
话题：/aima/mc/locomotion/velocity
类型：aimdk_msgs/msg/McLocomotionVelocity
模拟 App 的消息内容：
source: app_proxy
forward_velocity: 0.1
lateral_velocity: 0.0
angular_velocity: 0.0
pitch_velocity: 0.0
level: 0.0
字段	app_proxy 下的含义
forward_velocity	前后摇杆量，正数前进、负数后退
lateral_velocity	侧移摇杆量
angular_velocity	转向摇杆量
pitch_velocity、`level`	初次模拟保持为零


app_proxy 使用归一化摇杆量，通常取 [-1,1]，经过速度上限、增益和死区处理。0.1 表示摇杆量，不是 0.1 m/s。

下面的命令会发送前进指令：
ros2 topic pub -r 20 /aima/mc/locomotion/velocity \
  aimdk_msgs/msg/McLocomotionVelocity \
  "{source: 'app_proxy', forward_velocity: 0.1, lateral_velocity: 0.0, angular_velocity: 0.0, pitch_velocity: 0.0, level: 0.0}"
松开摇杆时，用同一个 source 连续发送全零：
ros2 topic pub -r 20 /aima/mc/locomotion/velocity \
  aimdk_msgs/msg/McLocomotionVelocity \
  "{source: 'app_proxy', forward_velocity: 0.0, lateral_velocity: 0.0, angular_velocity: 0.0, pitch_velocity: 0.0, level: 0.0}"
3. 响应条件
条件	实际要求
ROS2 通信可达	网络、DDS 配置和消息类型匹配，MC 订阅能发现你的发布者
订阅启用	本地 Q1 配置已启用该 Topic，后端为 ros2
当前模式支持移动	已进入走跑模式；站立和模式切换期间忽略速度
来源有效	source 已注册且启用；本地默认包含 app_proxy
仲裁通过	本地 app_proxy 优先级为 90；内部 coreon_fusion 更高
没有牵手指令覆盖	有效牵手引导会覆盖外部速度
指令持续更新	建议 20 Hz；本地速度指令超过 200 ms 未更新会被清零


这里有两个不同的时间：200 ms 是速度失效时间；配置里的 1000 ms 是输入来源仲裁超时，不能把它当成停车时间。

MC 的这条接收路径没有蓝牙认证或 App 登录检查，也没有直接检查 Standard/Develop；开发模式可能影响接口可达性和程序启动配置。实际流程就是：
确认 ROS2 连通
 → 切换并确认走跑模式
 → 以 app_proxy 持续发布速度
 → 松开时发布零速度

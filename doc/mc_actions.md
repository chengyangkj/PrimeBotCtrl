# Q 系列出招表

机器人：172.31.13.79。以下为 2026-11-18 从机器人实际查询的可用动作，App 打开出招表时会重新查询，并提供刷新按钮。

- `/aimdk_5Fmsgs/srv/GetMcAvailableActions`：读取可用动作及其命令描述。
- `/aimdk_5Fmsgs/srv/GetMcAction`：读取当前动作和切换状态。
- `/aimdk_5Fmsgs/srv/SetMcAction`：发送指定动作，类型为 `aimdk_msgs/srv/SetMcAction`。

发送参数包括 `header.stamp`、`source: app_proxy`，以及 `command.action.value` 和机器人返回的 `command.action_desc`。任务已接收不表示动作已执行完成；请求反馈使用 Toast，当前动作通过选中圆环显示。

## 自动识别机器人

App 直接通过 ROS bridge 调用 `GetRobotInfo`，读取 `series` 字段，无需 SSH；当前机器人返回 Q1。`/aima/robot/basic_info` topic 只有机器人名称、蓝牙名称和热点名称，不能可靠地识别机型。

出招表结合机型信息和 `GetMcAvailableActions` 返回的命令，自动采用 Q 系列、四足或两足动作名称及常用列表，只展示机器人返回的动作。若机型服务暂不可用，则根据可用动作推断动作类型。

顶部实际速度使用 `/odom` 的 `twist.twist.linear.x` 和 `twist.twist.angular.z`，角速度显示为度/秒；无反馈或反馈过期时显示“—”。左下角阻尼按钮调用 `SetMcAction`，编号为 2，命令为 `DAMPING_DEFAULT`。

## 常用动作

| 动作 | 编号 | 命令 |
| --- | ---: | --- |
| 越障 | 1012 | `BIPED_BLIND_TERRAIN` |
| 离座 | 1017 | `BIPED_LEAVE_SEAT` |
| 跑步 | 1015 | `BIPED_RUN` |
| 站立 | 201 | `BIPED_STAND_DEFAULT` |
| 入座 | 1016 | `BIPED_TAKE_SEAT` |
| 走跑 | 1002 | `BIPED_WALK_RUN` |
| 阻尼模式 | 2 | `DAMPING_DEFAULT` |
| 躺姿 | 1008 | `LYING_DEFAULT` |
| 模仿动作 | 1003 | `MIMIC` |
| 站起 | 1007 | `STAND_UP` |
| 收纳 | 1001 | `STORE_DEFAULT` |

## 其他可用动作

| 动作 | 编号 | 命令 |
| --- | ---: | --- |
| 上肢控制 | 1014 | `BIPED_CUSTOM_UPPER` |
| 上肢录制 | 302 | `BIPED_RECORD_UPPER` |
| 倒地站起 | 200 | `BIPED_RECOVERY` |
| 全身控制 | 1005 | `BIPED_WHOLE_BODY_CTRL` |
| 俯卧 | 1009 | `LIE_FACE_DOWN` |
| 仰躺 | 1010 | `LIE_FACE_UP` |
| 灵创模仿 | 1004 | `MIMIC_LINKCRAFT` |
| 开源模仿 | 1006 | `MIMIC_OPENSOURCE` |
| 开源模仿 V2 | 1019 | `MIMIC_OPENSOURCE_V2` |
| 模仿 V2 | 1018 | `MIMIC_V2` |
| 被动模式 | 1 | `PASSIVE_DEFAULT` |

机器人返回 26 条命令，其中 4 条编号为 0 的诊断或测试命令不加入出招表。轻柔步态（1011）和坐下（1013）虽然在接口枚举中存在，但本次机器人没有返回，因此当前不展示。

## 游戏遥控布局

主界面默认显示左侧移动摇杆、右侧转向摇杆，五个圆形常用动作围绕右侧摇杆的上方和左侧。
Q 系列优先显示走跑、站起、仰躺、收纳、站立；其他机型按实际可用命令选择对应动作。模仿类动作在常用区和全部列表中均隐藏。
点击右下角的小 `+` 按钮打开全部动作弹窗，可刷新并发送其他可用动作。打开弹窗会归零遥控。

## 遥控协议（在 des.md 基础上按最新要求调整）

- 推动摇杆直接发送速度，不查询或调用模式服务，不等待 MC 动作状态；模式仅由用户显式点击动作按钮选择。机器人是否响应由当前模式和 MC 自身仲裁、保护条件决定。
- 以 20 Hz 发布 `aimdk_msgs/msg/McLocomotionVelocity` 到 `/aima/mc/locomotion/velocity`。三个速度字段是带 0.08 死区的 [-1,1] 摇杆量，`source: app_proxy`，`pitch_velocity` 和 `level` 为 0，不按 m/s 换算，不逐条调用服务。
- 松开时立即发送零，再以 20 Hz 连续发送五次零。切后台、离开页面、打开弹窗、执行其他动作、手柄断开时均停止；重连不会重放旧摇杆量。执行其他动作后须归零再操作。
- 实体手柄按设置中的轴映射控制，A 为走跑、B 为阻尼、X 为站立/站起、Y 为越障；按钮仅在按下边沿执行。

2026-11-19 只读核对机上 `/robot/software/mc/bin/cfg/mc_Q1.yaml`：速度 topic 已启用且使用 ROS2 后端，`app_proxy` 优先级 90、来源仲裁超时 1000 ms。MC 速度消息的 200 ms 失效时间与该仲裁超时不同。

遥控连接异常、动作服务反馈和读取失败均用短暂 Toast 显示，不在游戏界面保留提示文本。
常用、全部动作及实体手柄均需在 3 秒内再次点击同一动作才发送请求。首次操作使用 Toast 提醒再次确认，阻尼动作提醒可能摔倒。左下红色阻尼按钮改为长按 1 秒执行，背景从左向右填满，提前松手、移出按钮、切换页面或切后台均取消，没有第二个确认弹窗。

主屏幕改为 Q1/T1 URDF 3D 显示，旧地图、导航、重定位、激光和二维 TF 代码已删除；相机与退出入口保留。

长按右下角任意技能按钮可选择其他可用动作替换。选择时不发送动作请求；若目标动作已在另一技能位置显示，则交换两者。技能位置按机型保存，重新打开后恢复，不可用动作自动回退到默认技能；模仿类动作仍不显示。

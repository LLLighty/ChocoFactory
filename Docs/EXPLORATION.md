# 横版探索系统

已接入主场景底部的 240 像素高区域，原农田、生产和销售区整体上移。使用 Godot 打开项目后按 F6 运行 Scene/main_scene.tscn 或 F5 运行项目。

## 操作和测试

- 点击探索地面获取操作焦点；A / D 左右移动，F 与附近物体互动。
- 点击地面走到指定位置；点击物体自动走近后互动。A / D 可取消自动行走。
- 测试路牌显示测试文本，关闭按钮或 Esc 退出。
- 测试门消耗库存中的 1 个醇黑巧克力（dark_chocolate），确认后进入可可花园；返回门免费。
- 原生产系统制作出的巧克力可直接使用；已放入销售柜台的货品不属于背包库存。
- 库存不足时不能提交；取消不扣费；已开启的门不重复收费，状态可保存并在重启后恢复。

## 在 Inspector 中配置

配置文件目录：Script/Data/Exploration。

物体资源使用 ExplorationObjectData：

| 字段 | 用途 |
| --- | --- |
| object_id | 全项目唯一且稳定的物体 ID，不能留空 |
| display_name / display_text | 名称和互动文本，长文本可滚动 |
| icon | Texture2D 图标，可替换测试图标 |
| kind | TEXT 文本、SWITCH 开关、DOOR 区域门 |
| 场景节点 Position | 在地图编辑器中拖动物体，运行时沿用实际位置 |
| required_chocolate | 拖入现有 ChocolateProductData 资源；留空表示免费 |
| required_amount | 交付数量，必须大于零 |
| unlock_flag | 自定义开关状态 ID；留空使用 exploration/物体ID |
| prerequisite_flag | 需要先开启的开关 ID；留空表示无前置条件 |
| target_area_id | DOOR 指向的区域 ID |

例如增加巧克力开关：新建 SWITCH 物体，配置 required_chocolate、数量和 unlock_flag = garden_switch；把另一扇门的 prerequisite_flag 设为 garden_switch。将物体场景拖到地图的 Objects 节点下面。

区域资源使用 ExplorationAreaData：设置 area_id、display_name、background_color、map_width（地图世界宽度，默认 2400）和 map_scene（对应地图的 tscn）。出生位置通过地图内的 Spawn 标记设置。将新区域拖到 Scene/Exploration/exploration_panel.tscn 根节点的 areas 数组，然后配置门的 target_area_id。

示例文件：test_sign.tres、test_door.tres、return_door.tres、garden_sign.tres、courtyard.tres、garden.tres。

## 状态与范围

这是可扩展的探索原型，当前采用水平卷轴移动，不包含跳跃。探索者使用独立场景 Scene/Exploration/explorer.tscn，其中 Camera2D 始终跟随探索者，在地图边缘和切换区域时也保持居中。探索地图在独立 SubViewport 中渲染，上方挂机区域不受镜头影响。交付直接调用 GameState.try_remove_item；开关状态存放在 GameState.unlock_flags。现在已接入三个磁盘存档栏，保存后可从主菜单恢复库存、开关、区域及探索者位置。

## 验证

运行 tests/exploration_integration.tscn 验证移动、互动、交付、往返区域、重复收费防护和开关。原 sales_integration.tscn 和 worker_integration.tscn 用于检查原有系统。员工测试使用区域相对坐标，适应新布局。

## 独立场景与编辑流程

所有场景位于 Scene/Exploration：

| 场景 | 用途 |
| --- | --- |
| explorer.tscn | 探索者外观与 Camera2D |
| exploration_map.tscn | 地图基础场景，包含 Ground、Spawn、Objects、Explorer |
| Maps/courtyard.tscn | 工厂步道，包含测试路牌和机关门实例 |
| Maps/garden.tscn | 可可花园，包含返回门和石碑实例 |
| exploration_interactable.tscn | 通用互动物体基础场景 |
| Objects/test_sign.tscn | 测试路牌 |
| Objects/test_door.tscn | 交付巧克力的机关门 |
| Objects/return_door.tscn | 免费返回门 |
| Objects/garden_sign.tscn | 花园石碑 |
| exploration_panel.tscn | 接入主界面的探索系统入口 |

1. 打开 Maps/courtyard.tscn，展开 Objects，拖动物体实例即可调整位置。不要移动地图根节点；可在 Objects 下添加分组节点。
2. 双击物体场景可编辑外观。选中物体根节点并展开 Data，可配置 ID、显示文本、icon、类型及交付条件；文本与图标在编辑器中预览。
3. 复制物体制作不同道具时，将 Data 设为“唯一化 / Make Unique”，然后设置新的唯一 object_id，避免多个实例共享同一配置和解锁状态。
4. 新地图可从 exploration_map.tscn 创建继承场景，在 Objects 下实例化道具；Spawn 控制探索者出生位置，Ground 控制地面外观。
5. 新建 ExplorationAreaData 资源，将 map_scene 指向新地图，并加入探索入口场景的 areas 数组；门的 target_area_id 使用该资源的 area_id。

.tscn 负责地图组成、外观和位置，.tres 保留可复用的文字、库存要求和区域元数据。运行完整交互请使用 F5，或运行 exploration_panel.tscn；单独地图场景用于布局编辑。
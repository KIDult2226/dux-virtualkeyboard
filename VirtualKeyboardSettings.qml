import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import qs.Modules.Plugins
import qs.Modules.Settings.Widgets
import "wayland-ime-apps.js" as WaylandImeApps

PluginSettings {
    id: root

    pluginId: "virtualKeyboard"

    property string waylandAppSearchQuery: ""
    property var waylandImeAutoShowApps: WaylandImeApps.defaultAppIds()

    readonly property var waylandImeAppRows: WaylandImeApps.rows(
        DesktopEntries.applications?.values ?? [], waylandImeAutoShowApps, waylandAppSearchQuery)

    Component.onCompleted: root.loadWaylandImeAutoShowApps()

    Connections {
        target: root

        function onPluginServiceChanged() {
            root.loadWaylandImeAutoShowApps();
        }
    }

    Connections {
        target: root.pluginService
        enabled: root.pluginService !== null

        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === root.pluginId)
                root.loadWaylandImeAutoShowApps();
        }
    }

    function loadWaylandImeAutoShowApps() {
        const saved = root.loadValue("waylandImeAutoShowApps", WaylandImeApps.defaultAppIds());
        root.waylandImeAutoShowApps = WaylandImeApps.normalizeAppIds(saved);
    }

    function setWaylandImeAutoShowApp(appId, enabled) {
        const next = WaylandImeApps.toggle(root.waylandImeAutoShowApps, appId, enabled);
        root.waylandImeAutoShowApps = next;
        root.saveValue("waylandImeAutoShowApps", next);
    }

    StyledText {
        width: parent.width
        text: "用 `dms ipc call virtualKeyboard toggle` 打开或收起键盘（可绑定到 compositor 快捷键），也可以把顶栏胶囊加到 DankBar 上。按键通过 shell 的 Wayland 虚拟键盘注入；只有在不支持该能力的旧 shell 上才会回退到 ydotool。"
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    ToggleSetting {
        settingKey: "pinnedOnStartup"
        label: "默认悬浮"
        description: "手动打开时使用可移动的悬浮位置；关闭则默认固定在屏幕底部。固定和悬浮都只覆盖窗口，不预留底部区域、不缩小应用。"
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "dedicatedOnAutoShow"
        label: "自动弹出时使用底部专属区域（调整窗口大小）"
        description: "默认只覆盖窗口，不预留底部空间；输入框与键盘真实交叠时只临时上下抬起当前窗口，不缩小窗口，键盘自身位置和分离间距始终不变。仅开启此项时，自动弹出才会在底部预留专属区域并调整/缩小当前窗口，保持旧停靠行为；工具栏切换固定/悬浮或移动键盘会立即撤回本次预留。"
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "imeSwitchWithShift"
        label: "用 Shift 切换中英文"
        description: "点候选栏的输入法按钮时发送一次独立的 Shift，适用于微信输入法等。键盘上的 Shift 仍用于大写。"
        defaultValue: false
    }

    SelectionSetting {
        settingKey: "layoutMode"
        label: "键盘布局"
        description: "全键盘是经典 QWERTY；分离键盘把字母区拆成左右两个拇指键区，中间留白，适合平板双手输入。"
        defaultValue: "full"
        options: [
            {
                "value": "full",
                "label": "全键盘"
            },
            {
                "value": "split",
                "label": "分离键盘"
            }
        ]
    }

    StyledText {
        width: parent.width
        text: "点键盘工具栏的调整按钮，选择任一侧。拖中心移动键调整间距，拖边框同步缩放，拖顶部抓柄整体移动。点完成保存，横竖屏分别记忆。"
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    SliderSetting {
        settingKey: "longPressMs"
        label: "长按选符号"
        description: "长按字母或数字后滑动选择，松手输入，滑出气泡和按键取消。"
        defaultValue: 350
        minimum: 200
        maximum: 500
        unit: " ms"
    }

    ToggleSetting {
        settingKey: "autoShowNoKeyboard"
        label: "无实体键盘时允许自动弹出"
        description: "仅在应用请求时（例如 Fcitx5 的 ShowVirtualKeyboard）且当前没有实体键盘、此开关开启时才自动打开。启动时不会自动弹出；接入实体键盘后自动请求被忽略；断开键盘只解除拦截，不会立即弹出。手动打开（托盘 / 药丸 / IPC）始终可用，接入键盘也不会关闭手动打开的键盘。实体键盘通过 /proc/bus/input/devices 结合 udev 热插拔识别，不轮询。"
        defaultValue: true
    }

    SettingsCard {
        width: parent.width
        title: "原生 Wayland 应用自动唤起白名单"
        settingKey: "waylandImeAutoShowApps"
        iconName: "apps"

        SettingsNoteRow {
            width: parent.width
            paintBackground: false
            text: "仅控制 Fcitx5 原生 Wayland 焦点回退：当应用没有向 niri 提供可用光标位置时，白名单内的应用仍可自动弹出键盘。其他应用继续使用 niri 的文本输入激活判断；XWayland / WPS 路径不受此白名单影响。默认启用 PiliPlus。"
        }

        DTextField {
            id: waylandAppSearchField

            width: parent.width
            outlined: true
            labelText: "搜索应用名称或 App ID"
            text: root.waylandAppSearchQuery
            onTextEdited: root.waylandAppSearchQuery = waylandAppSearchField.text
        }

        SettingsRow {
            visible: root.waylandImeAppRows.length === 0
            title: "没有匹配的应用"
            subtitle: "请尝试其他名称或 App ID"
            resetKeys: []
        }

        Repeater {
            model: root.waylandImeAppRows

            delegate: SettingsRow {
                id: waylandAppRow

                required property var modelData

                title: modelData.name
                singleLineTitle: true
                subtitle: modelData.id
                clickable: true
                resetKeys: []
                onClicked: root.setWaylandImeAutoShowApp(waylandAppRow.modelData.id, !waylandAppRow.modelData.enabled)

                leading: Item {
                    width: 28
                    height: 28

                    IconImage {
                        id: waylandAppIcon

                        anchors.fill: parent
                        implicitSize: 28
                        source: waylandAppRow.modelData.icon ? Paths.resolveIconPath(waylandAppRow.modelData.icon) : ""
                        asynchronous: true
                        visible: waylandAppRow.modelData.icon !== "" && status === Image.Ready
                    }

                    DIcon {
                        anchors.centerIn: parent
                        visible: !waylandAppIcon.visible
                        name: "apps"
                        size: 20
                        color: Theme.onSurfaceVariant
                    }
                }

                DToggle {
                    anchors.verticalCenter: parent.verticalCenter
                    hideText: true
                    text: waylandAppRow.modelData.name
                    checked: waylandAppRow.modelData.enabled
                    onToggled: checked => root.setWaylandImeAutoShowApp(waylandAppRow.modelData.id, checked)
                }
            }
        }
    }

    ToggleSetting {
        settingKey: "animations"
        label: "按键与开关动画"
        description: "开启后按键有即时按压回弹与变色，键盘显隐、布局/分离切换有真实的中间帧过渡；关闭或 DMS 全局“减少动态效果”开启时立即完成（减弱动画）。"
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "haptics"
        label: "触感反馈"
        description: "按下按键时触发平板线性马达。没有马达的硬件上会静默跳过，不会报错。"
        defaultValue: true
    }

    SliderSetting {
        settingKey: "hapticsStrength"
        label: "触感强度"
        description: "通过 sysfs 暴露振动器的设备，用这个百分比调整脉冲时长"
        defaultValue: 50
        minimum: 1
        maximum: 100
        unit: "%"
    }
}

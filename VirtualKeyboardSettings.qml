import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

PluginSettings {
    pluginId: "virtualKeyboard"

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
        description: "打开时使用可移动的悬浮窗口，而不是停靠在屏幕底部"
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "dockOnAutoShow"
        label: "自动弹出时停靠底部"
        description: "为输入框留出空间。手动打开仍按原来的悬浮或停靠设置显示。"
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

    SliderSetting {
        settingKey: "gapPercent"
        label: "分离键盘中间留白"
        description: "左右两个键区之间的间距，占键盘宽度的百分比"
        defaultValue: 8
        minimum: 2
        maximum: 20
        unit: "%"
    }

    SliderSetting {
        settingKey: "splitOffsetPercent"
        label: "分离键盘中缝位置"
        description: "把中缝向左或向右移动：负值给左拇指更多宽度，正值给右拇指更多宽度；两侧宽度始终加起来等于整个键盘宽度。也可以直接点键盘上的“调整键盘布局”按钮，用可视化手柄拖动。"
        defaultValue: 0
        minimum: -15
        maximum: 15
        unit: "%"
    }

    SliderSetting {
        settingKey: "keyWidthPercent"
        label: "按键宽度（全键盘 / 数字符号页）"
        description: "单个按键的宽度百分比（100% = 45px）。只影响全键盘和数字/符号页；分离键盘的按键会自动铺满各自的键区。"
        defaultValue: 100
        minimum: 75
        maximum: 120
        unit: "%"
    }

    SliderSetting {
        settingKey: "keyHeightPercent"
        label: "按键高度"
        description: "所有按键的高度百分比（100% = 45px），让整个键盘变矮或变高，全键盘与分离键盘都生效。"
        defaultValue: 100
        minimum: 70
        maximum: 150
        unit: "%"
    }

    ToggleSetting {
        settingKey: "autoShowNoKeyboard"
        label: "无实体键盘时允许自动弹出"
        description: "仅在应用请求时（例如 Fcitx5 的 ShowVirtualKeyboard）且当前没有实体键盘、此开关开启时才自动打开。启动时不会自动弹出；接入实体键盘后自动请求被忽略；断开键盘只解除拦截，不会立即弹出。手动打开（托盘 / 药丸 / IPC）始终可用，接入键盘也不会关闭手动打开的键盘。实体键盘通过 /proc/bus/input/devices 结合 udev 热插拔识别，不轮询。"
        defaultValue: true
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

import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

PluginSettings {
    pluginId: "virtualKeyboard"

    StyledText {
        width: parent.width
        text: "Toggle the keyboard with `dms ipc call virtualKeyboard toggle` (bindable to a compositor keybind), or add the optional bar pill to DankBar. Keys are injected through the shell's Wayland virtual keyboard; ydotool is only used on shells without that capability."
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    ToggleSetting {
        settingKey: "pinnedOnStartup"
        label: "Float by default"
        description: "Open the keyboard as a movable floating window rather than docked at the bottom of the screen"
        defaultValue: false
    }

    SelectionSetting {
        settingKey: "layoutMode"
        label: "Layout"
        description: "Full is the classic QWERTY table. Split splits the letters into two thumb clusters with a gap between them, for two-handed use on a tablet."
        defaultValue: "full"
        options: [
            {
                "value": "full",
                "label": "Full QWERTY"
            },
            {
                "value": "split",
                "label": "Split (tablet)"
            }
        ]
    }

    SliderSetting {
        settingKey: "gapPercent"
        label: "Split centre gap"
        description: "Width of the gap between the two thumb clusters, as a percentage of the keyboard width"
        defaultValue: 8
        minimum: 2
        maximum: 20
        unit: "%"
    }

    SliderSetting {
        settingKey: "splitOffsetPercent"
        label: "Split centre position"
        description: "Move the gap between the thumb clusters left or right: -15% gives the left thumb more keys, +15% gives the right thumb more. The two halves still add up to the full keyboard width."
        defaultValue: 0
        minimum: -15
        maximum: 15
        unit: "%"
    }

    SliderSetting {
        settingKey: "keyHeightPercent"
        label: "Key height"
        description: "Height of every key as a percentage of the 45px default. Applies to full and split layouts alike and makes the whole board shorter or taller."
        defaultValue: 100
        minimum: 70
        maximum: 150
        unit: "%"
    }

    ToggleSetting {
        settingKey: "haptics"
        label: "Haptic feedback"
        description: "Pulse the tablet's vibrator on key press. Does nothing on hardware without a motor; no errors are reported."
        defaultValue: true
    }

    SliderSetting {
        settingKey: "hapticsStrength"
        label: "Haptic strength"
        description: "Pulse length for devices that expose a vibrator through sysfs"
        defaultValue: 50
        minimum: 1
        maximum: 100
        unit: "%"
    }
}

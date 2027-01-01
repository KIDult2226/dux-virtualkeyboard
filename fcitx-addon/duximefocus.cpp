#include <memory>
#include <string>
#include <unordered_set>
#include <vector>

#include <fcitx-utils/dbus/bus.h>
#include <fcitx-utils/handlertable.h>
#include <fcitx/addonfactory.h>
#include <fcitx/addoninstance.h>
#include <fcitx/addonmanager.h>
#include <fcitx/event.h>
#include <fcitx/inputcontext.h>
#include <fcitx/instance.h>
#include <fcitx-module/dbus/dbus_public.h>

namespace fcitx {

// Watches every Fcitx5 input context (including XIM and the Fcitx4/D-Bus
// compatibility frontend used by XWayland applications such as WPS) and
// broadcasts focus transitions on the session bus. The virtual-keyboard
// plugin consumes this as an auto-show trigger for clients that never speak
// Wayland text-input-v3.
class DuxImeFocus final : public AddonInstance {
public:
    explicit DuxImeFocus(Instance *instance);

    ~DuxImeFocus() override { watchers_.clear(); }

private:
    FCITX_ADDON_DEPENDENCY_LOADER(dbus, instance_->addonManager());

    static bool ignoredContext(InputContext *ic) {
        if (!ic) {
            return true;
        }
        const auto frontend = ic->frontendName();
        // Forward native Wayland contexts too. The virtual-keyboard plugin
        // applies its persisted app_id allowlist before accepting this fallback;
        // keeping policy there lets users opt in without rebuilding Fcitx.
        if (frontend == "wayland_v2") {
            return false;
        }
        // Quickshell/DMS helper processes (calendar, files, shell) inherit
        // QT_IM_MODULE=fcitx and keep a nameless dbus context focused forever.
        // It is not an application text focus; treating it as one leaves the
        // touch-retap watcher armed, so every tap opens the virtual keyboard.
        if (frontend == "dbus") {
            const auto &program = ic->program();
            if (program.empty() || program == ".") {
                return true;
            }
        }
        return false;
    }

    void handleFocusIn(InputContext *ic) {
        if (ignoredContext(ic)) {
            return;
        }
        if (!focused_.insert(ic).second) {
            // Some X11 toolkits re-send focus-in when the user taps the same
            // input field again without a focus-out in between.
            emitRetapped(ic);
            return;
        }
        emitFocus(true, ic);
    }

    void handleFocusOut(InputContext *ic) {
        if (!ic || focused_.erase(ic) == 0) {
            return;
        }
        if (focused_.empty()) {
            emitFocus(false, ic);
        }
    }

    void handleCursorRectChanged(InputContext *ic) {
        if (ic && focused_.contains(ic)) {
            // A tap in an already focused text field moves the caret or
            // selection and makes the client update its cursor rectangle.
            emitRetapped(ic);
        }
    }

    void emitFocus(bool active, InputContext *ic) {
        if (!bus_) {
            return;
        }
        const std::string frontend = ic ? std::string(ic->frontendName()) : "";
        const std::string program = ic ? ic->program() : "";
        auto msg = bus_->createSignal("/org/dux/ImeFocus",
                                      "org.dux.ImeFocus1", "FocusChanged");
        msg << active << frontend << program;
        msg.send();
        bus_->flush();
    }

    void emitRetapped(InputContext *ic) {
        if (!bus_) {
            return;
        }
        const std::string frontend = ic ? std::string(ic->frontendName()) : "";
        const std::string program = ic ? ic->program() : "";
        auto msg = bus_->createSignal("/org/dux/ImeFocus",
                                      "org.dux.ImeFocus1", "Retapped");
        msg << frontend << program;
        msg.send();
        bus_->flush();
    }

    Instance *instance_;
    dbus::Bus *bus_ = nullptr;
    std::vector<std::unique_ptr<HandlerTableEntry<EventHandler>>> watchers_;
    std::unordered_set<const InputContext *> focused_;
};

DuxImeFocus::DuxImeFocus(Instance *instance) : instance_(instance) {
    bus_ = dbus()->call<IDBusModule::bus>();
    if (!bus_) {
        return;
    }
    watchers_.emplace_back(instance_->watchEvent(
        EventType::InputContextFocusIn, EventWatcherPhase::Default,
        [this](Event &event) {
            const auto &icEvent = static_cast<InputContextEvent &>(event);
            handleFocusIn(icEvent.inputContext());
        }));
    watchers_.emplace_back(instance_->watchEvent(
        EventType::InputContextFocusOut, EventWatcherPhase::Default,
        [this](Event &event) {
            const auto &icEvent = static_cast<InputContextEvent &>(event);
            handleFocusOut(icEvent.inputContext());
        }));
    watchers_.emplace_back(instance_->watchEvent(
        EventType::InputContextDestroyed, EventWatcherPhase::Default,
        [this](Event &event) {
            const auto &icEvent = static_cast<InputContextEvent &>(event);
            handleFocusOut(icEvent.inputContext());
        }));
    watchers_.emplace_back(instance_->watchEvent(
        EventType::InputContextCursorRectChanged, EventWatcherPhase::Default,
        [this](Event &event) {
            const auto &icEvent = static_cast<InputContextEvent &>(event);
            handleCursorRectChanged(icEvent.inputContext());
        }));
}

class DuxImeFocusFactory final : public AddonFactory {
public:
    AddonInstance *create(AddonManager *manager) override {
        return new DuxImeFocus(manager->instance());
    }
};

} // namespace fcitx

FCITX_ADDON_FACTORY_V2(duximefocus, fcitx::DuxImeFocusFactory)

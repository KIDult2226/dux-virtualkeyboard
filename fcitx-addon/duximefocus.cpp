#include <memory>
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

    void handleFocusIn(InputContext *ic) {
        if (!ic) {
            return;
        }
        // Wayland text-input-v3 clients already reach the shell through niri's
        // TextInputActiveChanged stream, which can distinguish a real caret from a
        // window-level IM focus. Do not duplicate that activation here, where a GTK
        // window focus without a text field would otherwise open the virtual keyboard.
        if (ic->frontendName() == "wayland_v2") {
            return;
        }
        if (!focused_.insert(ic).second) {
            // Some X11 toolkits re-send focus-in when the user taps the same
            // input field again without a focus-out in between.
            emitRetapped();
            return;
        }
        if (focused_.size() == 1) {
            emitFocus(true);
        } else {
            emitRetapped();
        }
    }

    void handleFocusOut(InputContext *ic) {
        if (!ic || focused_.erase(ic) == 0) {
            return;
        }
        if (focused_.empty()) {
            emitFocus(false);
        }
    }

    void handleCursorRectChanged(InputContext *ic) {
        if (ic && focused_.contains(ic)) {
            // A tap in an already focused text field moves the caret or
            // selection and makes the client update its cursor rectangle.
            emitRetapped();
        }
    }

    void emitFocus(bool active) {
        if (!bus_) {
            return;
        }
        auto msg = bus_->createSignal("/org/dux/ImeFocus",
                                      "org.dux.ImeFocus1", "FocusChanged");
        msg << active;
        msg.send();
        bus_->flush();
    }

    void emitRetapped() {
        if (!bus_) {
            return;
        }
        auto msg = bus_->createSignal("/org/dux/ImeFocus",
                                      "org.dux.ImeFocus1", "Retapped");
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

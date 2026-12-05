// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * Apps' own global shortcuts (freemac 1.215, Ferry 0.41.0). A Mac app can
 * register a key combination that reaches it whichever app is in front
 * (Carbon's RegisterEventHotKey): Spectacle's and ShiftIt's window
 * shortcuts, Flycut's clipboard key. Wayland lets no app see the keys typed
 * in another, so Ferry asks Strata instead:
 *
 *   strata/hotkeys/register {"key": EVDEV CODE,
 *                            "modifiers": ["command", "option", "control", "shift"],
 *                            "socket": PATH, "tag": N}
 *       -> {"result": "ok", "id": ID}, or an error ("taken" when another
 *          hotkey already has that combination)
 *   strata/hotkeys/unregister {"id": ID}
 *   strata/hotkeys/clear {"socket": PATH}     every hotkey sent to PATH
 *
 * When the combination is pressed, the key goes no further, not even to
 * freemac's own shortcut for the same keys (an app's hotkey wins, as on a
 * Mac: AltTab's Option+Tab over freemac's Alt+Tab switcher, freemac 1.299),
 * and Strata sends one datagram, {"event": "hotkey", "tag": N, "id": ID}, to the app's socket.
 * Once the combination's Command, Option and Control keys are all let go,
 * it sends {"event": "hotkey-released", "tag": N, "id": ID} (freemac 1.299):
 * a switcher such as AltTab, held open while Option stays down, picks the
 * window when it is let go. That says only when the app's own combination
 * ends, nothing of other keys.
 * Only the registered combinations are ever sent, never other keys, and
 * each needs Command, Option or Control (or is a function key), so no app
 * can collect what is typed by registering plain letters. The socket must
 * be one of the user's own, in $XDG_RUNTIME_DIR/ferry/ and named
 * hotkeys-..., so the datagrams can't be aimed at anything else. When the
 * app has gone (its socket refuses the datagram), its hotkeys are dropped
 * (and a new one may take their keys) and the key goes on to the focused window as if none were registered.
 *
 * This Wayfire's IPC has no way for a plugin to send an event to the client
 * that asked (later Wayfire versions add command/register-binding), hence
 * the datagram. Original freemac code.
 */
#pragma once

#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <map>
#include <set>
#include <memory>
#include <string>
#include <vector>

#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include <linux/input-event-codes.h>

#include <nlohmann/json.hpp>
#include <wayfire/bindings-repository.hpp>
#include <wayfire/config/option.hpp>
#include <wayfire/config/types.hpp>
#include <wayfire/core.hpp>
#include <wayfire/seat.hpp>
#include <wayfire/signal-definitions.hpp>
#include <wayfire/plugins/ipc/ipc-method-repository.hpp>
#include <wayfire/util.hpp>

class strata_app_hotkeys
{
    struct hotkey
    {
        std::string socket;
        int64_t tag;
        wf::keybinding_t binding;
    };

    std::map<int64_t, hotkey> hotkeys;
    int64_t next_id = 1;
    int sender = -1;

    /* the hotkey whose modifiers are still held down, if any */
    int64_t held_id = 0;
    std::string held_socket;
    int64_t held_tag = 0;
    uint32_t held_mods = 0;
    wf::wl_idle_call check_held;

    /* keys whose press went to an app as its hotkey: their release goes
     * there too, not to the focused window */
    std::set<uint32_t> swallowed;

    static constexpr size_t most_per_app = 100;

  public:
    /* also the socket a scroll tap's events go to (scroll-taps.hpp) */
    static bool allowed_socket(const std::string& path)
    {
        const char *runtime = getenv("XDG_RUNTIME_DIR");
        if (!runtime || !*runtime)
        {
            return false;
        }

        std::string dir = std::string(runtime) + "/ferry/";
        if ((path.compare(0, dir.size(), dir) != 0) || (path.size() >= sizeof(sockaddr_un::sun_path)))
        {
            return false;
        }

        std::string name = path.substr(dir.size());
        if ((name.rfind("hotkeys-", 0) != 0) || (name.find('/') != std::string::npos))
        {
            return false;
        }

        struct stat st;
        return lstat(path.c_str(), &st) == 0 && S_ISSOCK(st.st_mode) && st.st_uid == getuid();
    }

    /* Whether an app still listens on PATH: a datagram socket nobody
     * reads refuses the connection. */
    static bool alive(const std::string& path)
    {
        int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
        if (fd < 0)
        {
            return true;
        }

        sockaddr_un addr{};
        addr.sun_family = AF_UNIX;
        strncpy(addr.sun_path, path.c_str(), sizeof(addr.sun_path) - 1);
        bool ok = connect(fd, (sockaddr*)&addr, sizeof(addr)) == 0;
        close(fd);
        return ok;
    }

  private:

    static bool function_key(uint32_t key)
    {
        return (key >= KEY_F1 && key <= KEY_F10) || key == KEY_F11 || key == KEY_F12 ||
               (key >= KEY_F13 && key <= KEY_F24);
    }

    bool send(const std::string& path, const nlohmann::json& what)
    {
        if (sender < 0)
        {
            sender = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
        }

        if ((sender < 0) || !allowed_socket(path))
        {
            return false;
        }

        sockaddr_un addr{};
        addr.sun_family = AF_UNIX;
        strncpy(addr.sun_path, path.c_str(), sizeof(addr.sun_path) - 1);
        std::string message = what.dump();
        return sendto(sender, message.data(), message.size(), MSG_DONTWAIT | MSG_NOSIGNAL,
            (sockaddr*)&addr, sizeof(addr)) == (ssize_t)message.size();
    }

    static constexpr uint32_t holding_mods =
        wf::KEYBOARD_MODIFIER_LOGO | wf::KEYBOARD_MODIFIER_ALT | wf::KEYBOARD_MODIFIER_CTRL;

    void release_held()
    {
        if (held_id)
        {
            send(held_socket, {{"event", "hotkey-released"}, {"tag", held_tag}, {"id", held_id}});
        }

        held_id = 0;
        held_socket.clear();
    }

    static constexpr uint32_t binding_mods = wf::KEYBOARD_MODIFIER_LOGO | wf::KEYBOARD_MODIFIER_ALT |
        wf::KEYBOARD_MODIFIER_CTRL | wf::KEYBOARD_MODIFIER_SHIFT;

    /* Every key is seen here first, before freemac's own shortcuts and the
     * focused window: an app's hotkey wins over a shortcut of the desktop's
     * with the same keys (AltTab's Option+Tab over freemac's Alt+Tab
     * switcher, freemac 1.299), as an app's does on a Mac. */
    wf::signal::connection_t<wf::input_event_signal<wlr_keyboard_key_event>> on_key =
        [=] (wf::input_event_signal<wlr_keyboard_key_event> *ev)
    {
        uint32_t key = ev->event->keycode;
        if (ev->event->state == WL_KEYBOARD_KEY_STATE_PRESSED)
        {
            if (hotkeys.empty())
            {
                return;
            }

            wf::keybinding_t pressed{wf::get_core().seat->get_keyboard_modifiers() & binding_mods, key};
            for (auto& [id, h] : hotkeys)
            {
                if (!(h.binding == pressed))
                {
                    continue;
                }
                if (deliver(id, h))
                {
                    hold(id, h);
                    swallowed.insert(key);
                    ev->mode = wf::input_event_processing_mode_t::IGNORE;
                } else
                {
                    /* The app has gone: forget its hotkeys, and let this
                     * key through. */
                    std::string gone = h.socket;
                    drop_socket(gone);
                }

                return;
            }

            return;
        }

        if (swallowed.erase(key))
        {
            ev->mode = wf::input_event_processing_mode_t::IGNORE;
        }

        if (!held_id)
        {
            return;
        }

        /* After a key is let go the keyboard's modifiers are up to date. */
        check_held.run_once([this] ()
        {
            if (held_id && !(wf::get_core().seat->get_keyboard_modifiers() & held_mods))
            {
                release_held();
            }
        });
    };

    void hold(int64_t id, const hotkey& h)
    {
        uint32_t mods = h.binding.get_modifiers() & holding_mods;
        if (held_id && (held_id != id))
        {
            release_held();
        }

        if (!mods)
        {
            return;
        }

        held_id     = id;
        held_socket = h.socket;
        held_tag    = h.tag;
        held_mods   = mods;
    }

    bool deliver(int64_t id, const hotkey& h)
    {
        return send(h.socket, {{"event", "hotkey"}, {"tag", h.tag}, {"id", id}});
    }

    void drop_socket(const std::string& socket)
    {
        for (auto it = hotkeys.begin(); it != hotkeys.end();)
        {
            if (it->second.socket == socket)
            {
                if (held_id == it->first)
                {
                    held_id = 0;
                }

                it = hotkeys.erase(it);
            } else
            {
                ++it;
            }
        }
    }

  public:
    strata_app_hotkeys()
    {
        wf::get_core().connect(&on_key);
    }

    ~strata_app_hotkeys()
    {
        if (sender >= 0)
        {
            close(sender);
        }
    }

    nlohmann::json register_hotkey(nlohmann::json data)
    {
        WFJSON_EXPECT_FIELD(data, "key", number_integer);
        WFJSON_EXPECT_FIELD(data, "socket", string);
        WFJSON_EXPECT_FIELD(data, "tag", number_integer);
        WFJSON_OPTIONAL_FIELD(data, "modifiers", array);
        int64_t key = data["key"];
        std::string socket = data["socket"];
        if ((key <= 0) || (key > KEY_MAX))
        {
            return wf::ipc::json_error("no such key");
        }

        if (!allowed_socket(socket))
        {
            return wf::ipc::json_error("not an app's hotkey socket");
        }

        uint32_t mods = 0;
        if (data.count("modifiers"))
        {
            for (auto& name : data["modifiers"])
            {
                if (!name.is_string())
                {
                    return wf::ipc::json_error("modifiers are names");
                }

                std::string n = name;
                if (n == "command")
                {
                    mods |= wf::KEYBOARD_MODIFIER_LOGO;
                } else if (n == "option")
                {
                    mods |= wf::KEYBOARD_MODIFIER_ALT;
                } else if (n == "control")
                {
                    mods |= wf::KEYBOARD_MODIFIER_CTRL;
                } else if (n == "shift")
                {
                    mods |= wf::KEYBOARD_MODIFIER_SHIFT;
                } else
                {
                    return wf::ipc::json_error("no such modifier");
                }
            }
        }

        /* Plain keys and Shift with a key are typing, which stays the
         * focused app's own. */
        if (!(mods & (wf::KEYBOARD_MODIFIER_LOGO | wf::KEYBOARD_MODIFIER_ALT | wf::KEYBOARD_MODIFIER_CTRL)) &&
            !function_key(key))
        {
            return wf::ipc::json_error("a hotkey needs Command, Option or Control");
        }

        wf::keybinding_t binding{mods, (uint32_t)key};
        for (auto& [id, h] : hotkeys)
        {
            /* an app that quit without saying so leaves its hotkeys behind
             * (AltTab started again finds its own) */
            if ((h.binding == binding) && !alive(h.socket))
            {
                std::string dead = h.socket;
                drop_socket(dead);
                break;
            }
        }

        size_t mine = 0;
        for (auto& [id, h] : hotkeys)
        {
            if (h.binding == binding)
            {
                return wf::ipc::json_error("taken");
            }

            mine += (h.socket == socket);
        }

        if (mine >= most_per_app)
        {
            return wf::ipc::json_error("too many hotkeys");
        }

        int64_t id = next_id++;
        hotkeys.emplace(id, hotkey{socket, data["tag"].get<int64_t>(), binding});
        auto out = wf::ipc::json_ok();
        out["id"] = id;
        return out;
    }

    nlohmann::json unregister_hotkey(nlohmann::json data)
    {
        WFJSON_EXPECT_FIELD(data, "id", number_integer);
        auto it = hotkeys.find(data["id"].get<int64_t>());
        if (it == hotkeys.end())
        {
            return wf::ipc::json_error("no such hotkey");
        }

        if (held_id == it->first)
        {
            held_id = 0;
        }

        hotkeys.erase(it);
        return wf::ipc::json_ok();
    }

    nlohmann::json clear(nlohmann::json data)
    {
        WFJSON_EXPECT_FIELD(data, "socket", string);
        drop_socket(data["socket"]);
        return wf::ipc::json_ok();
    }
};

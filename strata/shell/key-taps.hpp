// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * Mac apps that watch the keyboard in every app (freemac 1.325, Ferry
 * 0.143.0). On a Mac, an app the user has allowed to control the computer
 * (Privacy & Security > Accessibility) may watch every key typed, with an
 * event tap (CGEventTapCreate) or a global event monitor: a text expander
 * such as Espanso watches for an abbreviation and types its expansion.
 * Wayland lets no app see another's keys, so Ferry asks Strata, for an app
 * the user has allowed (Ferry asks freemac's permission first, as for its
 * scroll taps):
 *
 *   strata/key-tap/register {"socket": PATH}    -> {"result": "ok"}
 *   strata/key-tap/unregister {"socket": PATH}
 *   strata/secure-input {"socket": PATH, "on": BOOL}
 *
 * While a tap is registered, each key pressed or let go goes to the app as
 * one datagram, {"event": "key", "key": K, "state": "down" or "up",
 * "modifiers": M, "pid": P}: K is the key's evdev code, M Wayfire's
 * modifier mask (Shift 1, Control 4, Alt 8, Logo 64) and P the process of
 * the window that has the keyboard. A tap only watches: the key goes on to
 * the window as before, and the app types with the keys it posts.
 *
 * As on a Mac, some keys are never handed over: none while any app has
 * secure input on (a Mac app turns it on while a password field has the
 * keyboard, and Ferry's apps do), none typed into a field that says it is
 * for a password or a PIN (text-input-v3's content purpose, which GTK, Qt
 * and Firefox set), and none unless the keyboard is with an app's own
 * window: the lock screen, the login and password prompts and the desktop's
 * own panels keep theirs. Keys freemac's own shortcuts or an app's hotkeys
 * took are not handed over either. The socket is the app's hotkey socket
 * (app-hotkeys.hpp), with the same checks, and an app that has gone is
 * forgotten at the next key.
 *
 * Original freemac code.
 */
#pragma once

#include <algorithm>
#include <cerrno>
#include <cstring>
#include <set>
#include <string>
#include <vector>

#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <nlohmann/json.hpp>
#include <wayfire/core.hpp>
#include <wayfire/seat.hpp>
#include <wayfire/signal-definitions.hpp>
#include <wayfire/toplevel-view.hpp>
#include <wayfire/plugins/ipc/ipc-method-repository.hpp>

extern "C"
{
#include <wlr/types/wlr_keyboard.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_text_input_v3.h>
}

#include "app-hotkeys.hpp"

class strata_key_taps
{
    std::vector<std::string> taps;
    std::set<std::string> secure;     /* the apps with secure input on */
    int sender = -1;

    static constexpr size_t most_taps = 16;
    /* text-input-v3's content purposes for a password and a PIN */
    static constexpr uint32_t purpose_pin = 7;
    static constexpr uint32_t purpose_password = 8;

    bool send(const std::string& path, const nlohmann::json& what)
    {
        if (sender < 0)
        {
            sender = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
        }

        if ((sender < 0) || !strata_app_hotkeys::allowed_socket(path))
        {
            return false;
        }

        sockaddr_un addr{};
        addr.sun_family = AF_UNIX;
        strncpy(addr.sun_path, path.c_str(), sizeof(addr.sun_path) - 1);
        std::string message = what.dump();
        ssize_t sent = sendto(sender, message.data(), message.size(), MSG_DONTWAIT | MSG_NOSIGNAL,
            (sockaddr*)&addr, sizeof(addr));
        /* a full queue (an app that is busy) is not an app that has gone */
        return (sent == (ssize_t)message.size()) || (errno == EAGAIN) || (errno == EWOULDBLOCK);
    }

    /* Whether an app that turned secure input on is still there: one that
     * has gone (its socket taken away, or nobody reading it) keeps it on no
     * longer. */
    bool secure_input_on()
    {
        for (auto it = secure.begin(); it != secure.end();)
        {
            it = strata_app_hotkeys::alive(*it) ? std::next(it) : secure.erase(it);
        }

        return !secure.empty();
    }

    /* A field for a password or a PIN has the keyboard. */
    static bool password_field(wlr_surface *focus)
    {
        auto manager = wf::get_core().protocols.text_input;
        if (!manager || !focus)
        {
            return false;
        }

        wlr_text_input_v3 *input;
        wl_list_for_each(input, &manager->text_inputs, link)
        {
            if ((input->focused_surface == focus) && input->current_enabled &&
                ((input->current.content_type.purpose == purpose_password) ||
                 (input->current.content_type.purpose == purpose_pin)))
            {
                return true;
            }
        }

        return false;
    }

    /* The process of the app window that has the keyboard, or 0 when the
     * keyboard is elsewhere (the lock screen, a panel, nothing). */
    static pid_t app_with_keyboard()
    {
        wlr_seat *seat = wf::get_core().get_current_seat();
        wlr_surface *focus = seat ? seat->keyboard_state.focused_surface : nullptr;
        auto view = wf::toplevel_cast(wf::get_core().seat->get_active_view());
        if (!focus || !view || (view->get_wlr_surface() != focus) || !view->get_client())
        {
            return 0;
        }

        pid_t pid = 0;
        uid_t uid = 0;
        gid_t gid = 0;
        wl_client_get_credentials(view->get_client(), &pid, &uid, &gid);
        if ((pid <= 1) || (uid != getuid()) || password_field(focus))
        {
            return 0;
        }

        return pid;
    }

    wf::signal::connection_t<wf::input_event_signal<wlr_keyboard_key_event>> on_key =
        [=] (wf::input_event_signal<wlr_keyboard_key_event> *ev)
    {
        if (taps.empty() || (ev->mode == wf::input_event_processing_mode_t::IGNORE))
        {
            return;
        }

        pid_t pid = app_with_keyboard();
        if (!pid || secure_input_on())
        {
            return;
        }

        nlohmann::json what = {
            {"event", "key"},
            {"key", ev->event->keycode},
            {"state", ev->event->state == WL_KEYBOARD_KEY_STATE_PRESSED ? "down" : "up"},
            {"modifiers", wf::get_core().seat->get_keyboard_modifiers()},
            {"pid", pid},
        };
        std::vector<std::string> gone;
        for (auto& t : taps)
        {
            if (!send(t, what))
            {
                gone.push_back(t);
            }
        }

        for (auto& g : gone)
        {
            taps.erase(std::remove(taps.begin(), taps.end(), g), taps.end());
        }
    };

  public:
    strata_key_taps()
    {
        wf::get_core().connect(&on_key);
    }

    ~strata_key_taps()
    {
        if (sender >= 0)
        {
            close(sender);
        }
    }

    nlohmann::json register_tap(nlohmann::json data)
    {
        WFJSON_EXPECT_FIELD(data, "socket", string);
        std::string socket = data["socket"];
        if (!strata_app_hotkeys::allowed_socket(socket))
        {
            return wf::ipc::json_error("not an app's socket");
        }

        if (std::find(taps.begin(), taps.end(), socket) == taps.end())
        {
            if (taps.size() >= most_taps)
            {
                taps.erase(taps.begin());
            }

            taps.push_back(socket);
        }

        return wf::ipc::json_ok();
    }

    nlohmann::json unregister_tap(nlohmann::json data)
    {
        WFJSON_EXPECT_FIELD(data, "socket", string);
        std::string socket = data["socket"];
        taps.erase(std::remove(taps.begin(), taps.end(), socket), taps.end());
        return wf::ipc::json_ok();
    }

    nlohmann::json secure_input(nlohmann::json data)
    {
        WFJSON_EXPECT_FIELD(data, "socket", string);
        WFJSON_EXPECT_FIELD(data, "on", boolean);
        std::string socket = data["socket"];
        if (!strata_app_hotkeys::allowed_socket(socket))
        {
            return wf::ipc::json_error("not an app's socket");
        }

        if (data["on"].get<bool>())
        {
            secure_input_on();    /* forgets the apps that have gone */
            secure.insert(socket);
        } else
        {
            secure.erase(socket);
        }

        return wf::ipc::json_ok();
    }
};

// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * Mac apps that change how a mouse wheel scrolls (freemac 1.321, Ferry
 * 0.139.0). On a Mac, an app such as Mos makes a wheel scroll smoothly in
 * every app: its event tap (CGEventTapCreate) is handed each wheel turn
 * before any app sees it, drops it, and posts many small scrolls of its own
 * in its place. Wayland lets no app see another's input or scroll for it,
 * so Ferry asks Strata:
 *
 *   strata/scroll-tap/register {"socket": PATH, "listen": BOOL}
 *       -> {"result": "ok"}
 *   strata/scroll-tap/unregister {"socket": PATH}
 *   strata/scroll {"dx": X, "dy": Y}
 *       -> {"result": "ok"}
 *
 * While a tap is registered, each turn of a mouse wheel goes to the app as
 * one datagram, {"event": "scroll", "orientation": "vertical" or
 * "horizontal", "delta": D, "steps": S}, where D is the turn in Wayland's
 * units (15 a notch on most mice, down and right positive) and S counts
 * notches in 120ths. Unless the tap only listens, the turn goes no further;
 * the app scrolls with strata/scroll instead, which scrolls whatever is
 * under the pointer by X and Y (the same units, fractions allowed), as if a
 * smooth-scrolling device had moved.
 *
 * Only wheels are handed over: a touchpad's and other smooth devices'
 * scrolling goes on as before, as Mos leaves a Mac's trackpad alone. Only
 * one tap at a time has the wheel (the last registered that is still
 * there), so two such apps don't both scroll. The socket is the app's
 * hotkey socket (app-hotkeys.hpp), with the same checks, and a tap whose app
 * has gone is forgotten at its next turn, which then scrolls as before.
 * Strata's own scrolls are never handed to a tap.
 *
 * Original freemac code.
 */
#pragma once

#include <cerrno>
#include <cmath>
#include <cstring>
#include <string>
#include <vector>

#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <nlohmann/json.hpp>
#include <wayfire/core.hpp>
#include <wayfire/signal-definitions.hpp>
#include <wayfire/plugins/ipc/ipc-method-repository.hpp>
#include <wayfire/util.hpp>

extern "C"
{
#include <wlr/interfaces/wlr_pointer.h>
#include <wlr/types/wlr_pointer.h>
}

#include "app-hotkeys.hpp"

class strata_scroll_taps
{
    struct tap
    {
        std::string socket;
        bool listen;
    };

    std::vector<tap> taps;     // the last is the one that has the wheel
    int sender = -1;

    wlr_pointer pointer{};
    bool added = false;

    static constexpr size_t most_taps = 16;

    static const wlr_pointer_impl *impl()
    {
        static const wlr_pointer_impl it = {"strata-scroll"};
        return &it;
    }

    /* Strata's own smooth-scrolling pointer, added to the seat the first
     * time an app scrolls. */
    wlr_pointer *device()
    {
        if (!added)
        {
            wlr_pointer_init(&pointer, impl(), "strata-scroll");
            wl_signal_emit_mutable(&wf::get_core().backend->events.new_input, &pointer.base);
            added = true;
        }

        return &pointer;
    }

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

    void forget(const std::string& socket)
    {
        for (auto it = taps.begin(); it != taps.end();)
        {
            it = (it->socket == socket) ? taps.erase(it) : it + 1;
        }
    }

    wf::signal::connection_t<wf::input_event_signal<wlr_pointer_axis_event>> on_axis =
        [=] (wf::input_event_signal<wlr_pointer_axis_event> *ev)
    {
        wlr_pointer_axis_event *axis = ev->event;
        if (taps.empty() || (axis->pointer == &pointer) || (axis->source != WLR_AXIS_SOURCE_WHEEL))
        {
            return;
        }

        nlohmann::json what = {
            {"event", "scroll"},
            {"orientation", axis->orientation == WLR_AXIS_ORIENTATION_HORIZONTAL ? "horizontal" : "vertical"},
            {"delta", axis->delta},
            {"steps", axis->delta_discrete},
        };
        while (!taps.empty())
        {
            tap t = taps.back();
            if (!send(t.socket, what))
            {
                forget(t.socket);   /* its app has gone: the next one, or none */
                continue;
            }

            if (!t.listen)
            {
                /* The turn is the app's now. This Wayfire honours the mode
                 * only for buttons, keys and touches, so the turn is also
                 * made a turn of nothing, which no app scrolls by. */
                ev->mode = wf::input_event_processing_mode_t::IGNORE;
                axis->delta = 0;
                axis->delta_discrete = 0;
            }

            return;
        }
    };

    void scroll(wlr_axis_orientation orientation, double by)
    {
        wlr_pointer_axis_event ev{};
        ev.pointer     = device();
        ev.time_msec   = wf::get_current_time();
        ev.source      = WLR_AXIS_SOURCE_CONTINUOUS;
        ev.orientation = orientation;
        ev.delta = by;
        ev.delta_discrete = 0;
        wl_signal_emit_mutable(&device()->events.axis, &ev);
    }

  public:
    strata_scroll_taps()
    {
        wf::get_core().connect(&on_axis);
    }

    ~strata_scroll_taps()
    {
        if (sender >= 0)
        {
            close(sender);
        }
    }

    nlohmann::json register_tap(nlohmann::json data)
    {
        WFJSON_EXPECT_FIELD(data, "socket", string);
        WFJSON_OPTIONAL_FIELD(data, "listen", boolean);
        std::string socket = data["socket"];
        if (!strata_app_hotkeys::allowed_socket(socket))
        {
            return wf::ipc::json_error("not an app's socket");
        }

        forget(socket);
        if (taps.size() >= most_taps)
        {
            taps.erase(taps.begin());
        }

        taps.push_back({socket, data.count("listen") ? data["listen"].get<bool>() : false});
        return wf::ipc::json_ok();
    }

    nlohmann::json unregister_tap(nlohmann::json data)
    {
        WFJSON_EXPECT_FIELD(data, "socket", string);
        forget(data["socket"]);
        return wf::ipc::json_ok();
    }

    nlohmann::json post_scroll(nlohmann::json data)
    {
        WFJSON_OPTIONAL_FIELD(data, "dx", number);
        WFJSON_OPTIONAL_FIELD(data, "dy", number);
        double dx = data.count("dx") ? data["dx"].get<double>() : 0;
        double dy = data.count("dy") ? data["dy"].get<double>() : 0;
        if (!std::isfinite(dx) || !std::isfinite(dy) || (std::fabs(dx) > 10000) || (std::fabs(dy) > 10000))
        {
            return wf::ipc::json_error("no such scroll");
        }

        if (dy != 0)
        {
            scroll(WLR_AXIS_ORIENTATION_VERTICAL, dy);
        }

        if (dx != 0)
        {
            scroll(WLR_AXIS_ORIENTATION_HORIZONTAL, dx);
        }

        if ((dx != 0) || (dy != 0))
        {
            wl_signal_emit_mutable(&device()->events.frame, device());
        }

        return wf::ipc::json_ok();
    }
};

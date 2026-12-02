# SPDX-License-Identifier: GPL-3.0-or-later
"""Whose a newly joined network is. An administrator's join is saved for
everyone, as before. A standard account or the Guest User may not change the
networks saved for everyone (NetworkManager would also hand them those
networks' passwords), so a network they join is saved as theirs alone:
connection.permissions = user:NAME, which NetworkManager lets its owner add
without a password."""
import grp
import os
import pwd

ADMIN_GROUPS = {"sudo", "admin", "wheel"}


def is_admin(gids=None):
    """Whether this process's user is an administrator."""
    names = set()
    for gid in os.getgroups() if gids is None else gids:
        try:
            names.add(grp.getgrgid(gid).gr_name)
        except KeyError:
            pass
    return bool(names & ADMIN_GROUPS)


def permissions(admin=None, user=None):
    """connection.permissions for a network this user joins: [] (everyone's)
    for an administrator, else ["user:NAME"]."""
    admin = is_admin() if admin is None else admin
    if admin:
        return []
    user = user or pwd.getpwuid(os.getuid()).pw_name
    return [f"user:{user}"]


def claim(connection, NM, admin=None, user=None):
    """Make a new NM.SimpleConnection this user's own when they aren't an
    administrator (NetworkManager fills in its id and uuid)."""
    owners = permissions(admin, user)
    if not owners:
        return connection
    setting = connection.get_setting_connection()
    if setting is None:
        setting = NM.SettingConnection.new()
        connection.add_setting(setting)
    for owner in owners:
        setting.add_permission("user", owner.split(":", 1)[1], None)
    return connection

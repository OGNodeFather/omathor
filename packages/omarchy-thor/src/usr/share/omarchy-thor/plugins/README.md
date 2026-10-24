# omarchy-thor shell plugins (stage 2 slot)

Shell plugins shipped by omarchy-thor live here, one directory per plugin id:

    /usr/share/omarchy-thor/plugins/thor.controls/
        manifest.json      # Omarchy plugin manifest, "id": "thor.controls"
        ...qml

`omarchy-thor-sync` (run at every login from the post-boot hook) symlinks every
directory here that contains a `manifest.json` with an id `thor.*` into
`~/.config/omarchy/plugins/<id>`, unless the user already has something at that
path, then asks the shell to rescan. Enabling the widget stays the user's choice
(`omarchy plugin enable thor.controls`), as with any third-party plugin.

Stage 1 ships no Quickshell plugin. The bottom-screen control panel is the
dedicated `thor-panel` process (Setup > AYN Thor, or L1+Y in desktop mode);
every write still goes through `thor-ctl` / `thor-brightness` / `thor-rgb` /
`powerprofilesctl` or Omarchy's Wi-Fi/BT pickers, so a later thor.controls QML
panel needs no new privileges, sudoers rules or config format.

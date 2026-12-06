# ThinkPad hardware integration (thinkpad_acpi, built-in keyboard).
{ ... }:
let
  bat = "/sys/class/power_supply/BAT0";
  defaultThresholds = ''
    echo 80 > ${bat}/charge_control_end_threshold || true
    echo 75 > ${bat}/charge_control_start_threshold
    echo 80 > ${bat}/charge_control_end_threshold
  '';
in
{
  # The fingerprint reader is unused by choice. fprintAuth defaults to on for
  # every PAM service; login (and kaizen-lock, which includes it) and sudo stay
  # password-only until tested on hardware. To enable it:
  #
  #   services.fprintd.enable = true;
  #   security.pam.services.login.fprintAuth = false;
  #   security.pam.services.sudo.fprintAuth = false;
  #
  # Then rebuild, and run fprintd-enroll and fprintd-verify. Check the generated
  # PAM with
  # `nix eval --raw .#nixosConfigurations.<host>.config.security.pam.services.<name>.text`;
  # environment.etc."pam.d/<name>".text is null because it uses `source`. The
  # lock screen needs a separate, concurrent fingerprint PamContext (see the
  # kaizen-lock comment in kaizen/default.nix). Test it with a recovery plan
  # before enabling it for login.

  # Swaps Super and left Alt and makes Caps Lock Ctrl on the built-in keyboard;
  # other keyboards are untouched.
  services.keyd = {
    enable = true;
    keyboards.laptop = {
      ids = [ "0001:0001" ];
      settings.main = {
        leftmeta = "leftalt";
        leftalt = "leftmeta";
        capslock = "leftcontrol";
      };
    };
  };

  # The kernel's audio-micmute trigger follows only the built-in ALSA capture
  # switch. The shell mutes every PipeWire source and writes the LED itself via
  # logind, so the trigger is cleared here.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="leds", KERNEL=="platform::micmute", ATTR{trigger}="none"
  '';

  # The battery panel never writes sysfs; it pauses charging by starting and
  # stopping battery-pause-charging.
  # thinkpad_acpi rejects a start above the end threshold and an end below the
  # start threshold, so the first end write may fail until start is lowered.
  systemd.services.battery-charge-thresholds = {
    description = "Set battery charge thresholds";
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "${bat}/charge_control_end_threshold";
    serviceConfig.Type = "oneshot";
    script = defaultThresholds;
  };

  # At low charge, the T14 Gen 1 AMD's EC may fast-charge at ~49 W, capping the
  # CPU at 400 MHz while it does. It ignores charge_behaviour's inhibit-charge
  # but obeys thresholds, so an end threshold at the current level pauses
  # charging and the machine runs from the adapter. A reboot restores the
  # defaults through battery-charge-thresholds.
  systemd.services.battery-pause-charging = {
    description = "Pause battery charging at its current level";
    unitConfig.ConditionPathExists = "${bat}/charge_control_end_threshold";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      end=$(cat ${bat}/capacity)
      end=$(( end > 80 ? 80 : end < 1 ? 1 : end ))
      start=$(( end > 5 ? end - 5 : 0 ))
      echo "$start" > ${bat}/charge_control_start_threshold
      echo "$end" > ${bat}/charge_control_end_threshold
    '';
    preStop = defaultThresholds;
  };

  # Lets the active local session pause and resume charging without a
  # password.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "battery-pause-charging.service" &&
          (action.lookup("verb") == "start" || action.lookup("verb") == "stop") &&
          subject.local && subject.active) {
        return polkit.Result.YES;
      }
    });
  '';
}

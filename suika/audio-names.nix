# Short names for the built-in sound devices, which are otherwise called
# "500 Series Chipset Family On-Package High Definition Audio (HD Audio) ..."
{ lib, ... }:

let
  # End of the device's name in PipeWire (node.name) = name to show
  names = {
    "Speaker__sink" = "Speakers";
    "Headphones__sink" = "Headphones";
    "HDMI1__sink" = "HDMI / DisplayPort 1";
    "HDMI2__sink" = "HDMI / DisplayPort 2";
    "HDMI3__sink" = "HDMI / DisplayPort 3";
    "Mic1__source" = "Built-in microphone";
    "Mic2__source" = "Headset microphone";
  };
in
{
  services.pipewire.wireplumber.extraConfig."51-device-names" = {
    "monitor.alsa.rules" = lib.mapAttrsToList (node: name: {
      matches = [ { "node.name" = "~alsa_.*skl_hda_dsp_generic.HiFi__${node}"; } ];
      actions.update-props."node.description" = name;
    }) names;
  };
}

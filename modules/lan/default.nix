# Fixed addresses on the home LAN. raspi/ is deployed without Nix and keeps its
# own copies.
{ lib, ... }:
let
  address = description: lib.mkOption {
    type = lib.types.str;
    inherit description;
  };
in
{
  options.my.lan = {
    router = address "IPv4 address of the home router.";
    raspi = address "IPv4 address of the Raspberry Pi.";
  };
}
